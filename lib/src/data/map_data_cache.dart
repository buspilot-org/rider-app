import 'dart:convert';
import 'dart:typed_data';

import 'api.dart' show MapData;
import 'ewkb.dart';
import 'file_cache.dart';

/// Route lines and stop positions of Office routes kept on the phone
/// (rider-app#145).
///
/// A line is kept by shape id with the shape's `updated_at`: the app asks
/// only for that timestamp and loads the line again when it moved (Office
/// edits shapes in place). Stop positions are kept per map, only for when
/// the network fails: online they are always read fresh, as they are small
/// and a moved stop must show where it is now.
class MapDataCache {
  MapDataCache(this.files);

  final FileCache files;

  static String _lineKey(String shapeId) => 'shape:$shapeId';
  static String _stopsKey(List<String> stopIds) => 'map-stops:${([...stopIds]..sort()).join(',')}';

  /// The kept line of [shapeId] and its version, whatever it is; null when
  /// none is kept.
  Future<({String version, List<LngLat> line})?> kept(String shapeId) async {
    final f = await files.read(_lineKey(shapeId));
    final version = f?.tag;
    if (f == null || version == null) return null;
    final line = decodeEwkb(utf8.decode(f.bytes, allowMalformed: true));
    return line == null || line.isEmpty ? null : (version: version, line: line);
  }

  /// Keeps the line [hex] (EWKB, as PostgREST sends it) of [shapeId] at
  /// [version].
  Future<void> saveLine(String shapeId, String version, String hex) =>
      files.write(_lineKey(shapeId), CachedFile(Uint8List.fromList(utf8.encode(hex)), tag: version));

  /// The shape is gone or no longer visible: its line is dropped too.
  Future<void> forgetLine(String shapeId) => files.remove(_lineKey(shapeId));

  /// None of the stops is visible any more: nothing is kept for them.
  Future<void> forgetStops(List<String> stopIds) => files.remove(_stopsKey(stopIds));

  Future<void> saveStops(List<String> stopIds, Map<String, LngLat> stops) {
    final json = {
      for (final e in stops.entries) e.key: [e.value.lng, e.value.lat],
    };
    return files.write(_stopsKey(stopIds), CachedFile(Uint8List.fromList(utf8.encode(jsonEncode(json)))));
  }

  /// What was last shown for this map, whatever its version: for when the
  /// network fails. Null when nothing is kept.
  Future<MapData?> offline({required String? shapeId, required List<String> stopIds}) async {
    var line = const <LngLat>[];
    if (shapeId != null) {
      final f = await files.read(_lineKey(shapeId));
      if (f != null) line = decodeEwkb(utf8.decode(f.bytes, allowMalformed: true)) ?? const [];
    }
    final stops = <String, LngLat>{};
    if (stopIds.isNotEmpty) {
      final f = await files.read(_stopsKey(stopIds));
      if (f != null) {
        try {
          final json = jsonDecode(utf8.decode(f.bytes));
          if (json is Map) {
            for (final e in json.entries) {
              final v = e.value;
              if (e.key is String && v is List && v.length == 2 && v[0] is num && v[1] is num) {
                stops[e.key as String] = LngLat((v[0] as num).toDouble(), (v[1] as num).toDouble());
              }
            }
          }
        } on FormatException {
          // Unreadable: nothing kept.
        }
      }
    }
    final data = MapData(line: line, stops: stops);
    return data.isEmpty ? null : data;
  }
}
