// Only the timetables the rider uses are downloaded (rider-app#144): those
// of the prefecture they are in or picked, and those of the stops they
// follow.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:buspilot_rider/src/area/area_catalog.dart';
import 'package:buspilot_rider/src/area/area_nearby.dart';
import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/area/prefectures.dart';
import 'package:buspilot_rider/src/data/ewkb.dart' show LngLat;
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/ui/find/area_choice.dart';
import 'package:buspilot_rider/src/ui/find/find_search_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

const _toyama = LngLat(137.2137, 36.7013);
const _kyoto = LngLat(135.7588, 34.9858);

/// Toyama (jp-16, the test file) and copies of it under other prefectures'
/// ids, each with its own operator.
class _Source implements AreaSource {
  _Source({this.feedKeys = true});

  /// Whether the catalogue names feed keys (a newer server).
  final bool feedKeys;
  final files = <String>[];
  bool offline = false;
  Completer<void>? gate;

  static const ids = {'jp-16': '富山県', 'jp-17': '石川県', 'jp-28': '兵庫県'};
  static String key(String id) => id == 'jp-16' ? toyamaOp : '${id.substring(3).padLeft(13, '9')}-feed';
  static String row(String id) => id == 'jp-16' ? toyamaOpRow : 'op-$id';

  @override
  Future<CatalogueAnswer> fetchCatalogue({String? etag}) async {
    if (offline) throw Exception('offline');
    if (etag == '"c"') return (body: null, etag: etag);
    final json = catalogue();
    final base = (json['areas'] as List).first as Json;
    json['areas'] = [
      for (final e in ids.entries)
        {
          ...base,
          'id': e.key,
          'name': {'ja': e.value, 'en': e.key},
          'url': '/v1/public/areas/${e.key}/v1.json',
          'bytes': 250000,
          'operators': [
            {...(base['operators'] as List).first as Json, 'id': row(e.key), if (feedKeys) 'feedKey': key(e.key)},
          ],
        },
    ];
    return (body: jsonEncode(json), etag: '"c"');
  }

  @override
  Future<String> fetchAreaFile(String url) async {
    final id = url.split('/')[4];
    files.add(id);
    await gate?.future;
    if (offline) throw Exception('offline');
    final text = jsonEncode(areaFile());
    return text
        .replaceAll('"jp-16"', '"$id"')
        .replaceAll(toyamaOp, key(id))
        .replaceAll('"$toyamaOpRow"', '"${row(id)}"');
  }
}

class _Position implements PositionSource {
  _Position(this.at);
  LngLat? at;
  int asked = 0;
  @override
  bool get available => true;
  @override
  Future<bool> allowed() async => at != null;
  @override
  double? get lastAccuracy => 20;
  @override
  Future<LngLat?> current() async {
    asked++;
    return at;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTimeZones);

  final outlines = Prefectures.fromJson(
    (jsonDecode(File('assets/geo/prefectures.json').readAsStringSync()) as Map).cast(),
  );

  Areas make(_Source source, {MemoryAreaCache? cache}) => Areas(
    source: source,
    cache: cache ?? MemoryAreaCache(),
    parse: parseHere,
    prefectures: () async => outlines,
  );

  group('prefectures near a point', () {
    test('the one the rider is in comes first', () {
      const places = {
        'jp-01': LngLat(141.3509, 43.0687), // Sapporo
        'jp-13': LngLat(139.7006, 35.6896), // Shinjuku
        'jp-16': _toyama,
        'jp-26': _kyoto,
        'jp-27': LngLat(135.4959, 34.7025), // Osaka
        'jp-28': LngLat(135.1955, 34.6901), // Kobe
        'jp-34': LngLat(132.4757, 34.3978), // Hiroshima
        'jp-40': LngLat(130.4207, 33.5902), // Fukuoka
        'jp-47': LngLat(127.6792, 26.2124), // Naha
      };
      for (final e in places.entries) {
        expect(outlines.near(e.value).first, e.key);
      }
    });

    test('neighbours only close to the border; islands; nothing at sea or abroad', () {
      expect(outlines.near(const LngLat(135.1955, 34.6901)), ['jp-28']);
      // Amagasaki, by the river to Osaka.
      expect(outlines.near(const LngLat(135.4200, 34.7330)).toSet(), {'jp-28', 'jp-27'});
      // Ishigaki, Hachijojima.
      expect(outlines.near(const LngLat(124.1572, 24.3448)), ['jp-47']);
      expect(outlines.near(const LngLat(139.7853, 33.1097)), ['jp-13']);
      expect(outlines.near(const LngLat(150, 35)), isEmpty);
      expect(outlines.near(const LngLat(126.9780, 37.5665)), isEmpty);
    });
  });

