import 'package:flutter/material.dart';

import '../../../core/api/api_client.dart';

class VeterinaryWorkspace extends StatefulWidget {
  const VeterinaryWorkspace({super.key, required this.section});

  final String section;

  @override
  State<VeterinaryWorkspace> createState() => _VeterinaryWorkspaceState();
}

class _VeterinaryWorkspaceState extends State<VeterinaryWorkspace> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _profile = const {};
  List<Map<String, dynamic>> _records = const [];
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
      final profile = await client.veterinarianProfile();
      final records = await client.medicalRecords();
      final rescues = await client.listRescues();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _records = records;
        _rescues = rescues;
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
  Widget build(BuildContext context) {
    final admissions = _rescues.where((rescue) {
      return {
        'HOSPITAL_ADMITTED',
        'UNDER_TREATMENT',
        'RECOVERING',
      }.contains(rescue['status']);
    }).toList();
    final compact = MediaQuery.sizeOf(context).width < 700;
    return ListView(
      padding: EdgeInsets.all(compact ? 16 : 28),
      children: [
        Text(
          'Veterinarian ${widget.section}',
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
        ),
        Text(
          'Verification: ${_profile['verification_status'] ?? 'checking'}',
          style: const TextStyle(color: Color(0xFF64748B)),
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
          if (widget.section == 'Appointments')
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Appointment scheduling unavailable'),
                subtitle: Text(
                  'The backend does not currently provide a veterinarian appointment API.',
                ),
              ),
            ),
          if (widget.section == 'Admissions')
            ...[
              if (admissions.isEmpty)
                const Card(child: ListTile(title: Text('No treatment admissions'))),
              for (final rescue in admissions)
                Card(
                  child: ListTile(
                    title: Text(
                      '${rescue['public_id']} • ${rescue['animal']}',
                    ),
                    subtitle: Text(rescue['status']?.toString() ?? ''),
                  ),
                ),
            ],
          if (widget.section == 'Patients' ||
              widget.section == 'Records')
            ...[
              if (_records.isEmpty)
                const Card(child: ListTile(title: Text('No medical records'))),
              for (final record in _records)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.medical_services_outlined),
                    title: Text(record['diagnosis']?.toString() ?? 'Assessment'),
                    subtitle: Text(
                      '${record['treatment']} • ${record['recovery_status']}',
                    ),
                  ),
                ),
            ],
        ],
      ],
    );
  }
}
