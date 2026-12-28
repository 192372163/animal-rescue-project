import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api/api_client.dart';

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  static const _pageSize = 25;
  final _searchController = TextEditingController();
  String _role = 'all';
  String _accountStatus = 'all';
  int _offset = 0;
  int _total = 0;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _users = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool resetPage = false}) async {
    if (resetPage) _offset = 0;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ApiClient.fromEnvironment().adminUsers(
        query: _searchController.text,
        role: _role == 'all' ? null : _role,
        active: switch (_accountStatus) {
          'active' => true,
          'suspended' => false,
          _ => null,
        },
        limit: _pageSize,
        offset: _offset,
      );
      final rows = result['items'];
      if (!mounted) return;
      setState(() {
        _users = rows is List
            ? [
                for (final item in rows)
                  if (item is Map)
                    item.map((key, value) => MapEntry(key.toString(), value)),
              ]
            : const [];
        _total = result['total'] is int ? result['total'] as int : 0;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> user) async {
    final active = user['active'] == true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(active ? 'Suspend account?' : 'Reactivate account?'),
        content: Text(
          active
              ? 'This prevents ${user['email']} from using PawSOS until reactivated.'
              : 'This restores access for ${user['email']}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(active ? 'Suspend' : 'Reactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _updateUser(user, active: !active);
  }

  Future<void> _changeRole(Map<String, dynamic> user) async {
    const roles = [
      'citizen',
      'ngo',
      'volunteer',
      'veterinarian',
      'hospital',
      'administrator',
    ];
    var selectedRole = user['role']?.toString() ?? 'citizen';
    final nextRole = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Change user role'),
          content: DropdownButtonFormField<String>(
            initialValue: selectedRole,
            items: [
              for (final role in roles)
                DropdownMenuItem(value: role, child: Text(_title(role))),
            ],
            onChanged: (role) {
              if (role != null) setDialogState(() => selectedRole = role);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selectedRole),
              child: const Text('Save role'),
            ),
          ],
        ),
      ),
    );
    if (nextRole == null || nextRole == user['role']) return;
    await _updateUser(user, role: nextRole);
  }

  Future<void> _updateUser(
    Map<String, dynamic> user, {
    bool? active,
    String? role,
  }) async {
    try {
      await ApiClient.fromEnvironment().updateAdminUser(
        userId: user['id'].toString(),
        active: active,
        role: role,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('User access updated.')));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not update user: $error')));
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 700 ? 16 : 28),
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Users',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ),
          IconButton(
            tooltip: 'Refresh users',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      Text('$_total registered accounts'),
      const SizedBox(height: 16),
      TextField(
        controller: _searchController,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _load(resetPage: true),
        decoration: InputDecoration(
          labelText: 'Search name or email',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(
            onPressed: () => _load(resetPage: true),
            icon: const Icon(Icons.arrow_forward),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              initialValue: _role,
              decoration: const InputDecoration(labelText: 'Role'),
              items: [
                const DropdownMenuItem(value: 'all', child: Text('All roles')),
                for (final role in [
                  'citizen',
                  'ngo',
                  'volunteer',
                  'veterinarian',
                  'hospital',
                  'administrator',
                ])
                  DropdownMenuItem(value: role, child: Text(_title(role))),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _role = value);
                _load(resetPage: true);
              },
            ),
          ),
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              initialValue: _accountStatus,
              decoration: const InputDecoration(labelText: 'Account status'),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All statuses')),
                DropdownMenuItem(value: 'active', child: Text('Active')),
                DropdownMenuItem(value: 'suspended', child: Text('Suspended')),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _accountStatus = value);
                _load(resetPage: true);
              },
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) _ErrorCard(message: _error!),
      for (final user in _users)
        Card(
          child: ListTile(
            leading: const CircleAvatar(
              child: Icon(Icons.person_outline_rounded),
            ),
            title: Text(user['display_name']?.toString() ?? 'Unnamed account'),
            subtitle: Text(
              '${user['email'] ?? 'No email'}\n'
              '${_title(user['role']?.toString() ?? 'citizen')} • '
              '${user['active'] == true ? 'Active' : 'Suspended'} • '
              'Verification: ${user['verification_status'] ?? 'N/A'}\n'
              'Registered: ${_formatDate(user['created_at'])}',
            ),
            isThreeLine: true,
            trailing: SizedBox(
              width: 190,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 6,
                runSpacing: 6,
                children: [
                  OutlinedButton(
                    onPressed: () => _changeRole(user),
                    child: const Text('Change role'),
                  ),
                  FilledButton(
                    onPressed: () => _changeStatus(user),
                    child: Text(
                      user['active'] == true ? 'Suspend' : 'Restore',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      if (!_loading && _users.isEmpty && _error == null)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('No users match these filters.'),
          ),
        ),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            _total == 0
                ? '0 users'
                : '${_offset + 1}–${_offset + _users.length} of $_total',
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous page',
                onPressed: _loading || _offset == 0
                    ? null
                    : () {
                        _offset = (_offset - _pageSize).clamp(0, _total);
                        _load();
                      },
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: _loading || _offset + _pageSize >= _total
                    ? null
                    : () {
                        _offset += _pageSize;
                        _load();
                      },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

class AdminVerificationsScreen extends StatefulWidget {
  const AdminVerificationsScreen({super.key});

  @override
  State<AdminVerificationsScreen> createState() =>
      _AdminVerificationsScreenState();
}

class _AdminVerificationsScreenState extends State<AdminVerificationsScreen> {
  String _entityType = 'all';
  String _status = 'pending';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ApiClient.fromEnvironment().adminVerifications(
        entityType: _entityType,
        status: _status == 'all' ? null : _status,
      );
      final rows = result['items'];
      if (!mounted) return;
      setState(() {
        _items = rows is List
            ? [
                for (final item in rows)
                  if (item is Map)
                    item.map((key, value) => MapEntry(key.toString(), value)),
              ]
            : const [];
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<String?> _rejectionReason() async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reject application'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: 'Reason'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'A reason is required.'
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    controller.dispose();
    return reason;
  }

  Future<void> _review(
    Map<String, dynamic> item,
    String status, {
    String? reason,
  }) async {
    try {
      await ApiClient.fromEnvironment().reviewAdminVerification(
        entityType: item['type'].toString(),
        entityId: item['id'].toString(),
        status: status,
        reason: reason,
      );
      if (!mounted) return;
      final roleLabel = switch (item['type'].toString()) {
        'organization' => 'Organization / NGO',
        'volunteer' => 'Volunteer',
        'veterinarian' => 'Veterinarian',
        'hospital' => 'Hospital',
        _ => item['type'].toString(),
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'approved'
                ? 'Application approved. The account is assigned $roleLabel and will open that role dashboard after login.'
                : 'Application rejected. The reason is recorded.',
          ),
        ),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Review failed: $error')));
    }
  }

  Future<void> _approve(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Approve application?'),
        content: Text(
          'Approve this ${item['type']} verification? This updates its backend verification status.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _review(item, 'approved');
  }

  Future<void> _reject(Map<String, dynamic> item) async {
    final reason = await _rejectionReason();
    if (reason != null) await _review(item, 'rejected', reason: reason);
  }

  Future<void> _openDocument(Map<String, dynamic> document) async {
    final rawUrl = document['url']?.toString();
    final uri = rawUrl == null ? null : Uri.tryParse(rawUrl);
    if (uri == null || !{'https', 'http'}.contains(uri.scheme)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This document has no valid view URL.')),
      );
      return;
    }
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open this document.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 700 ? 16 : 28),
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Verifications',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ),
          IconButton(
            tooltip: 'Refresh applications',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      const Text(
        'Review stored volunteer, NGO, and hospital verification records.',
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        children: [
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              initialValue: _entityType,
              decoration: const InputDecoration(labelText: 'Application type'),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All types')),
                DropdownMenuItem(value: 'volunteer', child: Text('Volunteers')),
                DropdownMenuItem(
                  value: 'organization',
                  child: Text('Organizations'),
                ),
                DropdownMenuItem(value: 'hospital', child: Text('Hospitals')),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _entityType = value);
                _load();
              },
            ),
          ),
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: const InputDecoration(labelText: 'Status'),
              items: const [
                DropdownMenuItem(value: 'pending', child: Text('Pending')),
                DropdownMenuItem(value: 'approved', child: Text('Approved')),
                DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                DropdownMenuItem(value: 'all', child: Text('All statuses')),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _status = value);
                _load();
              },
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) _ErrorCard(message: _error!),
      for (final item in _items)
        Card(
          child: ExpansionTile(
            leading: Icon(switch (item['type']) {
              'volunteer' => Icons.volunteer_activism_outlined,
              'organization' => Icons.apartment_outlined,
              _ => Icons.local_hospital_outlined,
            }),
            title: Text(
              item['applicant'] is Map
                  ? ((item['applicant'] as Map)['name']?.toString() ??
                        item['type'].toString())
                  : (item['name']?.toString() ?? item['type'].toString()),
            ),
            subtitle: Text(
              '${_title(item['type'].toString())} • '
              '${_title(item['status'].toString())} • '
              '${_formatDate(item['submitted_at'])}',
            ),
            children: [
              if (item['applicant'] is Map)
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(
                    (item['applicant'] as Map)['email']?.toString() ??
                        'No email',
                  ),
                  subtitle: const Text('Applicant'),
                ),
              _documents(item),
              if (item['status'] == 'pending')
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => _reject(item),
                        child: const Text('Reject'),
                      ),
                      FilledButton(
                        onPressed: () => _approve(item),
                        child: const Text('Approve'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      if (!_loading && _items.isEmpty && _error == null)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('No verification records match this filter.'),
          ),
        ),
    ],
  );

  Widget _documents(Map<String, dynamic> item) {
    final documents = item['documents'];
    if (documents is! List || documents.isEmpty) {
      return const ListTile(
        leading: Icon(Icons.description_outlined),
        title: Text('No verification documents are attached to this record.'),
      );
    }
    return Column(
      children: [
        for (final entry in documents)
          if (entry is Map)
            ListTile(
              leading: const Icon(Icons.attach_file),
              title: Text(entry['name']?.toString() ?? 'Verification document'),
              subtitle: Text(entry['mime_type']?.toString() ?? ''),
              trailing: IconButton(
                tooltip: 'Open document',
                onPressed: () => _openDocument(
                  entry.map((key, value) => MapEntry(key.toString(), value)),
                ),
                icon: const Icon(Icons.open_in_new),
              ),
            ),
      ],
    );
  }
}

