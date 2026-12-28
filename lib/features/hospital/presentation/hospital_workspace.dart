import 'package:flutter/material.dart';

import '../../../core/api/api_client.dart';

class HospitalWorkspace extends StatefulWidget {
  const HospitalWorkspace({super.key, required this.section});

  final String section;

  @override
  State<HospitalWorkspace> createState() => _HospitalWorkspaceState();
}

class _HospitalWorkspaceState extends State<HospitalWorkspace> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _hospital = const {};
  List<Map<String, dynamic>> _records = const [];
  List<Map<String, dynamic>> _rescues = const [];
  List<Map<String, dynamic>> _appointments = const [];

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
      final hospital = await client.hospitalProfile();
      final records = await client.medicalRecords();
      final rescues = await client.listRescues();
      final appointments = widget.section == 'Appointments'
          ? await client.appointments()
          : const <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _hospital = hospital;
        _records = records;
        _rescues = rescues;
        _appointments = appointments;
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

  Future<void> _createAppointment() async {
    final animalController = TextEditingController();
    final veterinarianController = TextEditingController();
    final reasonController = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Schedule referral appointment'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: animalController,
                decoration: const InputDecoration(labelText: 'Animal ID'),
              ),
              TextField(
                controller: veterinarianController,
                decoration: const InputDecoration(labelText: 'Veterinarian profile ID'),
              ),
              TextField(
                controller: reasonController,
                decoration: const InputDecoration(labelText: 'Reason'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Schedule'),
          ),
        ],
      ),
    );
    if (created != true) return;
    if (animalController.text.trim().isEmpty ||
        veterinarianController.text.trim().isEmpty ||
        reasonController.text.trim().isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Animal, veterinarian and reason are required.'),
        ),
      );
      return;
    }
    try {
      await ApiClient.fromEnvironment().createAppointment(
        animalId: animalController.text.trim(),
        scheduledAt: DateTime.now().add(const Duration(hours: 1)),
        reason: reasonController.text.trim(),
        veterinarianId: veterinarianController.text.trim(),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not schedule appointment: $error')),
      );
    } finally {
      animalController.dispose();
      veterinarianController.dispose();
      reasonController.dispose();
    }
  }

  Future<void> _updateAppointment(
    Map<String, dynamic> appointment,
    String status, {
    DateTime? scheduledAt,
  }) async {
    try {
      await ApiClient.fromEnvironment().updateAppointment(
        appointmentId: appointment['id'].toString(),
        status: status,
        scheduledAt: scheduledAt,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Appointment $status.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update appointment: $error')),
      );
    }
  }

  Future<void> _rescheduleAppointment(
    Map<String, dynamic> appointment,
  ) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(
            appointment['scheduled_at']?.toString() ?? '',
          )?.toLocal() ??
          DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null) return;
    final existing = DateTime.tryParse(
      appointment['scheduled_at']?.toString() ?? '',
    )?.toLocal();
    await _updateAppointment(
      appointment,
      'rescheduled',
      scheduledAt: DateTime(
        date.year,
        date.month,
        date.day,
        existing?.hour ?? 10,
        existing?.minute ?? 0,
      ),
    );
  }

  List<Map<String, dynamic>> get _admissions => _rescues.where((rescue) {
    final status = rescue['status']?.toString();
    return {
      'HOSPITAL_ADMITTED',
      'UNDER_TREATMENT',
      'RECOVERING',
    }.contains(status);
  }).toList();

  Future<void> _updateStatus(Map<String, dynamic> rescue, String status) async {
    try {
      await ApiClient.fromEnvironment().updateRescueStatus(
        rescue['id'].toString(),
        status,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rescue status updated to $status.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update rescue: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 700;
    return ListView(
      padding: EdgeInsets.all(compact ? 16 : 28),
      children: [
        Text(
          widget.section,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 4),
        Text(
          _hospital['name']?.toString() ??
              'Hospital operations workspace',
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
          if (widget.section == 'Profile')
            Card(
              child: ListTile(
                leading: const Icon(Icons.local_hospital_outlined),
                title: Text(_hospital['name']?.toString() ?? 'Hospital'),
                subtitle: Text(
                  'Verification: ${_hospital['verification_status'] ?? 'pending'}\n'
                  'Status: ${_hospital['active'] == true ? 'Active' : 'Inactive'}',
                ),
              ),
            ),
          if (widget.section == 'Appointments')
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: _createAppointment,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Schedule referral appointment'),
                ),
                const SizedBox(height: 8),
                if (_appointments.isEmpty)
                  const Card(
                    child: ListTile(title: Text('No appointments')),
                  ),
                for (final appointment in _appointments)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.calendar_month_outlined),
                      title: Text(appointment['reason']?.toString() ?? 'Appointment'),
                      subtitle: Text(
                        'Animal ${appointment['animal_id']} • Veterinarian ${appointment['veterinarian_id']} • ${appointment['scheduled_at']}',
                      ),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          if (appointment['status'] == 'scheduled')
                            IconButton(
                              tooltip: 'Accept',
                              onPressed: () =>
                                  _updateAppointment(appointment, 'accepted'),
                              icon: const Icon(Icons.check_circle_outline),
                            ),
                          if (appointment['status'] == 'scheduled' ||
                              appointment['status'] == 'accepted')
                            IconButton(
                              tooltip: 'Reschedule',
                              onPressed: () =>
                                  _rescheduleAppointment(appointment),
                              icon: const Icon(Icons.edit_calendar_outlined),
                            ),
                          if (appointment['status'] != 'cancelled' &&
                              appointment['status'] != 'completed')
                            IconButton(
                              tooltip: 'Reject',
                              onPressed: () =>
                                  _updateAppointment(appointment, 'rejected'),
                              icon: const Icon(Icons.block_outlined),
                            ),
                          if (appointment['status'] != 'cancelled' &&
                              appointment['status'] != 'completed')
                            IconButton(
                              tooltip: 'Cancel',
                              onPressed: () =>
                                  _updateAppointment(appointment, 'cancelled'),
                              icon: const Icon(Icons.cancel_outlined),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          if (widget.section == 'Admissions')
            ...[
              if (_admissions.isEmpty)
                const Card(
                  child: ListTile(title: Text('No active admissions')),
                ),
              for (final rescue in _admissions)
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
                        Text(rescue['status']?.toString() ?? ''),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: () =>
                                  _updateStatus(rescue, 'UNDER_TREATMENT'),
                              child: const Text('Start treatment'),
                            ),
                            OutlinedButton(
                              onPressed: () =>
                                  _updateStatus(rescue, 'RECOVERING'),
                              child: const Text('Mark recovering'),
                            ),
                            OutlinedButton(
                              onPressed: () =>
                                  _updateStatus(rescue, 'REHABILITATED'),
                              child: const Text('Mark rehabilitated'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          if (widget.section == 'Patients' ||
              widget.section == 'Records')
            ...[
              if (_records.isEmpty)
                const Card(
                  child: ListTile(title: Text('No medical records')),
                ),
              for (final record in _records)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.medical_services_outlined),
                    title: Text(
                      record['diagnosis']?.toString() ?? 'Patient assessment',
                    ),
                    subtitle: Text(
                      '${record['treatment']} • ${record['recovery_status']}',
                    ),
                    trailing: record['discharged'] == true
                        ? const Text('Discharged')
                        : const Text('In care'),
                  ),
                ),
            ],
        ],
      ],
    );
  }
}
