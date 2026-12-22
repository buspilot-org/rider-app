import 'dart:async';
import 'dart:typed_data';

import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/data/file_cache.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/platform/map_tile_cache.dart';
import 'package:buspilot_rider/src/platform/stop_map_store.dart';
import 'package:buspilot_rider/src/push/push_service.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_push.dart';
import 'fakes/fake_stop_maps.dart';
import 'fakes/harness.dart';

/// A phone-sized screen, so the whole alert settings form fits.
void phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(initTimeZones);

  testWidgets('no push registration before the user opts in, even if the OS allows', (tester) async {
    phoneSize(tester);
    final api = FakeApi(joined: true);
    final push = FakePush(osAllowed: true);
    // Before the 07:30 trip: the whole stop list (no compact list).
    await pumpApp(tester, api: api, push: push, now: DateTime.utc(2026, 11, 22, 22, 0));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(push.tokenCalls, 0);
    expect(api.calls.where((c) => c.startsWith('pushToken')), isEmpty);

    // Follow a stop: explanation first, then the OS prompt, then the token.
    await tester.tap(find.text('Morning route A'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('stop-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-alert')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('Get alerts for this stop?'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();
    expect(push.permissionRequests, 1);
    expect(api.calls, contains('pushToken:fid-123'));
  });

  testWidgets('"Not now" stores nothing', (tester) async {
    phoneSize(tester);
    final api = FakeApi(joined: true);
    final push = FakePush(osAllowed: false);
    final state = await pumpApp(tester, api: api, push: push, now: DateTime.utc(2026, 11, 22, 22, 0));
    await tester.tap(find.text('Morning route A'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('stop-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-alert')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(push.permissionRequests, 0);
    expect(state.store.pushOptedIn, isFalse);
    expect(api.calls.where((c) => c.startsWith('pushToken')), isEmpty);
  });

  AppState plainState(
    FakeApi api,
    LocalStore store, {
    PushService? push,
    MapTileCache? mapTiles,
    FileCache? files,
    StopMapStore? stopMaps,
  }) => AppState(
    api: api,
    store: store,
    clock: () => mondayMorning,
    phoneLanguage: () => 'en',
    push: push ?? const NoPushService(),
    mapTiles: mapTiles ?? const NoMapTileCache(),
    files: files,
    stopMapStore: stopMaps ?? const NoStopMapStore(),
  );

  test('a full load keeps the map around each followed stop (#145)', () async {
    final api = FakeApi(joined: true)..stopLocations['s4'] = const LngLat(135.1, 34.6);
    api.subscriptions.add({
      'id': 'sub-4', 'operator_id': opId, 'pattern_id': patternId, 'stop_sequence': 4,
      'trigger': 'minutes', 'trigger_value': 5, 'notify_passed': false, 'muted_until': null,
    });
    final maps = FakeStopMapStore();
    final state = plainState(api, await freshStore(), stopMaps: maps);
    await state.refresh();
    await pumpEventQueue();
    expect(maps.downloads, [
      's4@${state.maps.styleFor(Brightness.light, 'en')}',
      's4@${state.maps.styleFor(Brightness.dark, 'en')}',
    ]);
    // A live update reads no places and downloads nothing.
    maps.downloads.clear();
    api.calls.clear();
    await state.refreshLive();
    await pumpEventQueue();
    expect(maps.downloads, isEmpty);
    expect(api.calls.where((c) => c.startsWith('mapData')), isEmpty);
  });

  test('delete my data during a stop map download keeps nothing (#145)', () async {
    final api = FakeApi(joined: true)..stopLocations['s4'] = const LngLat(135.1, 34.6);
    api.subscriptions.add({
      'id': 'sub-4', 'operator_id': opId, 'pattern_id': patternId, 'stop_sequence': 4,
      'trigger': 'minutes', 'trigger_value': 5, 'notify_passed': false, 'muted_until': null,
    });
    final maps = FakeStopMapStore()..gate = Completer<void>();
    final state = plainState(api, await freshStore(), stopMaps: maps);
    await state.refresh();
    await pumpEventQueue();
    expect(maps.downloads, hasLength(1));
    await state.eraseMyData();
    maps.gate!.complete();
    await pumpEventQueue();
    // The running download ended and was removed; the dark one never began.
    expect(maps.downloads, hasLength(1));
    expect(maps.kept, isEmpty);
  });

  test('unfollowing a stop removes its kept map at the next full load (#145)', () async {
    final api = FakeApi(joined: true);
    final maps = FakeStopMapStore();
    final kept = maps.add('s4', 'https://example.org/old.json', DateTime.utc(2026, 12, 1));
    final state = plainState(api, await freshStore(), stopMaps: maps);
    await state.refresh();
    await pumpEventQueue();
    expect(maps.deleted, [kept.id]);
  });

  test('a refresh requested during another one runs again afterwards', () async {
    final api = FakeApi(joined: true);
    final state = plainState(api, await freshStore());
    api.catalogGate = Completer<void>();
    final first = state.refresh();
    // A stop followed meanwhile.
    api.subscriptions.add({
      'id': 'sub-4', 'operator_id': opId, 'pattern_id': patternId, 'stop_sequence': 4,
      'trigger': 'minutes', 'trigger_value': 5, 'notify_passed': false, 'muted_until': null,
    });
    final second = state.refresh();
    api.catalogGate!.complete();
    await Future.wait([first, second]);
    expect(api.catalogCalls, 2);
    expect(state.catalog.subscriptions.map((s) => s.stopId), ['s4']);
  });

  test('delete my data during a refresh does not bring data back', () async {
    final api = FakeApi(joined: true);
    final push = FakePush();
    final state = plainState(api, await freshStore(), push: push);
    api.catalogGate = Completer<void>();
    final r = state.refresh();
    final d = state.deleteMyData();
    api.catalogGate!.complete();
    await Future.wait([r, d]);
    expect(state.catalog.routes, isEmpty);
    expect(state.fetchedAt, isNull);
    expect(state.store.readCache(), isNull);
    expect(push.unregisters, 1);
  });

  test('delete my data clears the map tiles (#162)', () async {
    final tiles = _FakeTiles();
    final state = plainState(FakeApi(joined: true), await freshStore(), mapTiles: tiles);
    await state.refresh();
    await state.eraseMyData();
    expect(tiles.clears, 1);
  });

  test('delete my data clears the kept images and route lines (#145)', () async {
    final files = MemoryFileCache();
    await files.write('image:x', CachedFile(Uint8List.fromList([1])));
    final state = plainState(FakeApi(joined: true), await freshStore(), files: files);
    await state.refresh();
    await state.eraseMyData();
    expect(files.files, isEmpty);
  });

  test('a failure clearing the map tiles is only logged (#162)', () async {
    final logged = <String>[];
    final saved = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => logged.add(m ?? '');
    addTearDown(() => debugPrint = saved);
    final api = FakeApi(joined: true);
    final push = FakePush();
    final tiles = _FakeTiles()..fail = true;
    final state = plainState(api, await freshStore(), push: push, mapTiles: tiles);
    await state.refresh();
    await state.deleteMyData();
    expect(tiles.clears, 1);
    expect(logged, contains(startsWith('Delete my data: clearing the map tiles failed')));
    // The failure stays inside its step: the delete ends without an error
    // and the app is at the language screen. (The tile step runs last, so
    // the steps before it ran anyway.)
    expect(api.calls, contains('deleteMyDevice'));
    expect(push.unregisters, 1);
    expect(state.store.readCache(), isNull);
    expect(state.startup, StartupState.chooseLanguage);
  });

  test('no refresh between erasing my data and the language screen (#59)', () async {
    final api = FakeApi(joined: true);
    final state = plainState(api, await freshStore(), push: FakePush());
    await state.refresh();
    await state.eraseMyData();
    // Settings is going back: home is still shown, signed out.
    expect(state.startup, isNot(StartupState.chooseLanguage));
    expect(state.isReady, isFalse);
    final before = api.catalogCalls;
    await state.refresh();
    expect(api.catalogCalls, before);
    state.showLanguageScreenAfterDelete();
    expect(state.startup, StartupState.chooseLanguage);
    expect(state.catalog.routes, isEmpty);
    // Refreshes again from here on (after onboarding).
    await state.refresh();
    expect(api.catalogCalls, before + 1);
  });

  testWidgets('the same invite link opens the join screen again later', (tester) async {
    final api = FakeApi(joined: true);
    final links = StreamController<Uri>();
    await pumpApp(tester, api: api, links: links.stream);
    final link = Uri.parse('https://buspilot.org/join/DEMO-KOBE-2026');
    links.add(link);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('join-button')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('join-button')), findsNothing);

    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
    links.add(link);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('join-button')), findsOneWidget);
    await links.close();
  });

  test('visibleCatalog keeps the operator and calendar of a followed public route', () {
    final raw = demoCatalog(member: false, subscriptions: [
      {'id': 's', 'operator_id': opId, 'pattern_id': patternId, 'stop_sequence': 1},
    ]);
    final c = Catalog(visibleCatalog(raw));
    expect(c.routes.map((r) => r.id), [routeId]);
    expect(c.operators.map((o) => o.id), [opId]);
    expect(c.calendars.map((x) => x.id), [calendarId]);
    // Posts are filtered by RLS on the server (general posts for members
    // only), not here.
    final withPost = demoCatalog(member: false, subscriptions: [
      {'id': 's', 'operator_id': opId, 'pattern_id': patternId, 'stop_sequence': 1},
    ])..['posts'] = [
        {'id': 'r1', 'operator_id': opId, 'route_id': routeId, 'published_at': '2026-11-23T00:00:00Z'},
      ];
    expect(Catalog(visibleCatalog(withPost)).posts.map((p) => p.id), ['r1']);

    final none = Catalog(visibleCatalog(demoCatalog(member: false)));
    expect(none.routes, isEmpty);
    expect(none.calendars, isEmpty);
  });

  testWidgets('a stored language that is no longer offered (German) follows the phone', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('ja');
    tester.platformDispatcher.localesTestValue = const [Locale('ja')];
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final state = await pumpApp(tester, api: FakeApi(), language: 'de', phoneLanguage: 'ja');
    expect(supportedLanguages, ['ja', 'en']);
    expect(state.preferences.chosenLanguage, isNull);
    expect(state.language, 'ja');
    // The UI follows the phone too: the Japanese app bar name.
    expect(find.text('バスパイロット'), findsWidgets);
  });
}

class _FakeTiles implements MapTileCache {
  int clears = 0;
  bool fail = false;

  @override
  Future<void> clear() async {
    clears++;
    if (fail) throw Exception('no database');
  }
}
