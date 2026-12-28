import 'package:flutter/material.dart';
import '../../../core/api/api_client.dart';

class VeterinaryDashboard extends StatefulWidget {
  const VeterinaryDashboard({super.key});

  @override
  State<VeterinaryDashboard> createState() => _VeterinaryDashboardState();
}

class _VeterinaryDashboardState extends State<VeterinaryDashboard> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _records = const [];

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
      final records = await ApiClient.fromEnvironment().medicalRecords();
      if (!mounted) return;
      setState(() {
        _records = records;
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

  Future<void> _createRecord() async {
    final animalController = TextEditingController();
    final diagnosisController = TextEditingController();
    final treatmentController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create medical record'),
        content: Form(
          key: formKey,
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: animalController,
                  decoration: const InputDecoration(
                    labelText: 'Animal record ID',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Animal record ID is required.'
                      : null,
                ),
                TextFormField(
                  controller: diagnosisController,
                  decoration: const InputDecoration(labelText: 'Diagnosis'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Diagnosis is required.'
                      : null,
                ),
                TextFormField(
                  controller: treatmentController,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Treatment'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Treatment is required.'
                      : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (result != true) {
      animalController.dispose();
      diagnosisController.dispose();
      treatmentController.dispose();
      return;
    }
    try {
      await ApiClient.fromEnvironment().createMedicalRecord(
        animalId: animalController.text.trim(),
        diagnosis: diagnosisController.text.trim(),
        treatment: treatmentController.text.trim(),
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Medical record created.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not create record: $error')),
      );
    } finally {
      animalController.dispose();
      diagnosisController.dispose();
      treatmentController.dispose();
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
              'Clinical workspace',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
            ),
          ),
          IconButton(
            tooltip: 'Create medical record',
            onPressed: _createRecord,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      const Text('Authorized animal healthcare operations'),
      const SizedBox(height: 16),
      if (_loading) const LinearProgressIndicator(),
      if (_error != null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(_error!),
          ),
        ),
      if (!_loading && _error == null && _records.isEmpty)
        const Card(
          child: ListTile(
            title: Text('No medical records'),
            subtitle: Text('Only authorized veterinary records appear here.'),
          ),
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
      const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Medical record creation is restricted to authenticated veterinarian accounts.',
          ),
        ),
      ),
    ],
  );
}
