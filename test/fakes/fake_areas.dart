// A small area file in the format of server#95 (`docs/area-files.md`, v1),
// modelled on Toyama's まいどはやバス (two poles at 富山駅前, a loop) and a
// weekday route, and an area source that answers like the engine.

import 'dart:convert';
import 'dart:typed_data';

import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/data/models.dart';

/// まいどはやバス as the app knows it: by its feed key (rider-app#127).
const toyamaOp = '1700000000000-toyamacity';

/// Its row id in the database (until server#175).
const toyamaOpRow = 'op-toyama';

/// The stable ref (`<feed key>:<GTFS id>`) of a route, stop or trip of the
/// test file with row id [rowId]; the fake's GTFS ids are the row ids.
String toyamaRef(String rowId) => '$toyamaOp:$rowId';

/// The row id of [ref] (as the server maps it).
String toyamaRow(String ref) => ref.startsWith('$toyamaOp:') ? ref.substring(toyamaOp.length + 1) : ref;

const gtfsDataJpProvider = {
  'name': {'ja': 'GTFSデータリポジトリ', 'en': 'GTFS data repository'},
  'url': 'https://gtfs-data.jp/',
  'licenceId': 'CC BY 4.0',
};

const odptProvider = {
  'name': {'ja': '公共交通オープンデータセンター', 'en': 'Public Transportation Open Data Center'},
  'url': 'https://www.odpt.org/',
  'licenceId': null,
};

/// Stops: 0/1 富山駅前 (two poles), 2 西町, 3 グランドプラザ前, 4 総曲輪,
/// 5 県庁前, 6 総合病院前.
/// [eastStarts]: extra daily trips of the east route (seconds after
/// midnight), so that 西町 → 総合病院前 works with one change at 富山駅前.
/// [fare]: the operator's flat fare; [noFareField]: a file from before
/// server#111, without the field.
/// [odpt]: the operator's feed came from ODPT instead of gtfs-data.jp.
/// [realtime]: its publisher also has live data (server#47).
Json areaFile({
  String version = 'v1',
  List<int> eastStarts = const [],
  bool odpt = false,
  int? fare,
  bool noFareField = false,
  bool realtime = false,
}) => {
  'v': 1,
  'area': {
    'id': 'jp-16',
    'name': {'ja': '富山県', 'en': 'Toyama'},
  },
  'provider': {
    'name': {'ja': 'GTFSデータリポジトリ', 'en': 'GTFS data repository'},
    'url': 'https://gtfs-data.jp/',
    'licenceId': 'CC BY 4.0',
  },
  'processedBy': {'ja': 'Buspilot が加工して作成', 'en': 'Processed by Buspilot'},
  'operators': [
    {
      'id': toyamaOpRow,
      'feedKey': toyamaOp,
      'slug': 'gtfs-toyamacity-maidohayabus',
      'name': {'ja': '富山市', 'en': 'Toyama City'},
      'timeZone': 'Asia/Tokyo',
      'source': 'import',
      'realtime': false,
      'publisherHasRealtime': realtime,
      if (!noFareField) 'fare': fare,
      'attribution': {
        'publisherName': '富山市',
        'publisherUrl': 'https://www.city.toyama.lg.jp/',
        'feedName': 'まいどはやバス',
        'feedPageUrl': 'https://gtfs-data.jp/search?q=maidohaya',
        'licenceId': 'CC0 1.0',
        'licenceUrl': 'https://creativecommons.org/publicdomain/zero/1.0/',
        // 2026-10-04 in Japan (late on 10-03 in UTC).
        'asOf': '2026-10-03T16:00:00.000Z',
        'timetableStartsOn': '2026-04-01',
        'timetableEndsOn': '2027-03-31',
        // 2026-10-05 12:00 in Japan.
        'obtainedAt': '2026-10-05T03:00:00.000Z',
        'provider': odpt ? odptProvider : gtfsDataJpProvider,
      },
      'futureField': 'ignored',
    },
  ],
  'routes': [
    {
      'id': 'route-west',
      'ref': toyamaRef('route-west'),
      'op': 0,
      'gtfsId': '10',
      'name': {'ja': '西ルート', 'en': 'West Route'},
      'shortName': '西',
      'color': 'E60012',
      'textColor': 'FFFFFF',
      'type': 3,
    },
    {
      'id': 'route-east',
      'ref': toyamaRef('route-east'),
      'op': 0,
      'gtfsId': '10B',
      'name': {'ja': '東ルート', 'en': 'East Route'},
      'type': 3,
    },
  ],
  'stops': [
    _stop('stop-eki-1', '富山駅前', 'とやまえきまえ', 'Toyama Station', 137.212183, 36.699941, 0),
    _stop('stop-eki-2', '富山駅前', 'とやまえきまえ', 'Toyama Station', 137.211775, 36.699752, 0),
    _stop('stop-nishicho', '西町', 'にしちょう', 'Nishicho', 137.2141, 36.6890, 1),
    _stop('stop-grand', 'グランドプラザ前', 'ぐらんどぷらざまえ', 'Grand Plaza', 137.2122, 36.6905, 2),
    _stop('stop-sogawa', '総曲輪', 'そうがわ', 'Sogawa', 137.2109, 36.6911, 3),
    _stop('stop-kencho', '県庁前', 'けんちょうまえ', 'Kencho-mae', 137.2150, 36.6960, 4),
    _stop('stop-byoin', '総合病院前', 'そうごうびょういんまえ', 'Sogo Byoin-mae', 137.2200, 36.6930, 5),
  ],
  'patterns': [
    // West loop: 富山駅前(1) → 西町 → グランドプラザ前 → 総曲輪 → 富山駅前(2).
    {
      'route': 0,
      'direction': 0,
      'stops': [0, 2, 3, 4, 1],
      'times': [0, 0, 300, 300, 420, 480, 600, 600, 1140, 1140],
    },
    // East: 富山駅前(2) → 県庁前 → 総合病院前.
    {
      'route': 1,
      'stops': [1, 5, 6],
      'times': [0, 0, 240, 240, 600, 600],
    },
  ],
  'calendars': [
    {
      'op': 0,
      'weekdays': 127,
      'start': '2026-04-01',
      'end': '2027-03-31',
      'removed': [
        ['2026-12-29', '2027-01-03'],
      ],
    },
    {
      'op': 0,
      'weekdays': 31,
      'start': '2026-04-01',
      'end': '2027-03-31',
      'added': [
        ['2026-11-28', '2026-11-28'],
      ],
    },
  ],
  'trips': [
    for (final (i, start) in const [36000, 37800, 39600, 52200, 86400 + 600].indexed)
      {
        'id': 'trip-west-$i',
        'ref': toyamaRef('trip-west-$i'),
        'gtfsId': 'west_$i',
        'pattern': 0,
        'calendar': 0,
        'start': start,
        'headsign': {'ja': '富山駅前', 'en': 'Toyama Station'},
      },
    {
      'id': 'trip-east-0',
      'ref': toyamaRef('trip-east-0'),
      'gtfsId': 'east_0',
      'pattern': 1,
      'calendar': 1,
      'start': 32400,
      'headsign': {'ja': '総合病院', 'en': 'General Hospital'},
    },
    for (final start in eastStarts)
      {
        'id': 'trip-east-$start',
        'ref': toyamaRef('trip-east-$start'),
        'gtfsId': 'east_$start',
        'pattern': 1,
        'calendar': 0,
        'start': start,
        'headsign': {'ja': '総合病院', 'en': 'General Hospital'},
      },
  ],
};

