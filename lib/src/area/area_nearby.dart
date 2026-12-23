// Stops near a point, on the phone (rider-app#68). The point is the rider's
// position only when they chose to use it; it never leaves the phone. The
// nearby map then shows the area around it (rider-app#180), so the map's
// tile host sees which area is shown, as with any map.

import 'dart:math' as math;

import '../data/ewkb.dart' show LngLat;
import 'area_data.dart';
import 'area_places.dart';
import 'area_search.dart';

/// Where the phone is, while the app is open: read when the rider first
/// looks for a bus (rider-app#144), taps "use my position", or opens "Stops
/// near you" once they allowed location (rider-app#180). The position is used
/// on the phone to sort stops and to find the prefecture, and is never sent
/// to Buspilot.
abstract class PositionSource {
  /// Whether this build can ask for the position at all.
  bool get available;

  /// Whether location is already allowed, so [current] asks nothing.
  Future<bool> allowed();

  /// How far off (metres) the last position from [current] may be; null
  /// when not known.
  double? get lastAccuracy;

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
  Future<bool> allowed() async => false;

  @override
  double? get lastAccuracy => null;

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

/// What the nearby map shows once the rider chose to use their position
/// (rider-app#180): them and the nearest poles of up to [count] of [near]
/// within [maxMetres] (the nearest stop always), as the south-west and
/// north-east corners. At least [minMetres] across, so a stop next to the
/// rider does not zoom in to a single street; an approximate position
/// passes its error as [minMetres].
({LngLat sw, LngLat ne}) nearbyView(
  LngLat at,
  List<NearbyStop> near, {
  int count = 3,
  double maxMetres = 1000,
  double minMetres = 400,
}) {
  var west = at.lng, east = at.lng, south = at.lat, north = at.lat;
  for (final (i, n) in near.take(count).indexed) {
    if (i > 0 && n.metres > maxMetres) continue;
    final pole = n.stop.stopIndexes
        .map((i) => LngLat(n.stop.area.stops[i].lon, n.stop.area.stops[i].lat))
        .reduce((a, b) => distanceMetres(at, a) <= distanceMetres(at, b) ? a : b);
    west = math.min(west, pole.lng);
    east = math.max(east, pole.lng);
    south = math.min(south, pole.lat);
    north = math.max(north, pole.lat);
  }
  // Half the minimum span in degrees: 111 km per degree of latitude, less
  // per degree of longitude away from the equator.
  final halfLat = minMetres / 2 / 111320;
  final halfLng = halfLat / math.max(0.1, math.cos(at.lat * math.pi / 180));
  final midLat = (south + north) / 2, midLng = (west + east) / 2;
  south = math.min(south, midLat - halfLat);
  north = math.max(north, midLat + halfLat);
  west = math.min(west, midLng - halfLng);
  east = math.max(east, midLng + halfLng);
  return (sw: LngLat(west, south), ne: LngLat(east, north));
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