  group('what is downloaded', () {
    test('a first start: the list only, no timetables', () async {
      final source = _Source();
      final areas = make(source);
      await areas.start();
      expect(source.files, isEmpty);
      expect(areas.needsChoice, isTrue);
      expect(areas.available, isTrue);
    });

    test('the prefecture the rider is in, and it is there again after a restart without network', () async {
      final source = _Source();
      final cache = MemoryAreaCache();
      final areas = make(source, cache: cache);
      await areas.start();
      // Kobe has no neighbour within reach.
      final near = await areas.chooseNear(const LngLat(135.1955, 34.6901));
      expect(near.map((a) => a.id), ['jp-28']);
      await areas.sync(force: true);
      expect(source.files, ['jp-28']);
      expect(areas.needsChoice, isFalse);

      final again = make(_Source()..offline = true, cache: cache);
      await again.start();
      expect(again.areas.map((a) => a.id), ['jp-28']);
      expect(again.chosen, {'jp-28'});
    });

    test('nothing near: nothing chosen', () async {
      final areas = make(_Source());
      await areas.start();
      expect(await areas.chooseNear(_kyoto), isEmpty);
      expect(areas.chosen, isEmpty);
    });

    test('an area with a followed stop is kept until it is neither followed nor chosen', () async {
      final source = _Source();
      final cache = MemoryAreaCache();
      final areas = make(source, cache: cache);
      await areas.start();
      areas.follow({_Source.row('jp-17')});
      await areas.sync(force: true);
      expect(source.files, ['jp-17']);
      expect(areas.followedKey, 'jp-17@v1');
      expect(areas.needsChoice, isTrue, reason: 'nothing chosen to search in');

      await areas.choose(['jp-17', 'jp-28']);
      expect(areas.followedKey, 'jp-17@v1', reason: 'the catalog does not need Hyogo');
      areas.follow({});
      await areas.sync(force: true);
      expect(areas.areas.map((a) => a.id), ['jp-17', 'jp-28']);
      await areas.unchoose('jp-17');
      expect(areas.areas.map((a) => a.id), ['jp-28']);
      expect(cache.files.keys, ['jp-28@v1']);
    });

    test('chosen while another download runs: both arrive', () async {
      final source = _Source()..gate = Completer<void>();
      final areas = make(source);
      await areas.start();
      final first = areas.choose(['jp-28']);
      await Future<void>.delayed(Duration.zero);
      final second = areas.choose(['jp-16']);
      source.gate!.complete();
      await Future.wait([first, second]);
      expect(areas.areas.map((a) => a.id), ['jp-16', 'jp-28']);
    });

    test('from an older version with everything on the phone: what is not used goes once follows are known', () async {
      final cache = MemoryAreaCache();
      final old = make(_Source(), cache: cache);
      await old.start();
      await old.choose(_Source.ids.keys);
      cache.kept = null;
      final source = _Source();
      final areas = make(source, cache: cache);
      await areas.start();
      expect(areas.areas, hasLength(3));
      areas.follow({_Source.key('jp-28')});
      await areas.sync(force: true);
      expect(areas.areas.map((a) => a.id), ['jp-28']);
      expect(source.files, isEmpty);
    });

    test('a link to a stop: by feed key, or looked for everywhere when the server names none', () async {
      final source = _Source();
      final areas = make(source);
      await areas.start();
      await areas.want(_Source.key('jp-17'));
      expect(source.files, ['jp-17']);

      final older = _Source(feedKeys: false);
      final all = make(older);
      await all.start();
      await all.want(_Source.key('jp-17'));
      expect(older.files, hasLength(3));
      all.follow({_Source.row('jp-17'), _Source.key('jp-17')});
      await all.sync(force: true);
      expect(all.areas.map((a) => a.id), ['jp-17']);
    });

    test('"delete my data" forgets the choice', () async {
      final cache = MemoryAreaCache();
      final areas = make(_Source(), cache: cache);
      await areas.start();
      await areas.choose(['jp-28']);
      await areas.clear();
      expect(areas.chosen, isEmpty);
      expect(cache.kept, isNull);
      expect(cache.files, isEmpty);
    });

    test('which operators the catalog needs', () {
      expect(
        importedOperators({
          'operators': [
            {'id': 'row-3', 'source': 'import'},
            {'id': 'office', 'source': null},
          ],
          'subscriptions': [
            {'operator_id': 'row-1', 'feed_key': 'k1'},
            {'operator_id': 'row-3', 'feed_key': null},
            {'operator_id': 'office', 'feed_key': null},
          ],
          'follow_notices': [
            {'operator_id': 'row-4', 'feed_key': 'k4'},
          ],
          'public_routes': [
            {'route_id': 'r', 'route_ref': null, 'operator_id': 'office'},
            {'route_id': null, 'route_ref': 'k2:x', 'operator_id': 'row-2'},
          ],
        }),
        {'row-1', 'k1', 'row-3', 'row-4', 'k4', 'row-2', 'k2'},
      );
    });
  });

