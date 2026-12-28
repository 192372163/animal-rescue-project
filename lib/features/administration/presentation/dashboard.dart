import 'package:flutter/material.dart';

import '../../../core/api/api_client.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key, this.onNavigate});

  final ValueChanged<int>? onNavigate;

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _analytics = const {};
  Map<String, dynamic> _activity = const {};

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
      final api = ApiClient.fromEnvironment();
      final results = await Future.wait([
        api.adminAnalytics(),
        api.adminActivity(),
      ]);
      if (!mounted) return;
      setState(() {
        _analytics = results[0];
        _activity = results[1];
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Platform administration',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                ),
                Text('Live counts and recent records from the PawSOS database'),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh dashboard',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(_error!),
          ),
        ),
      if (!_loading && _error == null) ...[
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _metric('Registered users', _analytics['users'], 1),
            _metric('Citizens', _analytics['citizens'], 1),
            _metric('Volunteers', _analytics['volunteers'], 1),
            _metric(
              'Verified volunteers',
              _analytics['verified_volunteers'],
              2,
            ),
            _metric('NGOs', _analytics['registered_ngos'], 2),
            _metric('Veterinarians', _analytics['veterinarians'], 1),
            _metric('Hospitals', _analytics['hospitals'], 2),
            _metric(
              'Pending verifications',
              _analytics['pending_verifications'],
              2,
            ),
            _metric('All rescues', _analytics['rescues'], 3),
            _metric('Active rescues', _analytics['active_rescues'], 3),
            _metric('Completed rescues', _analytics['completed_rescues'], 4),
            _metric('Cancelled rescues', _analytics['cancelled_rescues'], 4),
            _metric(
              'Adoption applications',
              _analytics['adoption_applications'],
              4,
            ),
            _metric('UPI donation intents', _analytics['donation_intents'], 4),
          ],
        ),
        const SizedBox(height: 24),
        _sectionTitle(
          'Pending approvals',
          onTap: () => widget.onNavigate?.call(2),
        ),
        _recordList(
          _activity['pending_approvals'],
          emptyText: 'There are no pending verification records.',
          leading: Icons.verified_user_outlined,
          onTap: () => widget.onNavigate?.call(2),
          label: (item) =>
              '${item['type']}: ${item['name'] ?? (item['applicant'] is Map ? item['applicant']['name'] : 'Applicant')}',
          detail: (item) =>
              '${item['status']} • submitted ${_formatDate(item['submitted_at'])}',
        ),
        const SizedBox(height: 16),
        _sectionTitle(
          'Unresolved rescue cases',
          onTap: () => widget.onNavigate?.call(3),
        ),
        _recordList(
          _activity['unresolved_rescues'],
          emptyText: 'There are no unresolved rescue cases.',
          leading: Icons.pets_outlined,
          onTap: () => widget.onNavigate?.call(3),
          label: (item) =>
              '${item['public_id']} • ${item['animal'] ?? 'Animal'}',
          detail: (item) =>
              '${item['status']} • ${item['location_text'] ?? 'Location unavailable'}',
        ),
        const SizedBox(height: 16),
        _sectionTitle('Recent administrative activity'),
        _recordList(
          _activity['recent_activities'],
          emptyText: 'No administrative actions have been recorded yet.',
          leading: Icons.history,
          label: (item) => '${item['action']} • ${item['resource_type']}',
          detail: (item) =>
              '${item['actor_id'] ?? 'System'} • ${_formatDate(item['created_at'])}',
        ),
      ],
    ],
  );

  Widget _metric(String label, dynamic value, int destination) => SizedBox(
    width: 190,
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onNavigate == null
            ? null
            : () => widget.onNavigate!(destination),
        child: ListTile(
          leading: const Icon(Icons.analytics_outlined),
          title: Text(
            value is num ? '$value' : 'N/A',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
          subtitle: Text(label),
        ),
      ),
    ),
  );

  Widget _sectionTitle(String title, {VoidCallback? onTap}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        if (onTap != null)
          TextButton(onPressed: onTap, child: const Text('View all')),
      ],
    ),
  );

  Widget _recordList(
    dynamic records, {
    required String emptyText,
    required IconData leading,
    required String Function(Map item) label,
    required String Function(Map item) detail,
    VoidCallback? onTap,
  }) {
    if (records is! List || records.isEmpty) {
      return Card(
        child: ListTile(leading: Icon(leading), title: Text(emptyText)),
      );
    }
    return Card(
      child: Column(
        children: [
          for (final record in records)
            if (record is Map)
              ListTile(
                leading: Icon(leading),
                title: Text(label(record)),
                subtitle: Text(detail(record)),
                onTap: onTap,
              ),
        ],
      ),
    );
  }
}

String _formatDate(dynamic value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  if (date == null) return 'Unknown date';
  return '${date.toLocal().year}-${date.toLocal().month.toString().padLeft(2, '0')}-'
      '${date.toLocal().day.toString().padLeft(2, '0')}';
}
