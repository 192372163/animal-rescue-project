import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import '../models/location_selection.dart';

enum LocationProblem {
  servicesDisabled,
  permissionDenied,
  permissionBlocked,
  preciseLocationDisabled,
  timedOut,
}

class CurrentLocationException implements Exception {
  const CurrentLocationException(this.problem, this.message);

  final LocationProblem problem;
  final String message;

  @override
  String toString() => message;
}

class CurrentLocationService {
  const CurrentLocationService._();

  static Future<LocationSelection> getCurrentLocation() async {
    try {
      return await _readCurrentLocation().timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const CurrentLocationException(
        LocationProblem.timedOut,
        'Could not determine your current location within 20 seconds. Check '
        'Location Services and retry; the fallback map is not your current '
        'location.',
      );
    }
  }

  static Future<LocationSelection> _readCurrentLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const CurrentLocationException(
        LocationProblem.servicesDisabled,
        'Turn on Location Services, then retry. The fallback map is not your '
        'current location.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw CurrentLocationException(
        LocationProblem.permissionBlocked,
        kIsWeb
            ? 'This browser has blocked location for PawSOS. Allow location '
                  'for this exact site address in browser settings, then reload.'
            : 'Location permission is blocked. Allow PawSOS to use location '
                  'in Settings, then retry. The fallback map is not your '
                  'current location.',
      );
    }
    if (permission == LocationPermission.denied) {
      throw const CurrentLocationException(
        LocationProblem.permissionDenied,
        'Location permission was not granted. Allow location while using '
        'PawSOS, then retry. The fallback map is not your current location.',
      );
    }

    if (!kIsWeb &&
        await Geolocator.getLocationAccuracy() ==
            LocationAccuracyStatus.reduced) {
      throw const CurrentLocationException(
        LocationProblem.preciseLocationDisabled,
        'Precise Location is off. Enable it for PawSOS in Settings before '
        'using a rescue location. The fallback map is not your current '
        'location.',
      );
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
      ),
    );

    return LocationSelection(
      label: 'Current location',
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      updatedAt: position.timestamp,
    );
  }

  static Future<bool> openSettings(LocationProblem problem) {
    if (problem == LocationProblem.servicesDisabled) {
      return Geolocator.openLocationSettings();
    }
    return Geolocator.openAppSettings();
  }
}