class AdminRescuesScreen extends StatefulWidget {
  const AdminRescuesScreen({super.key});

  @override
  State<AdminRescuesScreen> createState() => _AdminRescuesScreenState();
}

class _AdminRescuesScreenState extends State<AdminRescuesScreen> {
  static const _pageSize = 25;
  final _searchController = TextEditingController();
  String _status = 'all';
  int _offset = 0;
  int _total = 0;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rescues = const [];
  List<Map<String, dynamic>> _responders = const [];
  List<Map<String, dynamic>> _organizations = const [];
  final Map<String, Future<List<Map<String, dynamic>>>> _histories = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool resetPage = false}) async {
    if (resetPage) _offset = 0;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ApiClient.fromEnvironment().adminRescues(
        query: _searchController.text,
        status: _status == 'all' ? null : _status,
        limit: _pageSize,
        offset: _offset,
      );
      List<Map<String, dynamic>> maps(dynamic value) => value is List
          ? [
              for (final item in value)
                if (item is Map)
                  item.map((key, value) => MapEntry(key.toString(), value)),
            ]
          : const [];
      if (!mounted) return;
      setState(() {
        _rescues = maps(result['items']);
        _responders = maps(result['eligible_responders']);
        _organizations = maps(result['eligible_organizations']);
        _total = result['total'] is int ? result['total'] as int : 0;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<Map<String, String>?> _statusUpdate(
    Map<String, dynamic> rescue,
  ) async {
    final allowed = rescue['allowed_next_statuses'];
    final statuses = allowed is List
        ? allowed.map((item) => item.toString()).toList()
        : <String>[];
    if (statuses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This rescue has no allowed next status.'),
        ),
      );
      return null;
    }
    var selected = statuses.first;
    final noteController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Review rescue status'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  decoration: const InputDecoration(labelText: 'Next status'),
                  items: [
                    for (final status in statuses)
                      DropdownMenuItem(
                        value: status,
                        child: Text(_title(status)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => selected = value);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: noteController,
                  maxLines: 3,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: selected == 'CANCELLED'
                        ? 'Cancellation reason'
                        : 'Review note (optional)',
                  ),
                  validator: (value) =>
                      selected == 'CANCELLED' &&
                          (value == null || value.trim().isEmpty)
                      ? 'A cancellation reason is required.'
                      : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!(formKey.currentState?.validate() ?? false)) return;
                Navigator.pop(context, {
                  'status': selected,
                  'note': noteController.text.trim(),
                });
              },
              child: const Text('Update'),
            ),
          ],
        ),
      ),
    );
    noteController.dispose();
    return result;
  }

  Future<void> _updateStatus(Map<String, dynamic> rescue) async {
    final update = await _statusUpdate(rescue);
    if (update == null) return;
    try {
      await ApiClient.fromEnvironment().updateRescueStatus(
        rescue['id'].toString(),
        update['status']!,
        note: update['note'],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Rescue status updated.')));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Status update failed: $error')));
    }
  }

  Future<void> _assign(Map<String, dynamic> rescue) async {
    if (_organizations.isEmpty || _responders.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No active verified organization and available verified responder are currently eligible.',
          ),
        ),
      );
      return;
    }
    if (rescue['status'] != 'ACCEPTED' &&
        rescue['status'] != 'VOLUNTEER_ASSIGNED') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Move this rescue to Accepted before assigning.'),
        ),
      );
      return;
    }
    final previousOrganizationId =
        (rescue['assigned_organization'] as Map?)?['id']?.toString();
    final previousVolunteerId = (rescue['assigned_responder'] as Map?)?['id']
        ?.toString();
    var organizationId =
        _organizations.any(
          (item) => item['id'].toString() == previousOrganizationId,
        )
        ? previousOrganizationId!
        : _organizations.first['id'].toString();
    var volunteerId =
        _responders.any((item) => item['id'].toString() == previousVolunteerId)
        ? previousVolunteerId!
        : _responders.first['id'].toString();
    final isReassignment =
        rescue['assigned_responder'] != null ||
        rescue['assigned_organization'] != null;
    final reasonController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final selection = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isReassignment ? 'Reassign rescue' : 'Assign rescue'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: organizationId,
                  decoration: const InputDecoration(
                    labelText: 'Verified organization',
                  ),
                  items: [
                    for (final organization in _organizations)
                      DropdownMenuItem(
                        value: organization['id'].toString(),
                        child: Text(organization['name'].toString()),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => organizationId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: volunteerId,
                  decoration: const InputDecoration(
                    labelText: 'Available verified responder',
                  ),
                  items: [
                    for (final responder in _responders)
                      DropdownMenuItem(
                        value: responder['id'].toString(),
                        child: Text(responder['name'].toString()),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => volunteerId = value);
                    }
                  },
                ),
                if (isReassignment) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: reasonController,
                    maxLines: 2,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      labelText: 'Reason for reassignment',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'A reason is required.'
                        : null,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!(formKey.currentState?.validate() ?? false)) return;
                Navigator.pop(context, {
                  'organization_id': organizationId,
                  'volunteer_id': volunteerId,
                  'reason': reasonController.text.trim(),
                });
              },
              child: Text(isReassignment ? 'Reassign' : 'Assign'),
            ),
          ],
        ),
      ),
    );
    reasonController.dispose();
    if (selection == null) return;
    try {
      await ApiClient.fromEnvironment().assignAdminRescue(
        rescueId: rescue['id'].toString(),
        organizationId: selection['organization_id']!,
        volunteerId: selection['volunteer_id']!,
        reason: selection['reason'],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Rescue assignment updated.')),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Assignment failed: $error')));
    }
  }

  Future<void> _escalate(Map<String, dynamic> rescue) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Escalate rescue'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: 'Escalation reason'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'A reason is required.'
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: const Text('Escalate'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null) return;
    try {
      await ApiClient.fromEnvironment().escalateAdminRescue(
        rescueId: rescue['id'].toString(),
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escalation recorded in the audit log.')),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Escalation failed: $error')));
    }
  }

  Future<void> _openRescueMap(Map<String, dynamic> rescue) async {
    final latitude = rescue['latitude'];
    final longitude = rescue['longitude'];
    if (latitude is! num || longitude is! num) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This rescue has no saved GPS position.')),
      );
      return;
    }
    final uri = Uri.https('www.openstreetmap.org', '/', {
      'mlat': latitude.toString(),
      'mlon': longitude.toString(),
      'zoom': '16',
    });
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the rescue map.')),
      );
    }
  }

  Future<List<Map<String, dynamic>>> _historyFor(String rescueId) =>
      _histories.putIfAbsent(
        rescueId,
        () => ApiClient.fromEnvironment().getRescueHistory(rescueId),
      );

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 700 ? 16 : 28),
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Rescue management',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ),
          IconButton(
            tooltip: 'Refresh rescues',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      Text('$_total rescue records • backed by rescue and assignment data'),
      const SizedBox(height: 12),
      TextField(
        controller: _searchController,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _load(resetPage: true),
        decoration: InputDecoration(
          labelText: 'Search ID, animal, emergency, or location',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: IconButton(
            onPressed: () => _load(resetPage: true),
            icon: const Icon(Icons.arrow_forward),
          ),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: 220,
        child: DropdownButtonFormField<String>(
          initialValue: _status,
          decoration: const InputDecoration(labelText: 'Rescue status'),
          items: [
            const DropdownMenuItem(value: 'all', child: Text('All statuses')),
            for (final status in [
              'SUBMITTED',
              'UNDER_REVIEW',
              'NGO_NOTIFIED',
              'ACCEPTED',
              'VOLUNTEER_ASSIGNED',
              'EN_ROUTE',
              'ARRIVED',
              'RESCUED',
              'HOSPITAL_ADMITTED',
              'UNDER_TREATMENT',
              'RECOVERING',
              'REHABILITATED',
              'COMPLETED',
              'CANCELLED',
              'REJECTED',
            ])
              DropdownMenuItem(value: status, child: Text(_title(status))),
          ],
          onChanged: (value) {
            if (value == null) return;
            setState(() => _status = value);
            _load(resetPage: true);
          },
        ),
      ),
      const SizedBox(height: 12),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) _ErrorCard(message: _error!),
      for (final rescue in _rescues)
        Card(
          child: ExpansionTile(
            leading: const CircleAvatar(child: Icon(Icons.pets_outlined)),
            title: Text(
              '${rescue['public_id']} • ${rescue['animal'] ?? 'Animal'}',
            ),
            subtitle: Text(
              '${rescue['emergency']} • ${_title(rescue['status'].toString())}',
            ),
            children: [
              ListTile(
                leading: const Icon(Icons.place_outlined),
                title: Text(
                  rescue['location_text']?.toString() ?? 'No location text',
                ),
                subtitle: Text(
                  rescue['latitude'] != null && rescue['longitude'] != null
                      ? '${rescue['latitude']}, ${rescue['longitude']}'
                      : 'No GPS coordinates stored',
                ),
                trailing: IconButton(
                  tooltip: 'Open map location',
                  onPressed: () => _openRescueMap(rescue),
                  icon: const Icon(Icons.map_outlined),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(
                  (rescue['assigned_responder'] as Map?)?['name']?.toString() ??
                      'No responder assigned',
                ),
                subtitle: Text(
                  (rescue['assigned_organization'] as Map?)?['name']
                          ?.toString() ??
                      'No organization assigned',
                ),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(
                  rescue['reporter_status']?.toString() ??
                      'Reporter information unavailable',
                ),
                subtitle: Text(
                  'Submitted ${_formatDate(rescue['created_at'])}',
                ),
              ),
              FutureBuilder<List<Map<String, dynamic>>>(
                future: _historyFor(rescue['id'].toString()),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const ListTile(
                      leading: Icon(Icons.history),
                      title: Text('Loading rescue history…'),
                    );
                  }
                  if (snapshot.hasError) {
                    return ListTile(
                      leading: const Icon(Icons.error_outline),
                      title: Text('Could not load history: ${snapshot.error}'),
                    );
                  }
                  final history = snapshot.data ?? const [];
                  return ExpansionTile(
                    leading: const Icon(Icons.history),
                    title: const Text('Rescue activity history'),
                    children: [
                      if (history.isEmpty)
                        const ListTile(title: Text('No activity history.')),
                      for (final entry in history)
                        ListTile(
                          title: Text(_title(entry['status'].toString())),
                          subtitle: Text(
                            '${entry['note'] ?? ''} • ${entry['changed_by'] ?? 'Unknown actor'} • '
                            '${_formatDate(entry['created_at'])}',
                          ),
                        ),
                    ],
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _assign(rescue),
                      icon: const Icon(Icons.assignment_ind_outlined),
                      label: const Text('Assign / reassign'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _updateStatus(rescue),
                      icon: const Icon(Icons.sync_alt),
                      label: const Text('Review status'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _escalate(rescue),
                      icon: const Icon(Icons.priority_high),
                      label: const Text('Escalate'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      if (!_loading && _rescues.isEmpty && _error == null)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('No rescue records match these filters.'),
          ),
        ),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            _total == 0
                ? '0 rescues'
                : '${_offset + 1}–${_offset + _rescues.length} of $_total',
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous page',
                onPressed: _loading || _offset == 0
                    ? null
                    : () {
                        _offset = (_offset - _pageSize).clamp(0, _total);
                        _load();
                      },
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: _loading || _offset + _pageSize >= _total
                    ? null
                    : () {
                        _offset += _pageSize;
                        _load();
                      },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(16), child: Text(message)),
  );
}

String _title(String value) => value.isEmpty
    ? value
    : '${value[0].toUpperCase()}${value.substring(1).replaceAll('_', ' ')}';

String _formatDate(dynamic value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return 'Unknown';
  return '${date.toLocal().year}-${date.toLocal().month.toString().padLeft(2, '0')}-'
      '${date.toLocal().day.toString().padLeft(2, '0')}';
}

class AdminReportsScreen extends StatefulWidget {
  const AdminReportsScreen({super.key});

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class AdminDonationsScreen extends StatefulWidget {
  const AdminDonationsScreen({super.key});

  @override
  State<AdminDonationsScreen> createState() => _AdminDonationsScreenState();
}

class _AdminDonationsScreenState extends State<AdminDonationsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _campaigns = const [];
  List<Map<String, dynamic>> _donations = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ApiClient.fromEnvironment();
      final campaigns = await client.donationCampaigns();
      final donations = await client.donations();
      if (!mounted) return;
      setState(() {
        _campaigns = campaigns;
        _donations = donations;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 700 ? 16 : 28),
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'UPI donations',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ),
          IconButton(
            tooltip: 'Refresh donations',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      const SizedBox(height: 4),
      const Text(
        'UPI ID: 9949881730-2@ybl',
        style: TextStyle(color: Color(0xFF64748B)),
      ),
      const SizedBox(height: 16),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) _ErrorCard(message: _error!),
      if (!_loading && _error == null) ...[
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 210,
              child: Card(
                child: ListTile(
                  title: Text(
                    _campaigns.length.toString(),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  subtitle: const Text('Active campaigns'),
                ),
              ),
            ),
            SizedBox(
              width: 210,
              child: Card(
                child: ListTile(
                  title: Text(
                    _donations.length.toString(),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  subtitle: const Text('Donation intents'),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Campaigns',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        if (_campaigns.isEmpty)
          const Card(child: ListTile(title: Text('No active campaigns'))),
        for (final campaign in _campaigns)
          Card(
            child: ListTile(
              leading: const Icon(Icons.volunteer_activism_outlined),
              title: Text(campaign['title']?.toString() ?? 'Campaign'),
              subtitle: Text(
                'Raised ${campaign['raised_amount']} / ${campaign['target_amount']}',
              ),
            ),
          ),
        const SizedBox(height: 20),
        const Text(
          'Donation intent history',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        if (_donations.isEmpty)
          const Card(
            child: ListTile(title: Text('No UPI donation intents')),
          ),
        for (final donation in _donations)
          Card(
            child: ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(
                '${donation['amount']} • ${donation['status']?.toString() ?? 'created'}',
              ),
              subtitle: Text(
                'Intent ${donation['provider_order_id']} • '
                'Campaign ${donation['campaign_id']}',
              ),
            ),
          ),
      ],
    ],
  );
}

class AdminAuditScreen extends StatefulWidget {
  const AdminAuditScreen({super.key});

  @override
  State<AdminAuditScreen> createState() => _AdminAuditScreenState();
}

class _AdminAuditScreenState extends State<AdminAuditScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _logs = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final logs = await ApiClient.fromEnvironment().adminAuditLogs();
      if (!mounted) return;
      setState(() {
        _logs = logs;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 700 ? 16 : 28),
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Administrator audit log',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ),
          IconButton(
            tooltip: 'Refresh audit log',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) _ErrorCard(message: _error!),
      if (!_loading && _error == null && _logs.isEmpty)
        const Card(child: ListTile(title: Text('No audit events'))),
      for (final log in _logs)
        Card(
          child: ListTile(
            leading: const Icon(Icons.history),
            title: Text(log['action']?.toString() ?? 'Audit event'),
            subtitle: Text(
              '${log['resource_type'] ?? ''} • ${log['resource_id'] ?? ''}\n'
              '${log['details'] ?? ''}',
            ),
          ),
        ),
    ],
  );
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _reports = const {};
  List<Map<String, dynamic>> _logs = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ApiClient.fromEnvironment();
      final reports = await client.adminReports();
      final logs = await client.adminAuditLogs();
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _logs = logs;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 700 ? 16 : 28),
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Reports and audit',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ),
          IconButton(
            tooltip: 'Refresh reports',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      const Text(
        'Database-backed rescue, adoption, donation and audit records',
      ),
      const SizedBox(height: 16),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null) _ErrorCard(message: _error!),
      if (!_loading && _error == null) ...[
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _metric('Adoption applications', _reports['adoption_applications']),
            _metric('UPI donation intents', _reports['donation_intents']),
            _metric('Audit events', _reports['audit_events']),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Rescue status distribution',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        for (final item
            in (_reports['rescue_status'] is List
                ? _reports['rescue_status'] as List
                : const []))
          if (item is Map)
            Card(
              child: ListTile(
                title: Text(_title(item['status'].toString())),
                trailing: Text(item['count'].toString()),
              ),
            ),
        const SizedBox(height: 16),
        const Text(
          'Recent audit activity',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        if (_logs.isEmpty)
          const Card(
            child: ListTile(title: Text('No audit activity recorded yet.')),
          ),
        for (final log in _logs)
          Card(
            child: ListTile(
              leading: const Icon(Icons.history),
              title: Text('${log['action']} • ${log['resource_type']}'),
              subtitle: Text(
                '${log['actor_id'] ?? 'System'} • ${_formatDate(log['created_at'])}',
              ),
            ),
          ),
      ],
    ],
  );

  Widget _metric(String label, dynamic value) => SizedBox(
    width: 210,
    child: Card(
      child: ListTile(
        leading: const Icon(Icons.analytics_outlined),
        title: Text(
          value is num ? value.toString() : '0',
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        subtitle: Text(label),
      ),
    ),
  );
}
