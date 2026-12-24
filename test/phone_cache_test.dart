import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/cached_image.dart';
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/data/file_cache.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/map_data_cache.dart';
import 'package:buspilot_rider/src/data/supabase_api.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/painting.dart' show NetworkImageLoadException;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthClientOptions, SupabaseClient;

// Logos, covers and route lines kept on the phone (rider-app#145).

Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  group('DiskFileCache', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('file_cache_test'));
    tearDown(() => root.deleteSync(recursive: true));

    test('keeps bytes and tag across instances', () async {
      await DiskFileCache(root: () async => root).write('a', CachedFile(bytes('one'), tag: '"t1"'));
      final f = await DiskFileCache(root: () async => root).read('a');
      expect(utf8.decode(f!.bytes), 'one');
      expect(f.tag, '"t1"');
      expect(await DiskFileCache(root: () async => root).read('b'), isNull);
    });

    test('a file of another key reads as a miss', () async {
      final cache = DiskFileCache(root: () async => root);
      await cache.write('a', CachedFile(bytes('one')));
      final meta = File('${root.path}/answers/${DiskFileCache.name('a')}.meta');
      meta.writeAsStringSync(jsonEncode({'key': 'other', 'tag': null}));
      expect(await cache.read('a'), isNull);
    });

    test('remove and clear', () async {
      final cache = DiskFileCache(root: () async => root);
      await cache.write('a', CachedFile(bytes('one')));
      await cache.write('b', CachedFile(bytes('two')));
      await cache.remove('a');
      expect(await cache.read('a'), isNull);
      expect(await cache.read('b'), isNotNull);
      await cache.clear();
      expect(Directory('${root.path}/answers').existsSync(), isFalse);
      expect(await cache.read('b'), isNull);
      // Usable again after clearing.
      await cache.write('c', CachedFile(bytes('three')));
      expect(await cache.read('c'), isNotNull);
    });

    test('keeps at most maxEntries, dropping the oldest', () async {
      final cache = DiskFileCache(root: () async => root, maxEntries: 3);
      for (var i = 0; i < 5; i++) {
        await cache.write('k$i', CachedFile(bytes('$i')));
        // Distinct modification times.
        final meta = File('${root.path}/answers/${DiskFileCache.name('k$i')}.meta');
        meta.setLastModifiedSync(DateTime(2026, 1, 1, 0, i));
      }
      // Pruning runs on the 1st and every 20th write after it.
      for (var i = 5; i < 21; i++) {
        await cache.write('k$i', CachedFile(bytes('$i')));
        File('${root.path}/answers/${DiskFileCache.name('k$i')}.meta').setLastModifiedSync(DateTime(2026, 1, 2, 0, i));
      }
      final metas = Directory('${root.path}/answers').listSync().where((e) => e.path.endsWith('.meta'));
      final bins = Directory('${root.path}/answers').listSync().where((e) => e.path.endsWith('.bin'));
      expect(metas.length, 3);
      expect(bins.length, 3);
      expect(await cache.read('k20'), isNotNull);
      expect(await cache.read('k0'), isNull);
    });
  });

  group('Office route lines (SupabaseApi.fetchMapData)', () {
    // LINESTRING(135 35, 135.1 35.1) as EWKB with SRID 4326.
    const hex = '0102000020E6100000020000000000000000E0604000000000008041403333333333E36040CDCCCCCCCC8C4140';
    // POINT(135 35).
    const point = '0101000020E61000000000000000E060400000000000804140';

    late List<String> asked;
    late String version;
    late String mode; // 'ok', 'down', 'refused', 'hidden'
    late MemoryFileCache files;
    late SupabaseClient client;
    late SupabaseApi api;

    setUp(() {
      asked = [];
      version = '2026-12-01T00:00:00+00:00';
      mode = 'ok';
      files = MemoryFileCache();
      client = SupabaseClient(
        'https://backend.test',
        'key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((req) async {
          final q = '${req.url.pathSegments.last}?${req.url.queryParameters['select']}';
          asked.add(q);
          if (mode == 'down') throw const SocketException('no signal');
          if (mode == 'refused') return http.Response('{"message":"bad"}', 400, request: req);
          final rows = switch (q) {
            _ when mode == 'hidden' => <Object>[],
            'shape?updated_at' => [
              {'updated_at': version},
            ],
            'shape?geom,updated_at' => [
              {'geom': hex, 'updated_at': version},
            ],
            'stop_location?id,location' => [
              {'id': 'a', 'location': point},
            ],
            _ => throw StateError(q),
          };
          return http.Response(jsonEncode(rows), 200, headers: {'content-type': 'application/json'}, request: req);
        }),
      );
      api = SupabaseApi(client, files: files);
    });
    tearDown(() => client.dispose());

    Future<MapData> map() => api.fetchMapData(shapeId: 's1', stopIds: const ['a']);

    /// [map] with the network down, on a fake clock: the client's own
    /// retries take seconds of real time otherwise.
    (MapData?, Object?) offlineMap() {
      mode = 'down';
      return fakeAsync((time) {
        MapData? data;
        Object? error;
        map().then<void>((d) => data = d, onError: (Object e) => error = e);
        time.elapse(const Duration(seconds: 60));
        return (data, error);
      });
    }

    test('first view loads the line with its timestamp in one query', () async {
      final data = await map();
      expect(data.line, hasLength(2));
      expect(data.stops.keys, ['a']);
      expect(asked.where((q) => q.startsWith('shape')), ['shape?geom,updated_at']);
    });

    test('unchanged shape: only the timestamp is asked for', () async {
      await map();
      await pumpEventQueue();
      asked.clear();
      expect((await map()).line, hasLength(2));
      expect(asked.where((q) => q.startsWith('shape')), ['shape?updated_at']);
    });

    test('edited in Office: loaded again', () async {
      await map();
      await pumpEventQueue();
      version = '2026-12-02T00:00:00+00:00';
      asked.clear();
      await map();
      expect(asked.where((q) => q.startsWith('shape')), ['shape?updated_at', 'shape?geom,updated_at']);
      await pumpEventQueue();
      expect(files.files['shape:s1']!.tag, version);
    });

    test('no longer visible (left an invite-only route): nothing kept', () async {
      await map();
      await pumpEventQueue();
      expect(files.files.keys, containsAll(['shape:s1', 'map-stops:a']));
      mode = 'hidden';
      final data = await map();
      expect(data.isEmpty, isTrue);
      await pumpEventQueue();
      expect(files.files, isEmpty);
      // And so nothing to show offline either.
      expect(offlineMap().$2, isA<OfflineException>());
    });

    test('no signal: the map as last shown', () async {
      await map();
      await pumpEventQueue();
      final (data, error) = offlineMap();
      expect(error, isNull);
      expect(data!.line, hasLength(2));
      expect(data.stops['a']!.lng, 135);
    });

    test('no signal and nothing kept: offline as before', () {
      expect(offlineMap().$2, isA<OfflineException>());
    });

    test('a refusal is not hidden behind the kept map', () async {
      await map();
      await pumpEventQueue();
      mode = 'refused';
      await expectLater(map(), throwsA(isNot(isA<OfflineException>())));
    });
  });

  test('a write that lands after clear() is dropped', () async {
    final root = Directory.systemTemp.createTempSync('file_cache_clear');
    addTearDown(() => root.deleteSync(recursive: true));
    final cache = DiskFileCache(root: () async => root);
    await cache.write('a', CachedFile(bytes('one')));
    final late = cache.write('b', CachedFile(bytes('two')));
    await cache.clear();
    await late;
    expect(await cache.read('b'), isNull);
    expect(await cache.read('a'), isNull);
  });

  test('images are decoded to just cover the box, never scaled up', () {
    // 1000×500 logo in a 108×108 circle: the height must reach 108.
    final s = CachedNetworkImage.coverSize(1000, 500, width: 108, height: 108);
    expect((s.width, s.height), (216, 108));
    // Already small: as it is.
    final small = CachedNetworkImage.coverSize(80, 80, width: 108, height: 108);
    expect((small.width, small.height), (null, null));
  });

  group('MapDataCache', () {
    test('offline: same stops in another order are the same map', () async {
      final cache = MapDataCache(MemoryFileCache());
      expect(await cache.offline(shapeId: null, stopIds: const ['b', 'a']), isNull);
      await cache.saveStops(const ['b', 'a'], const {'a': LngLat(135, 35), 'b': LngLat(135.1, 35.1)});
      final kept = await cache.offline(shapeId: null, stopIds: const ['a', 'b']);
      expect(kept!.stops['b']!.lat, 35.1);
    });
  });

  group('imported route shapes', () {
    const body = '{"shapes":[{"directions":[0],"coordinates":[[135,35],[135.1,35.1]]}]}';

    test('kept with the ETag, checked with If-None-Match, shown offline', () async {
      final files = MemoryFileCache();
      final sent = <String?>[];
      var answer = 'ok';
      final client = MockClient((req) async {
        sent.add(req.headers['If-None-Match']);
        return switch (answer) {
          'ok' => http.Response(body, 200, headers: {'etag': '"v1"'}),
          'same' => http.Response('', 304),
          'down' => throw const SocketException('no signal'),
          'busy' => http.Response('', 503),
          'untagged' => http.Response(body, 200),
          'broken' => http.Response('', 304),
          _ => http.Response('', 404),
        };
      });
      final engine = HttpEngineLive(
        baseUrl: 'https://engine.test',
        token: ({bool force = false}) async => 'token',
        client: client,
        files: files,
      );

      expect((await engine.routeShapes('feed:r1')).single.line, hasLength(2));
      expect(files.files.values.single.tag, '"v1"');

      answer = 'same';
      expect((await engine.routeShapes('feed:r1')).single.line, hasLength(2));
      expect(sent, [null, '"v1"']);

      answer = 'down';
      expect((await engine.routeShapes('feed:r1')).single.directions, [0]);

      answer = 'busy';
      expect(await engine.routeShapes('feed:r1'), hasLength(1));

      // The kept copy unreadable: dropped and loaded again whole.
      files.files['route-shapes:feed:r1'] = CachedFile(bytes('{'), tag: '"v1"');
      answer = 'ok';
      sent.clear();
      expect(await engine.routeShapes('feed:r1'), hasLength(1));
      // A changed answer replaces it without reading it.
      expect(sent, ['"v1"']);
      answer = 'broken';
      sent.clear();
      files.files['route-shapes:feed:r1'] = CachedFile(bytes('{'), tag: '"v1"');
      await expectLater(engine.routeShapes('feed:r1'), throwsA(isA<EngineUnavailable>()));
      // The 304 for an unreadable copy: dropped, asked again without a tag.
      expect(sent, ['"v1"', null]);
      expect(files.files, isEmpty);

      // Answered without an ETag: nothing kept to check later.
      answer = 'ok';
      await engine.routeShapes('feed:r1');
      answer = 'untagged';
      await engine.routeShapes('feed:r1');
      await pumpEventQueue();
      expect(files.files, isEmpty);

      answer = 'ok';
      await engine.routeShapes('feed:r1');
      await pumpEventQueue();
      answer = 'gone';
      expect(await engine.routeShapes('feed:r1'), isEmpty);
      expect(files.files, isEmpty);

      answer = 'down';
      await expectLater(engine.routeShapes('feed:r1'), throwsA(isA<EngineUnavailable>()));
    });
  });

  group('CachedNetworkImage', () {
    setUp(CachedNetworkImage.resetChecked);
    const url = 'https://backend.test/storage/v1/object/public/operator-branding/op/logo.png';

    test('loads once, then shows the kept copy and checks it once per start', () async {
      final files = MemoryFileCache();
      final sent = <String?>[];
      var image = 'first';
      final client = MockClient((req) async {
        sent.add(req.headers['If-None-Match']);
        if (req.headers['If-None-Match'] == '"$image"') return http.Response('', 304);
        return http.Response(image, 200, headers: {'etag': '"$image"'});
      });

      expect(utf8.decode(await CachedNetworkImage.imageBytes(url, files: files, client: client)), 'first');
      // Loaded this start: not checked again.
      expect(utf8.decode(await CachedNetworkImage.imageBytes(url, files: files, client: client)), 'first');
      expect(sent, [null]);

      // Next start, changed in Office: the kept copy shows, the new one is
      // kept for the start after.
      CachedNetworkImage.resetChecked();
      image = 'second';
      expect(utf8.decode(await CachedNetworkImage.imageBytes(url, files: files, client: client)), 'first');
      await pumpEventQueue();
      expect(sent, [null, '"first"']);
      expect(utf8.decode(files.files['image:$url']!.bytes), 'second');
    });

    test('offline: the kept copy, checked again later', () async {
      final files = MemoryFileCache();
      await files.write('image:$url', CachedFile(bytes('kept'), tag: '"k"'));
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        throw const SocketException('no signal');
      });
      expect(utf8.decode(await CachedNetworkImage.imageBytes(url, files: files, client: client)), 'kept');
      await pumpEventQueue();
      expect(await CachedNetworkImage.imageBytes(url, files: files, client: client), isNotEmpty);
      await pumpEventQueue();
      expect(calls, 2);
    });

    test('not found: an error, nothing kept', () async {
      final files = MemoryFileCache();
      final client = MockClient((_) async => http.Response('', 400));
      await expectLater(
        CachedNetworkImage.imageBytes(url, files: files, client: client),
        throwsA(isA<NetworkImageLoadException>()),
      );
      expect(files.files, isEmpty);
    });
  });
}
