import 'dart:convert';
import 'dart:io' show zlib;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as maplibre;

/// Reads the text of a style or TileJSON as MapLibre has it on the phone;
/// null when it has none.
typedef SavedText = Future<String?> Function(String url);

/// Where the map [style] takes its tiles from, by what MapLibre has on the
/// phone: the addresses of all its tile sources, with their placeholders
/// (`https://…/{z}/{x}/{y}.mvt`), one per line. Null when that is not
/// known.
///
/// MapLibre keeps every tile under this address. When it changes, the tiles
/// kept until then are no longer found. What the server names now does not
/// help here: MapLibre goes on with the addresses it has until a map is
/// opened with signal, also when it downloads an area.
Future<String?> savedTileAddress(String style, {SavedText read = readSavedMapText}) async {
  try {
    final sources = (await _json(read, style))?['sources'] as Map<String, dynamic>?;
    if (sources == null) return null;
    final found = <String>{};
    for (final source in sources.values.cast<Map<String, dynamic>>()) {
      var tiles = source['tiles'] as List?;
      if (tiles == null && source['type'] != 'geojson') {
        final url = source['url'] as String?;
        if (url == null) continue;
        tiles = (await _json(read, url))?['tiles'] as List?;
        // One address is missing: the answer would look like a change.
        if (tiles == null) return null;
      }
      found.addAll([...?tiles?.cast<String>()]);
    }
    return found.isEmpty ? null : (found.toList()..sort()).join('\n');
  } catch (e) {
    debugPrint('Saved tile address not read: $e');
    return null;
  }
}

Future<Map<String, dynamic>?> _json(SavedText read, String url) async {
  final text = await read(url);
  return text == null ? null : jsonDecode(text) as Map<String, dynamic>;
}

const _channel = MethodChannel('org.buspilot.rider/map_store');

/// Reads one entry of MapLibre's database, which has no call for it. The
/// platform side (MainActivity.kt, SavedMapText.swift) opens the file for
/// reading only.
Future<String?> readSavedMapText(String url) async {
  final path = await maplibre.getOfflineDatabasePath();
  if (path == null) return null;
  final row = await _channel.invokeMapMethod<String, Object?>('read', {'path': path, 'url': url});
  final data = row?['data'] as Uint8List?;
  if (data == null) return null;
  return utf8.decode(row!['compressed'] == true ? zlib.decode(data) : data);
}
