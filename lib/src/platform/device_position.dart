import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:geolocator/geolocator.dart';

import '../area/area_nearby.dart';
import '../data/ewkb.dart' show LngLat;

/// The phone's position, while the app is open, for "stops near you".
/// The system asks the rider the first time [current] runs, which happens
/// only after they tapped "use my position" and read why. The position
/// is used on the phone and never sent; nothing runs in the background.
class DevicePositionSource implements PositionSource {
  const DevicePositionSource();

  @override
  bool get available => true;

  /// A last known position at most this old is used as it is.
  static const maxAge = Duration(minutes: 2);

  /// A last known position at most this far off (metres) is used.
  static const maxError = 200.0;

  /// Whether a last known position from [at] with [accuracy] (metres) is
  /// good enough to sort nearby stops [now].
  static bool usable(DateTime at, double accuracy, DateTime now) {
    final age = now.difference(at);
    return !age.isNegative && age <= maxAge && accuracy > 0 && accuracy <= maxError;
  }

  @override
  Future<LngLat?> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) return null;
      // The last known position, if it is recent and close enough: no
      // radio at all (rider-app#146).
      final known = await Geolocator.getLastKnownPosition();
      if (known != null && usable(known.timestamp, known.accuracy, DateTime.now())) return LngLat(known.longitude, known.latitude);
      // Else one fix of medium accuracy (Wi-Fi and cell, about 100 m, which
      // is enough to sort stops), not GPS. Android's fused provider where
      // Google Play services are there; the geolocator plugin falls back to
      // the platform's location manager by itself where they are not.
      final p = await Geolocator.getCurrentPosition(
        locationSettings: Platform.isAndroid
            ? AndroidSettings(accuracy: LocationAccuracy.medium, timeLimit: const Duration(seconds: 15))
            : const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 15)),
      );
      return LngLat(p.longitude, p.latitude);
    } catch (e) {
      // Not logged with the position: there is none.
      debugPrint('Position not known ($e)');
      return null;
    }
  }
}
