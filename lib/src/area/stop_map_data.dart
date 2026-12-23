// What the stop map shows (rider-app#74): one point for each stop as riders
// know it (a place), the poles for close up, and where the map opens.

import 'dart:math' as math;

import '../data/ewkb.dart' show LngLat;
import 'area_data.dart';
import 'area_nearby.dart' show distanceMetres;
import 'area_search.dart';

/// Where the map looks: its middle and the zoom.
typedef MapView = ({LngLat centre, double zoom});

/// The map's points as GeoJSON, and which stop each feature id is.
class StopMapData {
  StopMapData._(this.places, this.poles, this._stops);

  /// The stops of [areas], named in [lang].
  factory StopMapData(List<AreaData> areas, String lang) {
    final places = <Map<String, dynamic>>[], poles = <Map<String, dynamic>>[];
    final stops = <String, StopGroup>{};
    for (final a in areas) {
      for (final g in stopPlaces(a)) {
        final id = '${a.id}:${g.stopIndexes.first}';
        stops['place:$id'] = g;
        final name = g.name.resolve(lang);
        places.add(_point('place:$id', placePoint(g), {'name': name, 'poles': g.poles, 'stop': g.key}));
        for (final i in g.stopIndexes) {
          final s = a.stops[i];
          stops['pole:${a.id}:$i'] = g;
          // Which pole, where the timetable says so.
          final label = [name, ?s.platform].join('\n');
          poles.add(_point('pole:${a.id}:$i', LngLat(s.lon, s.lat), {'name': label, 'stop': g.key}));
        }
      }
    }
    return StopMapData._(_collection(places), _collection(poles), stops);
  }

  final Map<String, dynamic> places;
  final Map<String, dynamic> poles;
  final Map<String, StopGroup> _stops;

  /// The stop of the feature with [id], null for a cluster.
  StopGroup? stop(String id) => _stops[id];

  /// The stop with [StopGroup.key] [key], null when it is not here any more.
  StopGroup? byKey(String key) => _stops.values.where((g) => g.key == key).firstOrNull;
}

/// Nothing on the map.
Map<String, dynamic> get emptyFeatures => _collection(const []);

/// One point, for the selected stop or the rider.
Map<String, dynamic> onePoint(LngLat at, {String id = 'one', String? name}) => _collection([
  _point(id, at, {'name': ?name}),
]);

Map<String, dynamic> _collection(List<Map<String, dynamic>> features) => {
  'type': 'FeatureCollection',
  'features': features,
};

Map<String, dynamic> _point(String id, LngLat at, Map<String, dynamic> properties) => {
  'type': 'Feature',
  'id': id,
  'properties': properties,
  'geometry': {
    'type': 'Point',
    'coordinates': [at.lng, at.lat],
  },
};

/// The middle of the poles of [stop].
LngLat placePoint(StopGroup stop) {
  var lng = 0.0, lat = 0.0;
  for (final i in stop.stopIndexes) {
    lng += stop.area.stops[i].lon;
    lat += stop.area.stops[i].lat;
  }
  final n = stop.stopIndexes.length;
  return LngLat(lng / n, lat / n);
}

/// The view that shows [area] on a map of [width] × [height] logical pixels.
/// Highway buses stop far outside their prefecture (Tokyo, Osaka), so the
/// outermost stops do not count.
MapView viewOfArea(AreaData area, {required double width, required double height}) {
  if (area.stops.isEmpty) return (centre: const LngLat(139.76, 35.68), zoom: 9);
  final lons = [for (final s in area.stops) s.lon]..sort();
  final lats = [for (final s in area.stops) s.lat]..sort();
  double at(List<double> sorted, double part) => sorted[((sorted.length - 1) * part).round()];
  final west = at(lons, 0.05), east = at(lons, 0.95);
  final south = at(lats, 0.05), north = at(lats, 0.95);
  // Web Mercator, tiles of 512 pixels: the whole world is 512 wide at zoom 0.
  double y(double lat) {
    final s = math.sin(lat * math.pi / 180);
    return 0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi);
  }

  double fit(double pixels, double part) => math.log(pixels * 0.85 / 512 / math.max(part, 1e-9)) / math.ln2;
  final zoom = math.min(fit(width, (east - west) / 360), fit(height, y(south) - y(north)));
  return (centre: LngLat((west + east) / 2, (south + north) / 2), zoom: zoom.clamp(6.0, 14.0));
}

/// Whether [view] is near a stop of [areas]: a place the rider looked at
/// before may be in a prefecture they removed since.
bool viewInAreas(MapView view, List<AreaData> areas, {double metres = 20000}) =>
    areas.any((a) => a.stops.any((s) => distanceMetres(view.centre, LngLat(s.lon, s.lat)) <= metres));

/// [view] as one text for the phone's settings, and back (null when it is
/// not one).
String encodeView(MapView view) =>
    [view.centre.lng, view.centre.lat, view.zoom].map((v) => v.toStringAsFixed(4)).join(',');

MapView? decodeView(String? text) {
  final v = [for (final p in (text ?? '').split(',')) double.tryParse(p)];
  if (v.length != 3 || v.any((x) => x == null || !x.isFinite)) return null;
  if (v[0]!.abs() > 180 || v[1]!.abs() > 85) return null;
  return (centre: LngLat(v[0]!, v[1]!), zoom: v[2]!.clamp(4.0, 18.0));
}
