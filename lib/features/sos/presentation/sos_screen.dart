import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/models/rescue_draft.dart';
import '../../../core/api/api_client.dart';
import '../../../core/location/current_location_service.dart';
import '../../../core/models/location_selection.dart';
import '../../maps/presentation/rescue_map_screen.dart';

class SOSScreen extends StatefulWidget {
  const SOSScreen({
    super.key,
    this.initialEmergency,
    this.initialLocation,
    this.locationProvider,
    this.onLocationSelected,
  });
  static const draftStorageKey = 'pawsos.sos.draft.v1';

  final String? initialEmergency;
  final LocationSelection? initialLocation;
  final Future<LocationSelection> Function()? locationProvider;
  final ValueChanged<LocationSelection>? onLocationSelected;

  @override
  State<SOSScreen> createState() => _SOSScreenState();
}

class _SOSScreenState extends State<SOSScreen> {
  static const _emergencyTypes = [
    'Road accident',
    'Visible injury',
    'Bleeding',
    'Unable to move',
    'Trapped',
    'Abandoned',
    'Sick',
    'Animal abuse',
    'Other',
  ];

  int _step = 0;
  String _animal = 'Dog';
  String _emergency = '';
  bool _savingDraft = false;
  bool _submitting = false;
  final _locationController = TextEditingController();
  bool _loadingDraft = true;
  double? _latitude;
  double? _longitude;
  bool _locationEdited = false;

  @override
  void initState() {
    super.initState();
    _emergency = _emergencyTypes.contains(widget.initialEmergency)
        ? widget.initialEmergency!
        : '';
    final initialLocation = widget.initialLocation;
    if (initialLocation != null) _applyLocation(initialLocation);
    _loadDraft();
  }

  @override
  void didUpdateWidget(covariant SOSScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final initialLocation = widget.initialLocation;
    if (!_locationEdited && initialLocation != oldWidget.initialLocation) {
      if (initialLocation == null) {
        _latitude = null;
        _longitude = null;
        _locationController.clear();
      } else {
        _applyLocation(initialLocation);
      }
    }
  }

