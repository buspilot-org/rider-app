// Stops near a point, on the phone (rider-app#68). The point is the rider's
// position only when they chose to use it; it never leaves the phone.

import 'dart:math' as math;

import '../data/ewkb.dart' show LngLat;
import 'area_data.dart';
import 'area_places.dart';
import 'area_search.dart';

/// Where the phone is, asked only when the rider taps "use my position"
/// (foreground, while the app is open). The position is used on the phone
/// to sort stops and is never sent anywhere.
abstract class PositionSource {
  /// Whether this build can ask for the position at all.
  bool get available;

  /// Asks the system (the first time it asks the rider) and returns the
  /// position, or null when the rider said no or it is not known.
  Future<LngLat?> current();
}

/// A build without location: the nearby map works by picking a stop.
class NoPositionSource implements PositionSource {
  const NoPositionSource();

  @override
  bool get available => false;

  @override
  Future<LngLat?> current() async => null;
}

/// Straight-line distance in metres (haversine).
double distanceMetres(LngLat a, LngLat b) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLng = rad(b.lng - a.lng);
  final h =
      math.pow(math.sin(dLat / 2), 2) + math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(h)));
}

/// Minutes on foot for a straight line of [metres]: streets are about 1.3
/// times longer, at 75 m a minute (concept: find-my-bus.md, "Walking time").
int walkMinutes(double metres) => math.max(1, (metres * 1.3 / 75).ceil());

/// A stop near the point, with the distance to its nearest pole.
typedef NearbyStop = ({StopGroup stop, double metres});

/// The stops of [areas] nearest to [at], within [maxMetres], nearest first:
/// one entry per stop as search shows them (same name, close together).
List<NearbyStop> nearestStops(
  List<AreaData> areas,
  LngLat at, {
  int limit = 10,
  double maxMetres = 2000,
}) {
  final best = <String, NearbyStop>{};
  for (final a in areas) {
    final places = placeIndex(a);
    for (final (i, s) in a.stops.indexed) {
      final m = distanceMetres(at, LngLat(s.lon, s.lat));
      if (m > maxMetres) continue;
      final place = places[i];
      final old = best[place.key];
      if (old == null || m < old.metres) best[place.key] = (stop: place, metres: m);
    }
  }
  return (best.values.toList()..sort((x, y) => x.metres.compareTo(y.metres))).take(limit).toList();
}

/// The middle of [stops] (indexes into [area].stops), for a map with no
/// position to start from.
LngLat centreOf(AreaData area, [Iterable<int>? stops]) {
  final list = stops?.toList() ?? [for (var i = 0; i < area.stops.length; i++) i];
  if (list.isEmpty) return const LngLat(139.76, 35.68);
  var lng = 0.0, lat = 0.0;
  for (final i in list) {
    lng += area.stops[i].lon;
    lat += area.stops[i].lat;
  }
  return LngLat(lng / list.length, lat / list.length);
}
