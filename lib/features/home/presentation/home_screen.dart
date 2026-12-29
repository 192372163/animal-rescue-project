import 'package:flutter/material.dart';
import '../../../core/api/api_client.dart';
import '../../../core/location/current_location_service.dart';
import '../../../core/models/location_selection.dart';
import '../../sos/presentation/sos_screen.dart';
import '../../rescues/presentation/my_rescues_screen.dart';
import '../../maps/presentation/rescue_map_screen.dart';
import '../../services/presentation/feature_screens.dart';

class CitizenHome extends StatefulWidget {
  const CitizenHome({
    super.key,
    this.selectedLocation,
    this.onLocationSelected,
    this.locationProvider,
  });

  final LocationSelection? selectedLocation;
  final ValueChanged<LocationSelection>? onLocationSelected;
  final Future<LocationSelection> Function()? locationProvider;

  @override
  State<CitizenHome> createState() => _CitizenHomeState();
}

class _CitizenHomeState extends State<CitizenHome> {
  LocationSelection? _localLocation;
  bool _choosingLocation = false;

  LocationSelection? get _location => widget.selectedLocation ?? _localLocation;

  Future<void> _chooseLocation() async {
    if (_choosingLocation) return;
    setState(() => _choosingLocation = true);
    try {
      final location =
          await (widget.locationProvider ??
              CurrentLocationService.getCurrentLocation)();
      if (!mounted) return;
      var selectedLocation = location;
      final api = ApiClient.fromEnvironment();
      if (api.isConfigured) {
        try {
          final address = await api.reverseGeocode(
            latitude: location.latitude,
            longitude: location.longitude,
          );
          selectedLocation = location.copyWith(label: address);
        } catch (error) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'GPS is available, but address lookup failed. Coordinates are kept: $error',
              ),
            ),
          );
        }
      }
      if (mounted) _setLocation(selectedLocation);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not get your current location: $error. Select a point on the map instead.',
          ),
        ),
      );
      final location = await Navigator.of(context).push<LocationSelection>(
        MaterialPageRoute(
          builder: (_) => RescueMapScreen(
            selectLocation: true,
            locationProvider: widget.locationProvider,
            onLocationSelected: (selection) =>
                Navigator.of(context).pop(selection),
          ),
        ),
      );
      if (!mounted || location == null) return;
      _setLocation(location);
    } finally {
      if (mounted) setState(() => _choosingLocation = false);
    }
  }

  void _setLocation(LocationSelection location) {
    if (widget.onLocationSelected != null) {
      widget.onLocationSelected!(location);
    } else {
      setState(() => _localLocation = location);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 700;
    final location = _location;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        compact ? 16 : 28,
        18,
        compact ? 16 : 28,
        32,
      ),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Icon(
              Icons.location_on_outlined,
              size: 19,
              color: Color(0xFF64748B),
            ),
            Text(
              location == null ? 'Location not shared' : location.displayLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            TextButton(
              onPressed: _choosingLocation ? null : _chooseLocation,
              child: _choosingLocation
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      location == null ? 'Choose location' : 'Update location',
                    ),
            ),
          ],
        ),
        if (location != null) ...[
          const SizedBox(height: 4),
          Text(
            '${location.accuracyLabel} • ${location.updatedLabel}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth = compact
                ? constraints.maxWidth
                : (constraints.maxWidth - 18) / 2;
            return Wrap(
              spacing: 18,
              runSpacing: 18,
              children: [
                SizedBox(
                  width: cardWidth,
                  child: _EmergencyCard(
                    initialLocation: location,
                    locationProvider: widget.locationProvider,
                    onLocationSelected: _setLocation,
                  ),
                ),
                SizedBox(width: cardWidth, child: const _ActiveRescueCard()),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        const Text(
          'Quick actions',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final crossCount = compact ? 2 : 4;
            return GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: crossCount,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: compact ? 1.08 : 1.55,
              children: [
                _QuickAction(
                  Icons.pets_rounded,
                  'Injured animal',
                  const Color(0xFFE5484D),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SOSScreen(
                        initialEmergency: 'Visible injury',
                        initialLocation: location,
                        locationProvider: widget.locationProvider,
                        onLocationSelected: _setLocation,
                      ),
                    ),
                  ),
                ),
                _QuickAction(
                  Icons.home_outlined,
                  'Abandoned animal',
                  const Color(0xFFF59E0B),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SOSScreen(
                        initialEmergency: 'Abandoned',
                        initialLocation: location,
                        locationProvider: widget.locationProvider,
                        onLocationSelected: _setLocation,
                      ),
                    ),
                  ),
                ),
                _QuickAction(
                  Icons.apartment_rounded,
                  'Find nearby NGO',
                  const Color(0xFF168C80),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RescueMapScreen(
                        initialLocation: location,
                        locationProvider: widget.locationProvider,
                      ),
                    ),
                  ),
                ),
                _QuickAction(
                  Icons.local_hospital_outlined,
                  'Find veterinary care',
                  const Color(0xFF3B82F6),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          RescueMapScreen(initialLocation: location),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        const Text(
          'Adoption',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.favorite_border)),
            title: const Text(
              'Find an animal to adopt',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: const Text('Listings from verified organizations'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const AdoptionScreen())),
          ),
        ),
      ],
    );
  }
}

class _EmergencyCard extends StatelessWidget {
  const _EmergencyCard({
    required this.initialLocation,
    required this.locationProvider,
    required this.onLocationSelected,
  });

  final LocationSelection? initialLocation;
  final Future<LocationSelection> Function()? locationProvider;
  final ValueChanged<LocationSelection> onLocationSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 190),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFE5484D), Color(0xFFC9373F)],
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.emergency_rounded, color: Colors.white),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Animal emergency?',
                  maxLines: 2,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Report an injured or\ntrapped animal',
            style: TextStyle(
              color: Colors.white,
              fontSize: 23,
              height: 1.15,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFFE5484D),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SOSScreen(
                  initialLocation: initialLocation,
                  locationProvider: locationProvider,
                  onLocationSelected: onLocationSelected,
                ),
              ),
            ),
            icon: const Icon(Icons.add_alert_rounded),
            label: const Text('Report SOS'),
          ),
        ],
      ),
    );
  }
}

class _ActiveRescueCard extends StatefulWidget {
  const _ActiveRescueCard();

  @override
  State<_ActiveRescueCard> createState() => _ActiveRescueCardState();
}

class _ActiveRescueCardState extends State<_ActiveRescueCard> {
  late Future<List<Map<String, dynamic>>> _rescues;

  @override
  void initState() {
    super.initState();
    _rescues = ApiClient.fromEnvironment().listRescues();
  }

  void _refresh() {
    setState(() => _rescues = ApiClient.fromEnvironment().listRescues());
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Rescue updates',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh rescue updates',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _rescues,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: LinearProgressIndicator(),
                  );
                }
                if (snapshot.hasError) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Could not load rescue updates: ${snapshot.error}',
                      style: const TextStyle(color: Color(0xFF64748B)),
                    ),
                  );
                }
                final rescues = snapshot.data ?? const [];
                if (rescues.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'No rescue reports have been submitted yet.',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final rescue in rescues.take(2))
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '${rescue['public_id'] ?? 'Rescue'} • '
                          '${rescue['animal'] ?? 'Animal'} • '
                          '${rescue['status'] ?? 'Status unavailable'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFF64748B)),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MyRescuesScreen()),
              ),
              child: const Text('Open Rescue Journey'),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction(this.icon, this.label, this.color, {required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
