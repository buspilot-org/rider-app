// An engine with both sets of area files (rider-app#199) behind an HTTP
// client: every request is recorded with its token, and a token on a public
// address, or a signed-in address without one, fails the test. The signed-in
// operator is made up.

import 'dart:async';
import 'dart:convert';

import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/area/member_area_source.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_areas.dart';

const memberOp = '9999999999999-examplebus';
String memberRef(String rowId) => '$memberOp:$rowId';

/// The test area with another operator, みほんバス (made up), under the ODPT
/// Basic License: a route from 富山駅前 over 県庁前 to みほん台, with a change
/// from the public file's west loop at 富山駅前.
Json memberAreaFile({String version = 'm1', String area = 'jp-16'}) {
  var text = jsonEncode(areaFile(version: version, eastStarts: const [37800], odpt: true, fare: 230));
  text = text
      .replaceAll(toyamaOp, memberOp)
      .replaceAll(toyamaOpRow, 'op-example')
      .replaceAll('"jp-16"', '"$area"')
      .replaceAll('総合病院前', 'みほん台')
      .replaceAll('そうごうびょういんまえ', 'みほんだい')
      .replaceAll('Sogo Byoin-mae', 'Mihondai')
      .replaceAll('"CC0 1.0"', '"ODPT Basic License"')
      .replaceAll('https://creativecommons.org/publicdomain/zero/1.0/', 'https://developer.odpt.org/terms');
  final json = (jsonDecode(text) as Map).cast<String, dynamic>();
  final op = (json['operators'] as List).single as Map;
  op['name'] = {'ja': 'みほんバス', 'en': 'Example Bus'};
  op['slug'] = 'examplebus';
  (op['attribution'] as Map)
    ..['publisherName'] = 'みほんバス株式会社'
    ..['feedName'] = 'みほんバス';
  json['provider'] = odptProvider;
  return json;
}

/// The catalogue of [files] (area files by version), at [path].
Json catalogueOf(Map<String, Json> files, String path) => {
  'v': 1,
  'areas': [
    for (final MapEntry(key: version, value: f) in files.entries)
      {
        ...(f['area'] as Map).cast<String, dynamic>(),
        'version': version,
        'url': '$path/${(f['area'] as Map)['id']}/$version.json',
        'bytes': 100000,
        'validFrom': '2026-04-01',
        'validTo': '2027-03-31',
        'operators': [
          for (final o in f['operators'] as List)
            {
              for (final k in const ['id', 'feedKey', 'name', 'realtime', 'attribution']) k: (o as Map)[k],
            },
        ],
      },
  ],
  'provider': files.isEmpty ? null : files.values.first['provider'],
  'processedBy': {'ja': 'Buspilot が加工して作成', 'en': 'Processed by Buspilot'},
};

class FakeAreaEngine {
  FakeAreaEngine({Map<String, Json>? public, Map<String, Json>? member})
    : public = public ?? {'v1': areaFile()},
      member = member ?? {'m1': memberAreaFile()} {
    // The app goes on after a failed request, so a wrong one is noted here.
    addTearDown(() => expect(wrong, isEmpty));
  }

  /// Requests that must never be made.
  final wrong = <String>[];

  static const base = 'https://engine.test';

  /// Area files by version.
  Map<String, Json> public;
  Map<String, Json> member;

  /// The device's token, and the one a refresh gives (null: no session).
  String? token = 'good';
  String? refreshed = 'good';
  int refreshes = 0;

  bool offline = false;

  /// Answers of the signed-in addresses instead of the files: status, and
  /// `Retry-After`. [busyFiles]: only for the files, not the catalogue.
  int? memberStatus;
  String? retryAfter;
  bool busyFiles = false;

  /// Holds the signed-in answers back until it completes.
  Completer<void>? memberGate;

  final requests = <String>[];
  List<String> get memberRequests => [for (final r in requests) if (r.startsWith('/v1/member')) r];

  Future<String?> accessToken({bool force = false}) async {
    if (force) {
      refreshes++;
      token = refreshed;
    }
    return token;
  }

  late final client = MockClient((req) async {
    final path = req.url.path;
    final auth = req.headers['authorization'] ?? req.headers['Authorization'];
    requests.add(path);
    if ('${req.url}'.contains('good')) wrong.add('a token in the address ${req.url}');
    if (offline) throw http.ClientException('offline');
    if (path.startsWith('/v1/public/')) {
      if (auth != null) wrong.add('a token to $path');
      return _serve(req, '/v1/public/areas', public);
    }
    if (!path.startsWith('/v1/member/areas') || !(auth ?? '').startsWith('Bearer ') || req.followRedirects) {
      wrong.add('$path, ${auth == null ? 'no token' : 'token'}, redirects ${req.followRedirects}');
    }
    await memberGate?.future;
    if (auth != 'Bearer good') return http.Response('{}', 401);
    if (memberStatus case final s? when !busyFiles || path != '/v1/member/areas') {
      return http.Response('{}', s, headers: {'retry-after': ?retryAfter});
    }
    return _serve(req, '/v1/member/areas', member);
  });

  http.Response _serve(http.Request req, String path, Map<String, Json> files) {
    http.Response json(Object body, String etag) => req.headers['If-None-Match'] == etag
        ? http.Response('', 304)
        : http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'etag': etag});
    if (req.url.path == path) return json(catalogueOf(files, path), '"${files.keys.join('-')}"');
    final version = req.url.pathSegments.last.replaceAll('.json', '');
    final file = files[version];
    return file == null ? http.Response('{}', 404) : json(file, '"$version"');
  }

  Areas areas({
    AreaCache? cache,
    AreaCache? memberCache,
    List<String>? chosen = const ['jp-16'],
    DateTime Function()? clock,
  }) {
    final c = cache ?? MemoryAreaCache();
    if (c is MemoryAreaCache && chosen != null) c.kept ??= jsonEncode({'chosen': chosen, 'operators': null});
    return Areas(
      source: HttpAreaSource(baseUrl: base, client: client),
      cache: c,
      memberSource: MemberAreaSource(baseUrl: base, token: accessToken, client: client),
      memberCache: memberCache ?? MemoryAreaCache(),
      clock: clock,
      parse: parseHere,
    );
  }
}
