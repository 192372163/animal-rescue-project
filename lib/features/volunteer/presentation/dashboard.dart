import 'package:flutter/material.dart';
import '../../../core/api/api_client.dart';

class VolunteerDashboard extends StatefulWidget {
  const VolunteerDashboard({super.key});

  @override
  State<VolunteerDashboard> createState() => _VolunteerDashboardState();
}

class _VolunteerDashboardState extends State<VolunteerDashboard> {
  bool _loading = true;
  String? _error;
  bool _available = false;
  bool _availabilityLoading = false;
  List<Map<String, dynamic>> _rescues = const [];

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
      final rescues = await client.volunteerRescues();
      final profile = await client.registerVolunteer();
      if (!mounted) return;
      setState(() {
        _rescues = rescues;
        _available = profile['available'] == true;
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
              'Volunteer workspace',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ),
          OutlinedButton.icon(
            onPressed: _toggleAvailability,
            icon: Icon(
              _available
                  ? Icons.check_circle_outline
                  : Icons.radio_button_unchecked,
            ),
            label: Text(_available ? 'Available' : 'Unavailable'),
          ),
        ],
      ),
      const Text('Availability and assigned rescue tasks'),
      const SizedBox(height: 16),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(_error!),
          ),
        ),
      if (!_loading && _error == null && _rescues.isEmpty)
        const Card(child: ListTile(title: Text('No assigned rescue tasks'))),
      for (final rescue in _rescues)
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
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final status in const [
                      ('EN_ROUTE', 'On the way'),
                      ('ARRIVED', 'Confirm arrival'),
                      ('RESCUED', 'Animal rescued'),
                      ('HOSPITAL_ADMITTED', 'Hospital transfer'),
                      ('COMPLETED', 'Complete rescue'),
                    ])
                      OutlinedButton(
                        onPressed: () =>
                            _update(rescue['id'].toString(), status.$1),
                        child: Text(status.$2),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      const SizedBox(height: 16),
      const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Safety: do not approach aggressive animals. Stop location sharing after task completion.',
          ),
        ),
      ),
    ],
  );

  Future<void> _toggleAvailability() async {
    if (_availabilityLoading) return;
    setState(() => _availabilityLoading = true);
    try {
      final client = ApiClient.fromEnvironment();
      final profile = await client.registerVolunteer();
      final volunteerId = profile['id']?.toString();
      if (volunteerId == null) {
        throw StateError('Volunteer profile did not return an ID.');
      }
      await client.setVolunteerAvailability(
        volunteerId: volunteerId,
        available: !_available,
      );
      if (!mounted) return;
      setState(() => _available = !_available);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _available
                ? 'Volunteer availability set to available.'
                : 'Volunteer availability set to unavailable.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _availabilityLoading = false);
    }
  }

  Future<void> _update(String rescueId, String status) async {
    try {
      await ApiClient.fromEnvironment().updateRescueStatus(rescueId, status);
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }
}

class VolunteerTrainingScreen extends StatelessWidget {
  const VolunteerTrainingScreen({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 700 ? 16 : 28),
    children: const [
      Text(
        'Volunteer training',
        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
      ),
      SizedBox(height: 16),
      Card(
        child: ListTile(
          leading: Icon(Icons.health_and_safety_outlined),
          title: Text('Animal safety'),
          subtitle: Text(
            'Do not approach aggressive or unfamiliar animals without a safe plan.',
          ),
        ),
      ),
      Card(
        child: ListTile(
          leading: Icon(Icons.assignment_outlined),
          title: Text('Rescue task workflow'),
          subtitle: Text(
            'Use assigned rescue statuses to report progress accurately.',
          ),
        ),
      ),
      Card(
        child: ListTile(
          leading: Icon(Icons.location_off_outlined),
          title: Text('Location privacy'),
          subtitle: Text(
            'Stop location sharing after the assigned task is completed.',
          ),
        ),
      ),
    ],
  );
}
