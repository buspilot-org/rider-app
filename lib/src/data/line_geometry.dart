import 'dart:math' as math;

import 'ewkb.dart';

/// A route shape with distances along it, to place stops and the bus on it
/// and split it into the travelled and the remaining part. Distances are in
/// metres on a local flat projection (fine for a city bus route).
class MeasuredLine {
  MeasuredLine(this.points) : _cum = _cumulative(points);

  final List<LngLat> points;
  final List<double> _cum;

  double get length => _cum.isEmpty ? 0 : _cum.last;

  static const _mPerDegLat = 110540.0;

  static double _mPerDegLng(double lat) => 111320.0 * math.cos(lat * math.pi / 180);

  static List<double> _cumulative(List<LngLat> pts) {
    final out = <double>[];
    var total = 0.0;
    for (var i = 0; i < pts.length; i++) {
      if (i > 0) total += _dist(pts[i - 1], pts[i]);
      out.add(total);
    }
    return out;
  }

  static double _dist(LngLat a, LngLat b) {
    final kx = _mPerDegLng((a.lat + b.lat) / 2);
    final dx = (b.lng - a.lng) * kx;
    final dy = (b.lat - a.lat) * _mPerDegLat;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// The distance along the line of the point nearest to [p], looking only
  /// at the part between [from] and [to] (so a loop that passes the same
  /// place twice finds the right pass).
  double project(LngLat p, {double from = 0, double to = double.infinity}) {
    if (points.length < 2) return 0;
    var best = from.clamp(0.0, length);
    var bestD = double.infinity;
    for (var i = 0; i < points.length - 1; i++) {
      final s0 = _cum[i], s1 = _cum[i + 1];
      if (s1 < from || s0 > to) continue;
      final a = points[i], b = points[i + 1];
      final kx = _mPerDegLng(p.lat);
      final ax = (a.lng - p.lng) * kx, ay = (a.lat - p.lat) * _mPerDegLat;
      final bx = (b.lng - p.lng) * kx, by = (b.lat - p.lat) * _mPerDegLat;
      final dx = bx - ax, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      var t = len2 == 0 ? 0.0 : (-(ax * dx + ay * dy) / len2).clamp(0.0, 1.0);
      // Stay inside the window.
      final seg = s1 - s0;
      if (seg > 0) {
        t = t.clamp(((from - s0) / seg).clamp(0.0, 1.0), ((to - s0) / seg).clamp(0.0, 1.0));
      }
      final x = ax + dx * t, y = ay + dy * t;
      final d = x * x + y * y;
      if (d < bestD) {
        bestD = d;
        best = s0 + seg * t;
      }
    }
    return best;
  }

  /// The point at [distance] along the line.
  LngLat pointAt(double distance) {
    if (points.isEmpty) return const LngLat(0, 0);
    if (distance <= 0) return points.first;
    for (var i = 0; i < points.length - 1; i++) {
      if (_cum[i + 1] >= distance) {
        final seg = _cum[i + 1] - _cum[i];
        final t = seg == 0 ? 0.0 : (distance - _cum[i]) / seg;
        final a = points[i], b = points[i + 1];
        return LngLat(a.lng + (b.lng - a.lng) * t, a.lat + (b.lat - a.lat) * t);
      }
    }
    return points.last;
  }

  /// The line up to [distance] (travelled) and from there (remaining).
  ({List<LngLat> done, List<LngLat> rest}) splitAt(double distance) {
    if (points.length < 2 || distance <= 0) return (done: const [], rest: points);
    if (distance >= length) return (done: points, rest: const []);
    final at = pointAt(distance);
    final done = <LngLat>[];
    final rest = <LngLat>[];
    for (var i = 0; i < points.length; i++) {
      if (_cum[i] < distance) {
        done.add(points[i]);
      } else {
        rest.add(points[i]);
      }
    }
    return (done: [...done, at], rest: [at, ...rest]);
  }

  /// Distances of [stops] (in route order, null where unknown) along the
  /// line, each found after the one before.
  List<double?> measureStops(List<LngLat?> stops) {
    final out = <double?>[];
    var from = 0.0;
    for (final s in stops) {
      if (s == null) {
        out.add(null);
        continue;
      }
      // The first pass near the stop, not the nearest one: on a street
      // the bus runs out and back, the stop may be a few metres closer to
      // the return leg.
      final m = _firstNear(s, from) ?? project(s, from: from);
      out.add(m);
      from = m;
    }
    return out;
  }

  /// Within this distance a stop counts as on the line.
  static const _nearStopM = 30.0;

  /// The distance of the first segment after [from] that passes within
  /// [_nearStopM] of [p], at its nearest point; null when none does.
  double? _firstNear(LngLat p, double from) {
    for (var i = 0; i < points.length - 1; i++) {
      if (_cum[i + 1] < from) continue;
      final m = project(p, from: math.max(from, _cum[i]), to: _cum[i + 1]);
      if (_dist(pointAt(m), p) <= _nearStopM) return m;
    }
    return null;
  }

  /// How far the bus has come: at its [vehicle] position (searched between
  /// the stops around [travelled]) when known, else by [travelled] (stop
  /// units, see BusProgress) between the measured [stopMeasures].
  double travelledDistance({
    required double travelled,
    required List<double?> stopMeasures,
    LngLat? vehicle,
  }) {
    if (travelled < 0 && vehicle == null) return 0;
    // On the way to the first stop (from the depot): nothing travelled yet.
    if (travelled < 0) return 0;
    if (travelled >= stopMeasures.length) return length;
    final i = travelled.floor().clamp(0, stopMeasures.isEmpty ? 0 : stopMeasures.length - 1);
    final from = stopMeasures.isEmpty ? null : stopMeasures[i];
    final to = i + 1 < stopMeasures.length ? stopMeasures[i + 1] : length;
    if (vehicle != null) return project(vehicle, from: from ?? 0, to: to ?? length);
    if (from == null) return 0;
    return from + ((to ?? from) - from) * (travelled - i).clamp(0.0, 1.0);
  }
}

/// Where a timetable-only bus should be on the map (rider-app#80), from
/// [travelled] (stop units, see BusProgress) between [stops] (in route
/// order, null where unknown): along [line] where it has a shape and both
/// stops are placed on it ([stopMeasures]), else on a straight line between
/// the two stops. Null when the stop it comes from has no known place.
LngLat? estimatedPosition({
  required double travelled,
  required List<LngLat?> stops,
  MeasuredLine? line,
  List<double?> stopMeasures = const [],
}) {
  // Before the start, or past the last stop (the trip is over): no bus.
  if (travelled < 0 || travelled > stops.length - 1) return null;
  final i = travelled.floor().clamp(0, stops.length - 1);
  final share = (travelled - i).clamp(0.0, 1.0);
  final a = stops[i];
  if (a == null) return null;
  final b = i + 1 < stops.length ? stops[i + 1] : null;
  if (share == 0 || b == null) return a;
  if (line != null && line.points.length >= 2 && i + 1 < stopMeasures.length) {
    final from = stopMeasures[i], to = stopMeasures[i + 1];
    if (from != null && to != null && to > from) return line.pointAt(from + (to - from) * share);
  }
  return LngLat(a.lng + (b.lng - a.lng) * share, a.lat + (b.lat - a.lat) * share);
}
