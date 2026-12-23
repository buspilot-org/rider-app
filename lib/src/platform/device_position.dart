import 'dart:async' show TimeoutException;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:geolocator/geolocator.dart';

import '../area/area_nearby.dart';
import '../data/ewkb.dart' show LngLat;

/// The phone's position, while the app is open, for "stops near you" and
/// to find the prefecture whose timetables to get. The system asks the rider
/// the first time [current] runs: when they first look for a bus, or tap
/// "use my position"; once allowed, "Stops near you" reads it when it opens. The position is used on the phone and never
/// sent; nothing runs in the background.
class DevicePositionSource implements PositionSource {
  DevicePositionSource();

  @override
  double? lastAccuracy;

  @override
  bool get available => true;

  static LocationSettings _settings(LocationAccuracy accuracy, Duration limit) => Platform.isAndroid
      ? AndroidSettings(accuracy: accuracy, timeLimit: limit)
      : LocationSettings(accuracy: accuracy, timeLimit: limit);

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
  Future<bool> allowed() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      final permission = await Geolocator.checkPermission();
      return permission == LocationPermission.whileInUse || permission == LocationPermission.always;
    } catch (e) {
      debugPrint('Location permission not known ($e)');
      return false;
    }
  }

  @override
  Future<LngLat?> current() async {
    lastAccuracy = null;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) return null;
      // The last known position, if it is recent and close enough: no
      // radio at all (rider-app#146). Not known: a fresh fix.
      Position? known;
      try {
        known = await Geolocator.getLastKnownPosition();
      } catch (e) {
        debugPrint('Last position not known ($e)');
      }
      if (known != null && usable(known.timestamp, known.accuracy, DateTime.now())) {
        lastAccuracy = known.accuracy;
        return LngLat(known.longitude, known.latitude);
      }
      // Else one fix of medium accuracy (about 100 m, which is enough to
      // sort stops), mostly from Wi-Fi and cell instead of GPS: Android's
      // fused provider where Google Play services are there (the geolocator
      // plugin falls back to the platform's location manager by itself
      // where they are not). No such fix in time (network location off,
      // indoors): one with high accuracy, as before.
      Position p;
      try {
        p = await Geolocator.getCurrentPosition(locationSettings: _settings(LocationAccuracy.medium, const Duration(seconds: 10)));
      } on TimeoutException {
        p = await Geolocator.getCurrentPosition(locationSettings: _settings(LocationAccuracy.high, const Duration(seconds: 20)));
      }
      lastAccuracy = p.accuracy > 0 ? p.accuracy : null;
      return LngLat(p.longitude, p.latitude);
    } catch (e) {
      // Not logged with the position: there is none.
      debugPrint('Position not known ($e)');
      return null;
    }
  }
}
