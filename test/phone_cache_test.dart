import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:buspilot_rider/src/data/cached_image.dart';
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/data/file_cache.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/map_data_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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

  group('MapDataCache', () {
    // LINESTRING(135 35, 135.1 35.1) as EWKB with SRID 4326.
    const hex = '0102000020E6100000020000000000000000E0604000000000008041403333333333E36040CDCCCCCCCC8C4140';
    final line = decodeEwkb(hex);

    test('a line is reused only at the same version', () async {
      expect(line, isNotNull);
      final cache = MapDataCache(MemoryFileCache());
      await cache.saveLine('s1', '2026-12-01T00:00:00+00:00', hex);
      expect(await cache.line('s1', '2026-12-01T00:00:00+00:00'), hasLength(line!.length));
      expect(await cache.line('s1', '2026-12-02T00:00:00+00:00'), isNull);
      await cache.forgetLine('s1');
      expect(await cache.line('s1', '2026-12-01T00:00:00+00:00'), isNull);
    });

    test('offline: the last line and stops of the map', () async {
      final cache = MapDataCache(MemoryFileCache());
      expect(await cache.offline(shapeId: 's1', stopIds: const ['b', 'a']), isNull);
      await cache.saveLine('s1', 'v1', hex);
      await cache.saveStops(const ['b', 'a'], const {'a': LngLat(135, 35), 'b': LngLat(135.1, 35.1)});
      // Same stops in another order: the same map.
      final kept = await cache.offline(shapeId: 's1', stopIds: const ['a', 'b']);
      expect(kept!.line, hasLength(line!.length));
      expect(kept.stops['b']!.lat, 35.1);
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
          _ => http.Response('', 404),
        };
      });
      final engine = HttpEngineLive(
        baseUrl: 'https://engine.test',
        token: ({bool force = false}) async => null,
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
      await expectLater(CachedNetworkImage.imageBytes(url, files: files, client: client), throwsA(anything));
      expect(files.files, isEmpty);
    });
  });
}
