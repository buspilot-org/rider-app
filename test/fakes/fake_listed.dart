// The files of operators listed in search by Office (server#113): the demo
// school of `fake_api.dart`, whose 朝便A is public, in the test area.

import 'dart:convert';
import 'dart:typed_data';

import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/data/models.dart';

import 'fake_api.dart';
import 'fake_areas.dart';
import 'fake_engine.dart';

/// Its stops, by position: s1, s2, s3, s4, s2, s5.
const listedOrder = [0, 1, 2, 3, 1, 4];

Json listedAreaFile({bool route = true}) => {
  'v': 1,
  'area': {
    'id': 'jp-16',
    'name': {'ja': '富山県', 'en': 'Toyama'},
  },
  'provider': null,
  'operators': [
    {
      'id': opId,
      'slug': 'demo',
      'name': {'en': 'Kitano Demo International School', 'ja': '北野デモ国際学校'},
      'timeZone': 'Asia/Tokyo',
      'source': 'office',
      'realtime': true,
      'fare': null,
    },
  ],
  'routes': [
    if (route)
      {
        'id': routeId,
        'op': 0,
        'name': {'en': 'Morning route A', 'ja': '朝便A'},
        'shortName': 'A',
        'color': '1E6FD9',
        'textColor': 'FFFFFF',
        'type': 3,
      },
  ],
  'stops': [
    for (final (i, (en, ja)) in const [
      ('Shin-Kobe Station', '新神戸駅'),
      ('Kitano-zaka', '北野坂'),
      ('Sannomiya', '三宮'),
      ('Motomachi', '元町'),
      ('School', '学校'),
    ].indexed)
      {
        'id': 's${i + 1}',
        'op': 0,
        'name': {'en': en, 'ja': ja},
        'lon': 137.23 + i / 100,
        'lat': 36.70,
        'group': i,
      },
  ],
  'patterns': [
    if (route)
      {
        'route': 0,
        'stops': listedOrder,
        'times': [for (final t in const [0, 300, 540, 900, 1260, 1500]) ...[t, t]],
      },
  ],
  'calendars': [
    {'op': 0, 'weekdays': 31, 'start': '2026-04-01', 'end': '2027-03-31'},
  ],
  'trips': [
    if (route)
      for (final (id, start) in const [(trip0730, 27000), (trip0810, 29400)])
        {'id': id, 'pattern': 0, 'calendar': 0, 'start': start},
  ],
};

/// Serves [file] (null: no operator is listed) as the engine does.
class FakeListedSource implements AreaSource {
  FakeListedSource() : file = listedAreaFile();

  Json? file;
  String version = 'l1';
  bool offline = false;
  int catalogueRequests = 0;
  final fileRequests = <String>[];

  void change(String version, Json? file) {
    this.version = version;
    this.file = file;
  }

  @override
  Future<CatalogueAnswer> fetchCatalogue({String? etag}) async {
    catalogueRequests++;
    if (offline) throw Exception('503');
    if (etag == '"$version"') return (body: null, etag: etag);
    final file = this.file;
    final body = {
      'v': 1,
      'areas': [
        if (file != null)
          {
            ...(file['area'] as Map).cast<String, dynamic>(),
            'bbox': [137.2, 36.6, 137.3, 36.8],
            'version': version,
            'url': '/v1/public/listed-areas/jp-16/$version.json',
            'bytes': 900,
            'validFrom': null,
            'validTo': null,
            'operators': [
              for (final o in file['operators'] as List)
                {for (final k in const ['id', 'name', 'source', 'realtime']) k: (o as Map)[k]},
            ],
          },
      ],
      'provider': null,
    };
    return (body: jsonEncode(body), etag: '"$version"');
  }

  @override
  Future<Uint8List> fetchAreaFile(String url) async {
    fileRequests.add(url);
    if (!url.endsWith('/$version.json') || file == null) throw AreaFileGone(url);
    return utf8.encode(jsonEncode(file));
  }
}

/// The test area with the open data of [open] and the operators [listed].
Areas areasWithListed(FakeListedSource listed, {AreaSource? open, MemoryAreaCache? cache, List<String>? chosen = const ['jp-16']}) {
  final c = MemoryAreaCache();
  if (chosen != null) c.kept = jsonEncode({'chosen': chosen, 'operators': null});
  return Areas(
    source: open ?? FakeAreaSource(),
    cache: c,
    listedSource: listed,
    listedCache: cache ?? MemoryAreaCache(),
    parse: parseHere,
  );
}

/// 2026-11-23 (Monday) in Japan, [s] seconds after midnight.
String at(int s) => DateTime.utc(2026, 11, 22, 15).add(Duration(seconds: s)).toIso8601String();

const _offsets = [0, 300, 540, 900, 1260, 1500];

/// The engine's view of the listed 07:30 bus (or the one at [start]).
/// [tripId]: null for an engine that does not name the timetable's trip.
Json listedView({
  String? tripId,
  bool offRoute = false,
  String id = 'live-a',
  int start = 27000,
  String status = 'active',
  bool stale = false,
  bool stops = true,
  int lateS = 0,
  int passed = 0,
}) => {
  ...tripView(id, status: status, stale: stale, delayS: lateS, offRoute: offRoute),
  'tripId': tripId,
  'routeId': routeId,
  'scheduledStart': at(start),
  'scheduledEnd': at(start + 1500),
  'stops': [
    if (stops)
      for (final (i, s) in listedOrder.indexed)
        {
          'sequence': i + 1,
          'stop': {'id': 's${s + 1}'},
          'state': i < passed ? 'passed' : 'upcoming',
          'scheduledArrival': at(start + _offsets[i]),
          'scheduledDeparture': at(start + _offsets[i]),
          'eta': i < passed || status != 'active' ? null : at(start + _offsets[i] + lateS),
          'arrivedAt': null,
          'departedAt': i < passed ? at(start + _offsets[i] + lateS) : null,
          'passedAt': null,
        },
  ],
};