Json _stop(String id, String ja, String reading, String en, double lon, double lat, int group) => {
  'id': id,
  'ref': toyamaRef(id),
  'op': 0,
  'gtfsId': id,
  'name': {'ja': ja, 'ja-Hrkt': reading, 'en': en},
  'lon': lon,
  'lat': lat,
  'group': group,
};

Json catalogue({String version = 'v1'}) {
  final file = areaFile(version: version);
  final op = (file['operators'] as List).first as Map;
  return {
    'v': 1,
    'areas': [
      {
        'id': 'jp-16',
        'name': {'ja': '富山県', 'en': 'Toyama'},
        'bbox': [137.2, 36.6, 137.3, 36.7],
        'version': version,
        'url': '/v1/public/areas/jp-16/$version.json',
        'bytes': 1234,
        'validFrom': '2026-04-01',
        'validTo': '2027-03-31',
        'counts': {'operators': 1, 'routes': 2, 'stops': 7, 'trips': 6},
        'operators': [
          {'id': op['id'], 'name': op['name'], 'realtime': false, 'attribution': op['attribution']},
        ],
      },
    ],
    'provider': file['provider'],
    'processedBy': file['processedBy'],
  };
}

/// Answers like the engine: the catalogue with an ETag (304 when it
/// matches), area files by URL.
class FakeAreaSource implements AreaSource {
  FakeAreaSource({this.version = 'v1', this.eastStarts = const [], this.fare, this.noFareField = false, this.realtime = false});

  String version;
  final List<int> eastStarts;
  final int? fare;
  final bool noFareField;
  final bool realtime;
  bool offline = false;

  /// URLs that answer 404 (a version the engine no longer keeps).
  final gone = <String>{};

  /// Area file URLs answering with text that is not an area file.
  final broken = <String>{};

  final catalogueRequests = <String?>[];
  final fileRequests = <String>[];

  String get etag => '"cat-$version"';

  @override
  Future<CatalogueAnswer> fetchCatalogue({String? etag}) async {
    catalogueRequests.add(etag);
    if (offline) throw Exception('offline');
    if (etag == this.etag) return (body: null, etag: etag);
    return (body: jsonEncode(catalogue(version: version)), etag: this.etag);
  }

  @override
  Future<Uint8List> fetchAreaFile(String url) async {
    fileRequests.add(url);
    if (offline) throw Exception('offline');
    if (gone.contains(url)) throw AreaFileGone(url);
    if (broken.contains(url)) return utf8.encode('{"v": 1, "area": 3}');
    return utf8.encode(
      jsonEncode(areaFile(version: version, eastStarts: eastStarts, fare: fare, noFareField: noFareField, realtime: realtime)),
    );
  }
}

/// Areas backed by [source] and an in-memory cache, parsing on this thread.
/// [chosen]: the areas the rider chose before, unless [cache] knows; null:
/// none yet.
Areas fakeAreas(
  AreaSource source, {
  MemoryAreaCache? cache,
  DateTime Function()? clock,
  List<String>? chosen = const ['jp-16'],
}) {
  final c = cache ?? MemoryAreaCache();
  if (chosen != null) c.kept ??= jsonEncode({'chosen': chosen, 'operators': null});
  return Areas(source: source, cache: c, clock: clock, parse: parseHere);
}
