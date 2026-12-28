import 'dart:convert';

import 'package:buspilot_rider/src/platform/saved_tile_address.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const style = 'https://example.org/style.json', json = 'https://example.org/base.json';
  const tiles = 'https://example.org/1/{z}/{x}/{y}.mvt';

  Future<String?> address(Map<String, Object> saved) =>
      savedTileAddress(style, read: (url) async => saved[url] == null ? null : jsonEncode(saved[url]));

  test('from the TileJSON the style names', () async {
    expect(
      await address({
        style: {
          'sources': {
            'base': {'type': 'vector', 'url': json},
          },
        },
        json: {
          'tiles': [tiles],
        },
      }),
      tiles,
    );
  });

  test('of all sources, in a fixed order; GeoJSON has no tiles', () async {
    final sources = {
      'b': {'type': 'raster', 'tiles': ['https://b.example.org/{z}/{x}/{y}.png']},
      'a': {'type': 'vector', 'tiles': ['https://a.example.org/{z}/{x}/{y}.mvt']},
      'stops': {'type': 'geojson', 'url': 'https://example.org/stops.geojson'},
    };
    expect(
      await address({
        style: {'sources': sources},
      }),
      'https://a.example.org/{z}/{x}/{y}.mvt\nhttps://b.example.org/{z}/{x}/{y}.png',
    );
  });

  test('not known without the style, the TileJSON, or with an unreadable one', () async {
    expect(await address({}), isNull);
    expect(
      await address({
        style: {
          'sources': {
            'base': {'type': 'vector', 'url': json},
          },
        },
      }),
      isNull,
    );
    expect(await savedTileAddress(style, read: (_) async => '<html>'), isNull);
    expect(await savedTileAddress(style, read: (_) => throw Exception('locked')), isNull);
  });
}
