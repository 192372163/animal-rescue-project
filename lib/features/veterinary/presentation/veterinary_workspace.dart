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
      final profile = await client.veterinarianProfile();
      final records = await client.medicalRecords();
      final rescues = await client.listRescues();
      final appointments = widget.section == 'Appointments'
          ? await client.appointments()
          : const <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _profile = profile;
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
    final reasonController = TextEditingController();
    DateTime scheduledAt = DateTime.now().add(const Duration(hours: 1));
    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Schedule appointment'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: animalController,
                  decoration: const InputDecoration(labelText: 'Animal ID'),
                ),
                TextField(
                  controller: reasonController,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: scheduledAt,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (date == null) return;
                    setDialogState(() => scheduledAt = DateTime(
                      date.year,
                      date.month,
                      date.day,
                      scheduledAt.hour,
                      scheduledAt.minute,
                    ));
                  },
                  child: Text(scheduledAt.toLocal().toString()),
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
      ),
    );
    if (created != true) return;
    if (animalController.text.trim().isEmpty ||
        reasonController.text.trim().isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Animal ID and reason are required.')),
      );
      return;
    }
    try {
      await ApiClient.fromEnvironment().createAppointment(
        animalId: animalController.text.trim(),
        scheduledAt: scheduledAt,
        reason: reasonController.text.trim(),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not schedule appointment: $error')),
      );
    } finally {
      animalController.dispose();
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
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: _createAppointment,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Schedule appointment'),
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
                        'Animal ${appointment['animal_id']} • ${appointment['scheduled_at']} • ${appointment['status']}',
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
                          if (appointment['status'] == 'scheduled' ||
                              appointment['status'] == 'accepted')
                            IconButton(
                              tooltip: 'Complete',
                              onPressed: () =>
                                  _updateAppointment(appointment, 'completed'),
                              icon: const Icon(Icons.task_alt),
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
