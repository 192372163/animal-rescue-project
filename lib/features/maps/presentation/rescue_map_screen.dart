import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/link.dart';
import '../../../core/api/api_client.dart';
import '../../../core/location/current_location_service.dart';
import '../../../core/models/location_selection.dart';

class RescueMapScreen extends StatefulWidget {
  const RescueMapScreen({
    super.key,
    this.embedded = false,
    this.selectLocation = false,
    this.onLocationSelected,
    this.initialLocation,
    this.locationProvider,
  });

  final bool embedded;
  final bool selectLocation;
  final ValueChanged<LocationSelection>? onLocationSelected;
  final LocationSelection? initialLocation;
  final Future<LocationSelection> Function()? locationProvider;

  @override
  State<RescueMapScreen> createState() => _RescueMapScreenState();
}

class _RescueMapScreenState extends State<RescueMapScreen> {
  static const _initialCenter = LatLng(0, 0);
  static const _tileUrl = String.fromEnvironment(
    'PAWSOS_MAP_PROVIDER_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );

  final _mapController = MapController();
  final _searchController = TextEditingController();
  bool _mapView = true;
  bool _loading = false;
  String? _error;
  LocationProblem? _locationProblem;
  String? _searchedLabel;
  LatLng? _currentLocation;
  LatLng? _searchedLocation;
  LatLng? _routeDestination;
  List<LatLng> _routePoints = const [];
  List<Map<String, dynamic>> _organizations = const [];

  @override
  void initState() {
    super.initState();
    final initialLocation = widget.initialLocation;
    _loading = true;
    if (initialLocation != null) {
      _currentLocation = LatLng(
        initialLocation.latitude,
        initialLocation.longitude,
      );
      if (widget.selectLocation) _searchedLocation = _currentLocation;
      _searchedLabel = initialLocation.label;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (initialLocation != null) {
        _mapController.move(_currentLocation!, 14);
        if (widget.selectLocation) {
          setState(() => _loading = false);
        } else {
          _loadNearby(_currentLocation!);
        }
      } else {
        _locateCurrentLocation(loadNearby: !widget.selectLocation);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _findNearby() =>
      _locateCurrentLocation(loadNearby: !widget.selectLocation);

  Future<void> _locateCurrentLocation({required bool loadNearby}) async {
    setState(() {
      _loading = true;
      _error = null;
      _locationProblem = null;
      _routePoints = const [];
      _routeDestination = null;
      _currentLocation = null;
      _searchedLocation = null;
      _searchedLabel = null;
      _organizations = const [];
    });
    try {
      final location = await _getCurrentLocation();
      if (!mounted) return;
      _mapController.move(location, 14);
      setState(() {
        _currentLocation = location;
        if (widget.selectLocation) _searchedLocation = location;
        _searchedLabel = 'Current location';
        _loading = loadNearby;
        _locationProblem = null;
      });
      if (loadNearby) await _loadNearby(location);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorMessage(error);
        _locationProblem = error is CurrentLocationException
            ? error.problem
            : null;
        _loading = false;
      });
    }
  }

  Future<LatLng> _getCurrentLocation() async {
    final location =
        await (widget.locationProvider ??
            CurrentLocationService.getCurrentLocation)();
    return LatLng(location.latitude, location.longitude);
  }

  Future<void> _searchAddress(String query) async {
    final trimmedQuery = query.trim();
    if (trimmedQuery.length < 3) {
      setState(() {
        _error = 'Enter at least 3 characters to search for a place.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _locationProblem = null;
      _routePoints = const [];
      _routeDestination = null;
      _currentLocation = null;
      _searchedLocation = null;
      _searchedLabel = null;
    });
    try {
      final api = ApiClient.fromEnvironment();
      final places = await api.searchLocations(trimmedQuery);
      if (places.isEmpty) {
        throw StateError('No matching places were found.');
      }
      final place = places.first;
      final location = LatLng(
        (place['latitude'] as num).toDouble(),
        (place['longitude'] as num).toDouble(),
      );
      if (!mounted) return;
      _mapController.move(location, 14);
      setState(() {
        _searchedLocation = location;
        _searchedLabel = place['display_name']?.toString() ?? trimmedQuery;
      });
      await _loadNearby(location);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorMessage(error);
        _loading = false;
      });
    }
  }

  Future<void> _showRoute(Map<String, dynamic> organization) async {
    final latitude = organization['latitude'];
    final longitude = organization['longitude'];
    if (latitude is! num || longitude is! num) {
      setState(() {
        _error = 'This organization does not have a valid map location.';
      });
      return;
    }
    final destination = LatLng(latitude.toDouble(), longitude.toDouble());
    setState(() {
      _loading = true;
      _error = null;
      _routePoints = const [];
      _routeDestination = null;
    });
    try {
      final origin =
          _currentLocation ?? _searchedLocation ?? await _getCurrentLocation();
      final route = await ApiClient.fromEnvironment().drivingRoute(
        originLatitude: origin.latitude,
        originLongitude: origin.longitude,
        destinationLatitude: destination.latitude,
        destinationLongitude: destination.longitude,
      );
      final rawPoints = route['coordinates'];
      if (rawPoints is! List) {
        throw StateError('The routing provider returned no route geometry.');
      }
      final points = [
        for (final point in rawPoints)
          if (point is Map &&
              point['latitude'] is num &&
              point['longitude'] is num)
            LatLng(
              (point['latitude'] as num).toDouble(),
              (point['longitude'] as num).toDouble(),
            ),
      ];
      if (points.length < 2) {
        throw StateError('The routing provider returned an incomplete route.');
      }
      if (!mounted) return;
      if (MediaQuery.sizeOf(context).width < 800 && !_mapView) {
        setState(() => _mapView = true);
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!mounted) return;
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.all(64),
        ),
      );
      setState(() {
        _currentLocation = origin;
        _routeDestination = destination;
        _routePoints = points;
        _loading = false;
      });
      final distance = route['distance_meters'];
      final duration = route['duration_seconds'];
      if (distance is num && duration is num) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Route: ${(distance / 1000).toStringAsFixed(1)} km • '
              '${(duration / 60).round()} min',
            ),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorMessage(error);
        _loading = false;
      });
    }
  }

  Future<void> _loadNearby(LatLng location) async {
    try {
      final organizations = await ApiClient.fromEnvironment()
          .nearbyOrganizations(
            latitude: location.latitude,
            longitude: location.longitude,
          );
      if (!mounted) return;
      setState(() {
        _organizations = organizations;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorMessage(error);
        _loading = false;
      });
    }
  }

  String _errorMessage(Object error) => error is CurrentLocationException
      ? error.message
      : error is StateError
      ? error.message.toString()
      : backendErrorMessage(error);

  Future<void> _openLocationSettings() async {
    final problem = _locationProblem;
    if (problem == null) return;
    final opened = await CurrentLocationService.openSettings(problem);
    if (!mounted || opened) return;
    setState(() {
      _error =
          'Could not open location settings. Open your device settings '
          'and allow PawSOS to use precise location.';
    });
  }

  void _selectCurrentLocation() {
    final location = _searchedLocation ?? _currentLocation;
    final label = _searchedLabel;
    if (location == null || label == null) return;
    widget.onLocationSelected?.call(
      LocationSelection(
        label: label,
        latitude: location.latitude,
        longitude: location.longitude,
        updatedAt: DateTime.now(),
      ),
    );
  }

  Widget _openStreetMapCredit() => Link(
    uri: Uri.parse('https://www.openstreetmap.org/copyright'),
    target: LinkTarget.blank,
    builder: (context, followLink) => TextButton(
      onPressed: followLink,
      style: TextButton.styleFrom(
        minimumSize: Size.zero,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      child: const Text('© OpenStreetMap contributors'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 800;
    final map = Container(
      decoration: BoxDecoration(
        color: const Color(0xFFE8EFE8),
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: widget.initialLocation == null
                    ? _initialCenter
                    : LatLng(
                        widget.initialLocation!.latitude,
                        widget.initialLocation!.longitude,
                      ),
                initialZoom: widget.initialLocation == null ? 2 : 14,
                minZoom: 3,
                maxZoom: 18,
                onTap: (_, point) {
                  if (!widget.selectLocation) return;
                  setState(() {
                    _searchedLocation = point;
                    _searchedLabel =
                        'Map location (${point.latitude.toStringAsFixed(4)}, '
                        '${point.longitude.toStringAsFixed(4)})';
                  });
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: _tileUrl,
                  userAgentPackageName: 'com.pawsos.pawsos',
                ),
                if (_routePoints.length > 1)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _routePoints,
                        strokeWidth: 5,
                        color: const Color(0xFF176B57),
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    for (final organization in _organizations)
                      if (organization['latitude'] is num &&
                          organization['longitude'] is num)
                        Marker(
                          point: LatLng(
                            (organization['latitude'] as num).toDouble(),
                            (organization['longitude'] as num).toDouble(),
                          ),
                          width: 44,
                          height: 48,
                          child: Tooltip(
                            message:
                                organization['name']?.toString() ??
                                'Rescue organization',
                            child: const Icon(
                              Icons.location_on,
                              color: Color(0xFFB42318),
                              size: 42,
                            ),
                          ),
                        ),
                    if (_currentLocation case final location?)
                      Marker(
                        point: location,
                        width: 42,
                        height: 42,
                        child: const Icon(
                          Icons.my_location,
                          color: Color(0xFF176B57),
                          size: 30,
                        ),
                      ),
                    if (_searchedLocation case final location?)
                      Marker(
                        point: location,
                        width: 44,
                        height: 48,
                        child: const Icon(
                          Icons.place,
                          color: Color(0xFF155EEF),
                          size: 42,
                        ),
                      ),
                    if (_routeDestination case final location?)
                      Marker(
                        point: location,
                        width: 44,
                        height: 48,
                        child: const Icon(
                          Icons.flag,
                          color: Color(0xFF176B57),
                          size: 38,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Positioned(
            left: 8,
            bottom: 8,
            child: Material(
              elevation: 2,
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              child: _openStreetMapCredit(),
            ),
          ),
          Positioned(
            left: 16,
            top: 16,
            right: 16,
            child: Row(
              children: [
                Expanded(
                  child: Material(
                    elevation: 3,
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    child: TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _searchAddress,
                      decoration: InputDecoration(
                        hintText: 'Search address or place',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: IconButton(
                          tooltip: 'Search',
                          onPressed: _loading
                              ? null
                              : () => _searchAddress(_searchController.text),
                          icon: const Icon(Icons.arrow_forward),
                        ),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  elevation: 3,
                  color: Colors.white,
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: 'Use my location',
                    onPressed: _loading ? null : _findNearby,
                    icon: const Icon(Icons.my_location),
                  ),
                ),
              ],
            ),
          ),
          if (_loading)
            const Positioned(
              top: 76,
              right: 16,
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
            ),
          if (_error != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Material(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                      if (_locationProblem != null) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: _loading ? null : _findNearby,
                              child: const Text('Retry GPS'),
                            ),
                            if (!kIsWeb)
                              TextButton(
                                onPressed: _openLocationSettings,
                                child: const Text('Open settings'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          if (widget.selectLocation && _searchedLabel != null && !_loading)
            Positioned(
              right: 16,
              bottom: 56,
              child: FilledButton.icon(
                onPressed: _selectCurrentLocation,
                icon: const Icon(Icons.check),
                label: const Text('Use this location'),
              ),
            ),
        ],
      ),
    );

    final list = _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_error!, textAlign: TextAlign.center),
            ),
          )
        : _organizations.isEmpty
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No verified organizations found nearby. Search a place or use your location.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        : ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: _organizations.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final organization = _organizations[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.local_hospital_outlined),
                  title: Text(
                    organization['name']?.toString() ?? 'Organization',
                  ),
                  subtitle: Text(
                    '${organization['organization_type']} • ${organization['distance_km']} km',
                  ),
                  trailing: const Icon(Icons.directions_outlined),
                  onTap: () => _showRoute(organization),
                ),
              );
            },
          );

    final content = Padding(
      padding: EdgeInsets.all(compact ? 12 : 24),
      child: Column(
        children: [
          Row(
            children: [
              if (widget.embedded || widget.selectLocation)
                Expanded(
                  child: Text(
                    widget.selectLocation ? 'Choose a location' : 'Rescue map',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              if (compact)
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: true,
                      label: Text('Map'),
                      icon: Icon(Icons.map_outlined),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('List'),
                      icon: Icon(Icons.list),
                    ),
                  ],
                  selected: {_mapView},
                  onSelectionChanged: (value) =>
                      setState(() => _mapView = value.first),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (widget.selectLocation)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Search, use GPS, or tap the map to choose.'),
              ),
            ),
          Expanded(
            child: compact
                ? (_mapView ? map : list)
                : Row(
                    children: [
                      Expanded(flex: 7, child: map),
                      const SizedBox(width: 16),
                      Expanded(flex: 4, child: list),
                    ],
                  ),
          ),
        ],
      ),
    );
    if (widget.embedded) return content;
    return Scaffold(
      appBar: AppBar(title: const Text('Rescue map')),
      body: content,
    );
  }
}
