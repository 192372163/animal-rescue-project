import 'package:flutter/material.dart';
import '../../../core/api/api_client.dart';

class NgoDashboard extends StatefulWidget {
  const NgoDashboard({super.key, this.incomingOnly = false, this.section = 'Operations'});

  final bool incomingOnly;
  final String section;

  @override
  State<NgoDashboard> createState() => _NgoDashboardState();
}

class _NgoDashboardState extends State<NgoDashboard> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rescues = const [];
  Map<String, dynamic> _organization = const {};
  List<Map<String, dynamic>> _volunteers = const [];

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
      final rescues = await client.listRescues();
      final organization = await client.organizationProfile();
      final volunteers = await client.availableVolunteers();
      if (!mounted) return;
      setState(() {
        _rescues = rescues;
        _organization = organization;
        _volunteers = volunteers;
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

  Future<void> _accept(Map<String, dynamic> rescue) async {
    final organizationId = _organization['id']?.toString();
    if (organizationId == null) return;
    try {
      await ApiClient.fromEnvironment().acceptRescue(
        rescue['id'].toString(),
        organizationId,
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not accept rescue: $error')),
      );
    }
  }

  Future<void> _assign(Map<String, dynamic> rescue) async {
    if (_volunteers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No verified available volunteers')),
      );
      return;
    }
    final volunteerId = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Assign volunteer'),
        children: [
          for (final volunteer in _volunteers)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, volunteer['id'].toString()),
              child: Text(volunteer['display_name']?.toString() ?? 'Volunteer'),
            ),
        ],
      ),
    );
    if (volunteerId == null) return;
    try {
      await ApiClient.fromEnvironment().assignVolunteer(
        rescue['id'].toString(),
        volunteerId,
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not assign volunteer: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final incoming = _rescues.where((r) => r['status'] == 'SUBMITTED').length;
    final active = _rescues
        .where(
          (r) => !{'COMPLETED', 'CANCELLED', 'REJECTED'}.contains(r['status']),
        )
        .length;
    final completed = _rescues.where((r) => r['status'] == 'COMPLETED').length;
    final visibleRescues = widget.incomingOnly
        ? _rescues.where((r) => r['status'] == 'SUBMITTED').toList()
        : _rescues;
    return ListView(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 700 ? 16 : 28),
      children: [
        const Text(
          'NGO operations',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
        ),
        Text(_organization['name']?.toString() ?? 'Organization'),
        const SizedBox(height: 16),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_error!),
            ),
          ),
        if (!_loading && _error == null)
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _metric('Incoming', incoming.toString(), Icons.inbox),
              _metric('Active', active.toString(), Icons.route),
              _metric('Completed', completed.toString(), Icons.check_circle),
              _metric('Total', _rescues.length.toString(), Icons.list_alt),
            ],
          ),
        const SizedBox(height: 20),
        Text(
          widget.incomingOnly ? 'Incoming rescue requests' : 'Rescue queue',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        if (!_loading && _error == null && visibleRescues.isEmpty)
          Card(
            child: ListTile(
              title: Text(
                widget.incomingOnly
                    ? 'No incoming rescue requests'
                    : 'No rescue requests',
              ),
            ),
          ),
        for (final rescue in visibleRescues)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${rescue['public_id']} • ${rescue['animal']}',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  Text('${rescue['emergency']} • ${rescue['status']}'),
                  if (widget.section != 'Shelter' &&
                      widget.section != 'Analytics' &&
                      rescue['status'] == 'SUBMITTED')
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: () => _accept(rescue),
                        child: const Text('Accept rescue'),
                      ),
                    ),
                  if (rescue['status'] == 'ACCEPTED')
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton(
                        onPressed: () => _assign(rescue),
                        child: const Text('Assign volunteer'),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _metric(String label, String value, IconData icon) => SizedBox(
    width: 160,
    child: Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(value, style: const TextStyle(fontWeight: FontWeight.w900)),
        subtitle: Text(label),
      ),
    ),
  );
}