  group('looking for a bus the first time', () {
    Future<void> open(WidgetTester tester, Areas areas, PositionSource position) async {
      await pumpApp(tester, api: FakeApi(), areas: areas, position: position);
      await tester.tap(find.byKey(const ValueKey('find-field')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('asks for the position, gets the timetables, opens the search', (tester) async {
      final source = _Source()..gate = Completer<void>();
      final position = _Position(const LngLat(135.1955, 34.6901));
      await open(tester, make(source), position);
      expect(position.asked, 1);
      expect(find.text('Getting the timetables of jp-28 (0.3 MB)…'), findsOneWidget);
      source.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(FindSearchScreen), findsOneWidget);
      expect(source.files, ['jp-28']);
      // Back is home, not the preparation.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(AreaSetupScreen), findsNothing);
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      expect(find.byType(FindSearchScreen), findsOneWidget);
      expect(position.asked, 1);
    });

    testWidgets('no position: the list; a tick downloads, then the search', (tester) async {
      final source = _Source();
      await open(tester, make(source), _Position(null));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your position is not known'), findsOneWidget);
      final go = find.byKey(const ValueKey('area-continue'));
      expect(tester.widget<FilledButton>(go).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('area-jp-17')));
      await tester.pumpAndSettle();
      expect(source.files, ['jp-17']);
      await tester.tap(go);
      await tester.pumpAndSettle();
      expect(find.byType(FindSearchScreen), findsOneWidget);
    });

    testWidgets('no timetables near the rider: said so, with the list', (tester) async {
      await open(tester, make(_Source()), _Position(_kyoto));
      await tester.pumpAndSettle();
      expect(find.textContaining('There are no timetables near you yet'), findsOneWidget);
    });

    testWidgets('the download fails: said so, and trying again works', (tester) async {
      final source = _Source()..gate = Completer<void>();
      await open(tester, make(source), _Position(const LngLat(135.1955, 34.6901)));
      source
        ..offline = true
        ..gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('area-failed')), findsOneWidget);
      source.offline = false;
      await tester.tap(find.byKey(const ValueKey('area-retry')));
      await tester.pumpAndSettle();
      expect(find.byType(FindSearchScreen), findsOneWidget);
    });
  });
}
