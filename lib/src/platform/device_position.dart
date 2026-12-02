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

  @override
  Future<LngLat?> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) return null;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: Platform.isAndroid
            // The platform's own location manager, not Google's fused
            // provider: one fix, nothing more.
            ? AndroidSettings(forceLocationManager: true, timeLimit: const Duration(seconds: 20))
            : const LocationSettings(timeLimit: Duration(seconds: 20)),
      );
      return LngLat(p.longitude, p.latitude);
    } catch (e) {
      // Not logged with the position: there is none.
      debugPrint('Position not known ($e)');
      return null;
    }
  }
}
