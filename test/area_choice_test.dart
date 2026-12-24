// Only the timetables the rider uses are downloaded (rider-app#144): those
// of the prefecture they are in or picked, and those of the stops they
// follow.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:buspilot_rider/src/area/area_catalog.dart';
import 'package:buspilot_rider/src/area/area_nearby.dart';
import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/area/prefectures.dart';
import 'package:buspilot_rider/src/data/ewkb.dart' show LngLat;
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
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
  _Source({this.feedKeys = true, this.version = 'v1'});

  final String version;

  /// Files that do not arrive.
  final failing = <String>{};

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
    if (etag == '"c$version"') return (body: null, etag: etag);
    final json = catalogue();
    final base = (json['areas'] as List).first as Json;
    json['areas'] = [
      for (final e in ids.entries)
        {
          ...base,
          'id': e.key,
          'name': {'ja': e.value, 'en': e.key},
          'version': version,
          'url': '/v1/public/areas/${e.key}/$version.json',
          'bytes': 250000,
          'operators': [
            {...(base['operators'] as List).first as Json, 'id': row(e.key), if (feedKeys) 'feedKey': key(e.key)},
          ],
        },
    ];
    return (body: jsonEncode(json), etag: '"c$version"');
  }

  @override
  Future<Uint8List> fetchAreaFile(String url) async {
    final id = url.split('/')[4];
    files.add(id);
    await gate?.future;
    if (offline || failing.contains(id)) throw Exception('offline');
    final text = jsonEncode(areaFile());
    return utf8.encode(
      text
          .replaceAll('"jp-16"', '"$id"')
          .replaceAll(toyamaOp, key(id))
          .replaceAll('"$toyamaOpRow"', '"${row(id)}"'),
    );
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

  Areas make(_Source source, {MemoryAreaCache? cache, AreaCache? files}) => Areas(
    source: source,
    cache: files ?? cache ?? MemoryAreaCache(),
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
        'jp-46': LngLat(129.4937, 28.3772), // Amami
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
      // Yoron is Kagoshima, though next to Okinawa; Iheya is Okinawa.
      expect(outlines.near(const LngLat(128.4300, 27.0450)), ['jp-46']);
      expect(outlines.near(const LngLat(127.9700, 27.0400)), ['jp-47']);
      // Kitayama, a village of Wakayama inside Nara and Mie.
      expect(outlines.near(const LngLat(135.9700, 33.9300)), contains('jp-30'));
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
      // A catalog that loaded meanwhile does not know it yet: it stays.
      areas.follow({_Source.row('jp-28')});
      await areas.sync(force: true);
      expect(areas.areas.map((a) => a.id), ['jp-17', 'jp-28']);
      areas.release(_Source.key('jp-17'));
      await areas.sync(force: true);
      expect(areas.areas.map((a) => a.id), ['jp-28']);

      // Before the start has read what is stored.
      final early = make(_Source());
      unawaited(early.start());
      await early.want(_Source.key('jp-17'));
      expect(early.areas.map((a) => a.id), ['jp-17']);
      // And after "delete my data".
      await early.clear();
      await early.want(_Source.key('jp-28'));
      expect(early.areas.map((a) => a.id), ['jp-28']);

      final older = _Source(feedKeys: false);
      final all = make(older);
      await all.start();
      all.follow({});
      await all.want(_Source.key('jp-17'));
      // Not further than where it is.
      expect(older.files, ['jp-16', 'jp-17']);
      expect(all.areas.map((a) => a.id), ['jp-17']);
      await all.want(_Source.key('jp-17'));
      expect(older.files, hasLength(2));
      all.follow({_Source.row('jp-17'), _Source.key('jp-17')});
      await all.sync(force: true);
      expect(all.areas.map((a) => a.id), ['jp-17']);
    });

    test('not everything could be read: no timetable goes', () async {
      final areas = make(_Source());
      await areas.start();
      areas.follow({_Source.row('jp-17'), _Source.row('jp-28')});
      await areas.sync(force: true);
      areas.follow({_Source.row('jp-28')}, partial: true);
      await areas.sync(force: true);
      expect(areas.areas.map((a) => a.id), ['jp-17', 'jp-28']);
    });

    test('an area taken off the list is not chosen again by the position alone', () async {
      final cache = MemoryAreaCache();
      final areas = make(_Source(), cache: cache);
      await areas.start();
      const kobe = LngLat(135.1955, 34.6901);
      await areas.chooseNear(kobe);
      await areas.sync(force: true);
      await areas.unchoose('jp-28');
      expect(await areas.chooseNear(kobe), isEmpty);
      final again = make(_Source(), cache: cache);
      await again.start();
      expect(await again.chooseNear(kobe), isEmpty);
      expect(again.chosen, isEmpty);
      expect((await again.chooseNear(kobe, again: true)).map((a) => a.id), ['jp-28']);
      expect(again.chosen, {'jp-28'});
    });

    test('one update fails: after an offline restart every area is still there', () async {
      final cache = MemoryAreaCache();
      final areas = make(_Source(), cache: cache);
      await areas.start();
      await areas.choose(['jp-16', 'jp-17']);

      // Toyama has a new version, Ishikawa's does not arrive; and Hyogo is
      // picked meanwhile.
      final next = _Source(version: 'v2')..failing.add('jp-17');
      final updated = make(next, cache: cache);
      await updated.start();
      await updated.sync(force: true);
      await updated.choose(['jp-28']);
      expect(updated.checkFailed, isTrue);
      expect([for (final a in updated.areas) '${a.id}@${a.version}'], ['jp-16@v2', 'jp-17@v1', 'jp-28@v2']);

      final offline = make(_Source()..offline = true, cache: cache);
      await offline.start();
      expect([for (final a in offline.areas) '${a.id}@${a.version}'], ['jp-16@v2', 'jp-17@v1', 'jp-28@v2']);

      next.failing.clear();
      final better = make(next, cache: cache);
      await better.start();
      expect([for (final a in better.areas) a.version], ['v2', 'v2', 'v2']);
    });

    test('many choices at once: the file stays whole', () async {
      final dir = Directory.systemTemp.createTempSync('areas');
      addTearDown(() => dir.deleteSync(recursive: true));
      final cache = FileAreaCache(() async => dir);
      final areas = make(_Source(), files: cache);
      await areas.start();
      await Future.wait([
        for (var i = 0; i < 10; i++) ...[
          areas.choose(['jp-28']),
          areas.unchoose('jp-28'),
          areas.choose(['jp-17']),
        ],
      ]);
      expect((jsonDecode((await cache.readKept())!) as Map)['chosen'], ['jp-17']);
      final again = make(_Source()..offline = true, files: cache);
      await again.start();
      expect(again.areas.map((a) => a.id), ['jp-17']);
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
    Future<void> open(WidgetTester tester, Areas areas, PositionSource position, {FakeApi? api}) async {
      await pumpApp(tester, api: api ?? FakeApi(), areas: areas, position: position);
      // What the start still downloads ends outside the test's clock.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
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

    testWidgets('back while it downloads: home stays, the search does not open', (tester) async {
      final source = _Source()..gate = Completer<void>();
      await open(tester, make(source), _Position(const LngLat(135.1955, 34.6901)));
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 50));
      source.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(FindSearchScreen), findsNothing);
      expect(find.byKey(const ValueKey('find-field')), findsOneWidget);
    });

    testWidgets('something else on top when the download is done: it stays, the search comes after it', (tester) async {
      final source = _Source()..gate = Completer<void>();
      await open(tester, make(source), _Position(const LngLat(135.1955, 34.6901)));
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(nav.push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('an alert')))));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      source.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('an alert'), findsOneWidget);
      nav.pop();
      await tester.pumpAndSettle();
      expect(find.byType(FindSearchScreen), findsOneWidget);
    });

    testWidgets('already on the phone for a followed stop: enough to go on without a position', (tester) async {
      final areas = make(_Source());
      final api = FakeApi();
      api.subscriptions.add({'id': 'x', 'operator_id': toyamaOpRow, 'kind': 'stop', 'stop_id': 'stop-nishicho'});
      await open(tester, areas, _Position(null), api: api);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('area-continue')));
      await tester.pumpAndSettle();
      expect(find.byType(FindSearchScreen), findsOneWidget);
      expect(areas.chosen, {'jp-16'});
    });

    testWidgets('the download did not finish last time: it goes on without asking for the position', (tester) async {
      final cache = MemoryAreaCache()..kept = jsonEncode({'chosen': ['jp-28'], 'operators': null});
      final source = _Source()..failing.add('jp-28');
      final position = _Position(const LngLat(135.1955, 34.6901));
      final areas = make(source, cache: cache);
      await pumpApp(tester, api: FakeApi(), areas: areas, position: position);
      // The start's own download ends outside the test's clock.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      source.failing.clear();
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      expect(find.byType(FindSearchScreen), findsOneWidget);
      expect(position.asked, 0);
      expect(source.files, contains('jp-28'));
    });

    testWidgets('the prefecture chosen before has no timetables any more: looked for anew', (tester) async {
      final cache = MemoryAreaCache()..kept = jsonEncode({'chosen': ['jp-05'], 'operators': null});
      await open(tester, make(_Source(), cache: cache), _Position(null));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your position is not known'), findsOneWidget);
    });

    testWidgets('a failed download in the list can be tried again there', (tester) async {
      final source = _Source()..failing.add('jp-17');
      await open(tester, make(source), _Position(null));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('area-jp-17')));
      await tester.pumpAndSettle();
      source.failing.clear();
      await tester.tap(find.byKey(const ValueKey('area-list-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('area-list-retry')), findsNothing);
      expect(find.textContaining('On this phone'), findsOneWidget);
    });
  });

  test('another followed area: the catalog is read once, not twice', () async {
    final api = FakeApi();
    final areas = make(_Source());
    final state = AppState(
      api: api,
      store: await freshStore(),
      areas: areas,
      clock: () => mondayMorning,
      phoneLanguage: () => 'en',
    );
    await state.start();
    await areas.start();
    await areas.choose(['jp-16']);
    await state.refresh();
    int loads() => api.calls.where((c) => c == 'catalog').length;
    final before = loads();
    expect(before, greaterThan(0));
    api.subscriptions.add({'id': 'x', 'operator_id': toyamaOpRow, 'kind': 'stop', 'stop_id': 'stop-nishicho'});
    await state.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(areas.followedKey, 'jp-16@v1');
    expect(loads() - before, 1);
    state.dispose();
  });

  test('a timetable that came during a load that failed: read at the next poll', () async {
    final api = FakeApi();
    final areas = make(_Source());
    final state = AppState(
      api: api,
      store: await freshStore(),
      areas: areas,
      clock: () => mondayMorning,
      phoneLanguage: () => 'en',
    );
    await state.start();
    await areas.start();
    await state.refresh();
    int loads() => api.calls.where((c) => c == 'catalog').length;
    api.catalogGate = Completer<void>();
    final failing = state.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    areas.follow({toyamaOpRow});
    await areas.sync(force: true);
    expect(areas.followedKey, 'jp-16@v1');
    api.offline = true;
    api.catalogGate!.complete();
    await failing;
    api
      ..offline = false
      ..catalogGate = null;
    final before = loads();
    await state.poll();
    expect(loads() - before, 1);
    // The follow is not on the server here: that load settles it.
    await state.poll();
    expect(loads() - before, lessThanOrEqualTo(2));
    state.dispose();
  });
}
