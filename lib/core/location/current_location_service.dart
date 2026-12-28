import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import '../models/location_selection.dart';

class CurrentLocationService {
  const CurrentLocationService._();

  static Future<LocationSelection> getCurrentLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('Turn on location services and try again.');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw StateError(
        kIsWeb
            ? 'This browser has blocked location for PawSOS. Allow location for this exact site address in the browser, then reload. If you are using the VS Code embedded browser, open PawSOS in Chrome or Edge.'
            : 'Location permission is blocked. Allow it in your device settings.',
      );
    }
    if (permission == LocationPermission.denied) {
      throw StateError('Location permission was not granted.');
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    ).timeout(const Duration(seconds: 20));
    return LocationSelection(
      label: 'Current location',
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      updatedAt: position.timestamp,
    );
  }
}
