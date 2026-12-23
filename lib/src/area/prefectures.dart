// Which prefectures are at or near a point, on the phone (rider-app#144):
// the app picks the area files to download by it. The point is the rider's
// position; it never leaves the phone. The server sees only which files
// are downloaded.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../data/ewkb.dart' show LngLat;

/// Simplified outlines of the 47 prefectures (Natural Earth, public domain;
/// built by `tool/prefecture_outlines.py`), good to about 2 km.
class Prefectures {
  Prefectures(this._rings);

  /// [json]: area id → rings, each `[lon, lat, lon, lat, …]` in hundredths
  /// of a degree.
  factory Prefectures.fromJson(Map<String, dynamic> json) => Prefectures({
    for (final e in json.entries) e.key: [for (final r in e.value as List) (r as List).cast<int>()],
  });

  static Future<Prefectures> load([AssetBundle? bundle]) async => Prefectures.fromJson(
    (jsonDecode(await (bundle ?? rootBundle).loadString('assets/geo/prefectures.json')) as Map).cast(),
  );

  final Map<String, List<List<int>>> _rings;

  /// How far around the rider a prefecture still counts: buses cross the
  /// border, and the outlines are rough.
  static const reach = 10000.0;

  /// The area ids (`jp-28`) of the prefectures within [metres] of [at],
  /// nearest first; the one [at] is in comes first.
  List<String> near(LngLat at, {double metres = reach}) {
    final found = <(String, double)>[
      for (final e in _rings.entries)
        if (_distance(e.value, at) case final d when d <= metres) (e.key, d),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final f in found) f.$1];
  }

  /// Metres from [at] to the outline; 0 inside it.
  static double _distance(List<List<int>> rings, LngLat at) {
    // Flat around the point: exact enough for a few kilometres.
    const perDegree = 111320.0;
    final perLng = perDegree * math.cos(at.lat * math.pi / 180);
    var best = double.infinity;
    for (final r in rings) {
      var inside = false;
      final n = r.length ~/ 2;
      for (var i = 0, j = n - 1; i < n; j = i++) {
        final ax = (r[2 * j] / 100 - at.lng) * perLng, ay = (r[2 * j + 1] / 100 - at.lat) * perDegree;
        final bx = (r[2 * i] / 100 - at.lng) * perLng, by = (r[2 * i + 1] / 100 - at.lat) * perDegree;
        if ((ay > 0) != (by > 0) && ax + (bx - ax) * (-ay) / (by - ay) > 0) inside = !inside;
        final dx = bx - ax, dy = by - ay;
        final len = dx * dx + dy * dy;
        final t = len == 0 ? 0.0 : (-(ax * dx + ay * dy) / len).clamp(0.0, 1.0);
        final x = ax + t * dx, y = ay + t * dy;
        best = math.min(best, x * x + y * y);
      }
      if (inside) return 0;
    }
    return math.sqrt(best);
  }
}