  @override
  void dispose() {
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _loadDraft() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(SOSScreen.draftStorageKey);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final draft = RescueDraft.fromJson(decoded);
          if (mounted) {
            setState(() {
              _animal = draft.animal;
              final emergency = widget.initialEmergency ?? draft.emergency;
              _emergency = _emergencyTypes.contains(emergency) ? emergency : '';
              _savingDraft = true;
              _loadingDraft = false;
            });
          }
          return;
        }
      }
      if (mounted) setState(() => _loadingDraft = false);
    } catch (error) {
      if (mounted) {
        setState(() => _loadingDraft = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not restore the SOS draft: $error')),
        );
      }
    }
  }

  Future<void> _saveDraft() async {
    final draft = RescueDraft(animal: _animal, emergency: _emergency);
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = await preferences.setString(
        SOSScreen.draftStorageKey,
        jsonEncode(draft.toJson()),
      );
      if (!mounted) return;
      if (!saved) throw StateError('Local storage did not confirm the write.');
      setState(() => _savingDraft = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Draft saved on this device. Not sent.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save the SOS draft: $error')),
        );
      }
    }
  }

  void _showUnavailable(String feature) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$feature unavailable'),
        content: const Text(
          'This device integration is not configured. You can continue the report without it; nothing has been sent.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 700;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Report emergency'),
        actions: [
          TextButton(
            onPressed: _loadingDraft ? null : _saveDraft,
            child: const Text('Save draft'),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: EdgeInsets.all(compact ? 16 : 24),
            children: [
              if (_loadingDraft) const LinearProgressIndicator(),
              LinearProgressIndicator(
                value: (_step + 1) / 4,
                minHeight: 7,
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(height: 16),
              Text(
                'Step ${_step + 1} of 4',
                style: const TextStyle(
                  color: Color(0xFF64748B),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                switch (_step) {
                  0 => 'What animal needs help?',
                  1 => 'What is the emergency?',
                  2 => 'Location and evidence',
                  _ => 'Review the report',
                },
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (_step == 0 && widget.initialEmergency != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Report type: $_emergency',
                  style: const TextStyle(
                    color: Color(0xFFE5484D),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (_step == 0)
                _choiceGrid(
                  ['Dog', 'Cat', 'Cow', 'Bird', 'Horse', 'Other', 'Unknown'],
                  _animal,
                  (v) => setState(() => _animal = v),
                ),
              if (_step == 1)
                _choiceGrid(
                  _emergencyTypes,
                  _emergency,
                  (v) => setState(() => _emergency = v),
                ),
              if (_step == 1 && _emergency.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Select the emergency type to continue.',
                    style: TextStyle(
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (_step == 2)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _locationController,
                      textInputAction: TextInputAction.done,
                      onChanged: (_) {
                        _locationEdited = true;
                        _latitude = null;
                        _longitude = null;
                      },
                      decoration: const InputDecoration(
                        labelText: 'Location or nearby landmark',
                        hintText: 'Enter a location voluntarily',
                        prefixIcon: Icon(Icons.location_on_outlined),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _useGpsLocation,
                      icon: const Icon(Icons.my_location),
                      label: Text(
                        _latitude == null
                            ? 'Use current location'
                            : 'Refresh current location',
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _chooseLocationOnMap,
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('Choose on map'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () =>
                          _showUnavailable('Camera and gallery upload'),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Add photo or video'),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Photos are optional. If the location is unsafe, report first and stay away.',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Location text is not stored in the local draft.',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              if (_step == 3)
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$_animal • $_emergency',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Location: ${_locationController.text.trim().isEmpty ? 'Not provided' : _locationController.text.trim()}',
                        ),
                        const SizedBox(height: 8),
                        const Text('Evidence: No media added'),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF3D6),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'Submitting creates a real backend rescue record. Emergency providers are not notified until the rescue workflow is connected.',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_savingDraft) ...[
                const SizedBox(height: 12),
                const Text(
                  'Draft saved on this device • Not Sent',
                  style: TextStyle(
                    color: Color(0xFFE5484D),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Row(
                children: [
                  if (_step > 0)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => setState(() => _step--),
                        child: const Text('Back'),
                      ),
                    ),
                  if (_step > 0) const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE5484D),
                      ),
                      onPressed:
                          _submitting || (_step == 1 && _emergency.isEmpty)
                          ? null
                          : (_step < 3
                                ? () => setState(() => _step++)
                                : _submitEmergency),
                      child: Text(
                        _submitting
                            ? 'Submitting...'
                            : (_step < 3 ? 'Continue' : 'Submit emergency'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _choiceGrid(
    List<String> choices,
    String selected,
    ValueChanged<String> onSelected,
  ) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final choice in choices)
          ChoiceChip(
            label: Text(choice),
            selected: choice == selected,
            onSelected: (_) => onSelected(choice),
          ),
      ],
    );
  }

  Future<void> _useGpsLocation() async {
    try {
      final location =
          await (widget.locationProvider ??
              CurrentLocationService.getCurrentLocation)();
      if (!mounted) return;
      setState(() {
        _applyLocation(location);
        _locationEdited = true;
      });
      widget.onLocationSelected?.call(location);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not get current location: $error. Enter it manually or choose it on the map.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _chooseLocationOnMap() async {
    final location = await Navigator.of(context).push<LocationSelection>(
      MaterialPageRoute(
        builder: (_) => RescueMapScreen(
          selectLocation: true,
          initialLocation: widget.initialLocation,
          locationProvider: widget.locationProvider,
          onLocationSelected: (selection) =>
              Navigator.of(context).pop(selection),
        ),
      ),
    );
    if (!mounted || location == null) return;
    setState(() {
      _applyLocation(location);
      _locationEdited = true;
    });
    widget.onLocationSelected?.call(location);
  }

  void _applyLocation(LocationSelection location) {
    _latitude = location.latitude;
    _longitude = location.longitude;
    _locationController.text = location.displayLabel;
  }

  Future<void> _submitEmergency() async {
    setState(() => _submitting = true);
    try {
      final client = ApiClient.fromEnvironment();
      final result = await client.createRescue(
        animal: _animal,
        emergency: _emergency,
        locationText: _locationController.text.trim().isEmpty
            ? null
            : _locationController.text.trim(),
        latitude: _latitude,
        longitude: _longitude,
      );
      if (!mounted) return;
      final publicId = result['public_id']?.toString();
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(SOSScreen.draftStorageKey);
      if (!mounted) return;
      setState(() {
        _savingDraft = false;
        _submitting = false;
      });
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          icon: const Icon(
            Icons.check_circle_outline,
            size: 40,
            color: Color(0xFF168C80),
          ),
          title: const Text('Emergency report submitted'),
          content: Text(
            publicId == null
                ? 'PawSOS received the report.'
                : 'PawSOS rescue ID: $publicId',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } on BackendUnavailableException catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          icon: const Icon(
            Icons.cloud_off_outlined,
            size: 40,
            color: Color(0xFFE5484D),
          ),
          title: const Text('Not sent'),
          content: Text(
            '$error no rescue team has been notified. Save it as a local draft before closing.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not submit the emergency report: '
            '${backendErrorMessage(error)}',
          ),
        ),
      );
    }
  }
}
