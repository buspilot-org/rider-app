// The area files only for signed-in clients (rider-app#199), next to the
// public ones, with a made-up operator.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:buspilot_rider/src/area/area_catalog.dart';
import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/area/area_merge.dart';
import 'package:buspilot_rider/src/area/area_nearby.dart';
import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/area/area_transfers.dart';
import 'package:buspilot_rider/src/area/area_trips.dart';
import 'package:buspilot_rider/src/area/member_area_source.dart';
import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/ewkb.dart' show LngLat;
import 'package:buspilot_rider/src/data/file_cache.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart' show Json;
import 'package:buspilot_rider/src/platform/app_folder.dart';
import 'package:buspilot_rider/src/state/state_cache.dart';
import 'package:buspilot_rider/src/ui/find/area_choice.dart';
import 'package:buspilot_rider/src/ui/find/find_search_screen.dart';
import 'package:buspilot_rider/src/ui/find/ride_results_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_area_engine.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// 2026-11-23 (Monday) hh:mm in Toyama.
DateTime toyama(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

List<String> _ops(Areas a) => [for (final x in a.areas) for (final o in x.operators) o.id];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTimeZones);

  group('one area from two files', () {
    AreaData pub() => AreaData.fromJson(areaFile(), version: 'v1');
    AreaData mem() => AreaData.fromJson(memberAreaFile(), version: 'm1');

    test('each row keeps its own operator, stops, calendar and pole group', () {
      final a = pub(), b = mem(), m = mergeAreas(a, b);
      expect(m.version, 'v1+m1');
      expect([for (final o in m.operators) o.id], [toyamaOp, memberOp]);
      expect(m.trips.length, a.trips.length + b.trips.length);
      for (final (file, firstTrip) in [(a, 0), (b, a.trips.length)]) {
        for (final (i, t) in file.trips.indexed) {
          final n = m.trips[firstTrip + i];
          final p = file.patterns[t.pattern], q = m.patterns[n.pattern];
          expect(n.id, t.id);
          expect(m.routeOf(q).id, file.routeOf(p).id);
          expect(m.operatorOfRoute(m.routeOf(q)).id, file.operators.single.id);
          expect([for (final s in q.stops) m.stops[s].id], [for (final s in p.stops) file.stops[s].id]);
          expect(m.calendars[n.calendar].weekdays, file.calendars[t.calendar].weekdays);
        }
      }
      // Pole groups of the two files never mix, and the search keys follow.
      for (final poles in m.groups.values) {
        expect({for (final s in poles) m.stops[s].op}, hasLength(1));
      }
      expect(m.groups.length, a.groups.length + b.groups.length);
      expect(m.stopKeys, [...a.stopKeys, ...b.stopKeys]);
    });

    test('the lookups are those of a file with the same rows', () {
      for (final (dropA, dropB) in [(<int>{}, <int>{}), ({0}, <int>{}), (<int>{}, {0})]) {
        final m = mergeAreas(pub(), mem(), dropA: dropA, dropB: dropB);
        final plain = AreaData(
          id: m.id,
          name: m.name,
          version: m.version,
          credit: m.credit,
          operators: m.operators,
          routes: m.routes,
          stops: m.stops,
          patterns: m.patterns.toList(),
          calendars: m.calendars,
          trips: m.trips.toList(),
        );
        expect(m.trips, isNotEmpty);
        expect(m.visits, plain.visits);
        expect(m.tripsOf, plain.tripsOf);
        expect(m.groups, plain.groups);
        expect(m.visits[m.stops.length], isNull);
        expect(m.tripsOf[-1], isNull);
        final index = AreaIndex([m]);
        for (final t in m.trips) {
          expect(index.routeOfTrip(t.id), m.routeOf(m.patterns[t.pattern]).id);
        }
        expect(index.routeOfTrip('unknown'), isNull);
      }
    });

    test('a row is moved once and kept, and a trip is found by its id', () {
      final m = mergeAreas(pub(), mem());
      expect(m.indexOfTrip(m.trips.last.id), m.trips.length - 1);
      expect(m.indexOfTrip(m.trips.first.id), 0);
      expect(m.trips.last, same(m.trips.last));
      expect(m.patterns.last, same(m.patterns.last));
      expect(m.visits[m.stops.length - 1], same(m.visits[m.stops.length - 1]));
      expect(m.tripsOf[m.patterns.length - 1], same(m.tripsOf[m.patterns.length - 1]));
    });

    test('a trip id in two areas: the later area counts', () {
      final a = pub(), other = areaFile();
      for (final r in other['routes'] as List) {
        (r as Map)['ref'] = 'other-${r['ref']}';
      }
      final b = AreaData.fromJson(other, version: 'v2');
      final trip = a.trips.first.id;
      expect(AreaIndex([a, b]).routeOfTrip(trip), startsWith('other-'));
      expect(AreaIndex([b, a]).routeOfTrip(trip), isNot(startsWith('other-')));
    });

    test('an operator left out goes with all its rows', () {
      final a = pub(), m = mergeAreas(a, mem(), dropB: {0});
      expect([for (final o in m.operators) o.id], [toyamaOp]);
      expect(m.stops.length, a.stops.length);
      expect(m.routes.length, a.routes.length);
      expect(m.patterns.length, a.patterns.length);
      expect(m.trips.length, a.trips.length);
    });

    test('a file that names its source once: each operator keeps the right one', () {
      final old = memberAreaFile();
      (((old['operators'] as List).single as Map)['attribution'] as Map).remove('provider');
      final m = mergeAreas(pub(), AreaData.fromJson(old, version: 'm1'));
      expect(m.operators.last.attribution.provider!.isOdpt, isTrue);
      expect(m.operators.last.attribution.licenceId, 'ODPT Basic License');
      expect(m.operators.first.attribution.provider!.isOdpt, isFalse);
    });
  });

  group('both catalogues', () {
    test('the same area in both: one area to search, near and to change in; files apart', () async {
      final engine = FakeAreaEngine();
      final cache = MemoryAreaCache(), memberCache = MemoryAreaCache();
      final areas = engine.areas(cache: cache, memberCache: memberCache);
      await areas.start();

      expect(areas.areas, hasLength(1));
      expect(_ops(areas), [toyamaOp, memberOp]);
      expect(areas.catalogue!.areas.single.operators, hasLength(2));
      expect(areas.catalogue!.areas.single.bytes, 200000);
      expect(cache.files.keys, ['jp-16@v1']);
      expect(memberCache.files.keys, ['jp-16@m1']);
      expect(memberCache.kept, isNull);
      expect(utf8.decode(cache.files.values.single), isNot(contains(memberOp)));

      // Search: 富山駅前 is one stop of both operators.
      final eki = areas.index.search('富山駅前').single;
      expect([for (final o in eki.operators) o.id], [toyamaOp, memberOp]);
      final mihondai = areas.index.search('みほん台').single;
      // A change from the public file's bus to the other's.
      final change = oneChangeRides(areas.index.search('西町').first, mihondai, toyama(10, 0));
      expect(change.any((t) => t.first.run.operator.id == toyamaOp && t.second.run.operator.id == memberOp), isTrue);
      expect(areas.refIndex.routes, contains(memberRef('route-west')));
      expect(
        nearestStops(areas.areas, const LngLat(137.2200, 36.6930)).map((n) => n.stop.name.ja),
        contains('みほん台'),
      );

      // The same objects again while nothing changes.
      final before = areas.areas, index = areas.index;
      areas.notifyListeners();
      expect(identical(areas.areas, before) && identical(areas.index, index), isTrue);
      await areas.sync(force: true);
      expect(identical(areas.index, index), isTrue);
      expect(engine.requests.where((r) => r.endsWith('.json')), hasLength(2));
    });

    test('an area only for signed-in clients can be picked; nothing else is downloaded', () async {
      final engine = FakeAreaEngine(member: {'m1': memberAreaFile(area: 'jp-13'), 'm2': memberAreaFile(version: 'm2', area: 'jp-14')});
      final areas = engine.areas();
      await areas.start();
      expect([for (final a in areas.catalogue!.areas) a.id], ['jp-13', 'jp-14', 'jp-16']);
      expect([for (final a in areas.areas) a.id], ['jp-16']);
      expect(engine.memberRequests, ['/v1/member/areas']);
      await areas.choose(['jp-13']);
      expect([for (final a in areas.areas) a.id], ['jp-13', 'jp-16']);
      expect(engine.memberRequests.where((r) => r.endsWith('.json')), ['/v1/member/areas/jp-13/m1.json']);
      areas.follow(const {});
      await areas.unchoose('jp-13');
      expect([for (final a in areas.areas) a.id], ['jp-16']);
    });

    test('following an operator keeps only the file it is in', () async {
      final engine = FakeAreaEngine();
      final cache = MemoryAreaCache(), memberCache = MemoryAreaCache();
      final areas = engine.areas(cache: cache, memberCache: memberCache, chosen: null);
      await areas.start();
      areas.follow({memberOp});
      await pumpEventQueue();
      expect(_ops(areas), [memberOp]);
      expect(cache.files, isEmpty);
      expect(memberCache.files, hasLength(1));
      expect(areas.isFollowed(areas.catalogue!.areas.single), isTrue);
      expect(areas.followedKey, 'jp-16@m1');
    });

    test('an operator moves from the public catalogue to the other, and back', () async {
      final engine = FakeAreaEngine();
      final both = areaFile();
      final example = (memberAreaFile()['operators'] as List).single as Json;
      (both['operators'] as List).add(example);
      engine.public = {'v1': both};
      engine.member = {};
      final areas = engine.areas();
      await areas.start();
      expect(_ops(areas), [toyamaOp, memberOp]);

      engine.public = {'v2': areaFile()};
      engine.member = {'m1': memberAreaFile()};
      await areas.sync(force: true);
      expect(_ops(areas), [toyamaOp, memberOp]);
      expect(areas.area('jp-16')!.operators.last.attribution.licenceId, 'ODPT Basic License');

      engine.public = {'v1': both};
      engine.member = {};
      await areas.sync(force: true);
      expect(_ops(areas), [toyamaOp, memberOp]);
      expect(areas.area('jp-16')!.version, 'v1');
    });

    test('while one file is late, an operator in both counts once, where it is named now', () async {
      final engine = FakeAreaEngine();
      final both = areaFile();
      (both['operators'] as List).add((memberAreaFile()['operators'] as List).single);
      engine
        ..public = {'v1': both}
        ..member = {};
      final areas = engine.areas();
      await areas.start();
      // Moved; the new public file does not arrive (404).
      final next = catalogueOf({'v2': areaFile()}, '/v1/public/areas');
      final late = _LatePublic(engine, next);
      final moved = Areas(
        source: late,
        cache: MemoryAreaCache()..kept = '{"chosen":["jp-16"],"operators":null}',
        memberSource: MemberAreaSource(baseUrl: FakeAreaEngine.base, token: engine.accessToken, client: engine.client),
        parse: parseHere,
      );
      await moved.start();
      expect(_ops(moved), [toyamaOp, memberOp]);
      late.moved = true;
      engine.member = {'m1': memberAreaFile()};
      await moved.sync(force: true);
      expect(_ops(moved), [toyamaOp, memberOp]);
      expect(moved.area('jp-16')!.version, 'v1+m1');
      expect(moved.area('jp-16')!.trips.where((t) => t.id == memberRef('trip-west-0')), hasLength(1));
      expect(moved.area('jp-16')!.operators.last.attribution.licenceId, 'ODPT Basic License');
    });

    test('gone from both catalogues: gone from the app and the phone', () async {
      final engine = FakeAreaEngine();
      final memberCache = MemoryAreaCache();
      final areas = engine.areas(memberCache: memberCache);
      await areas.start();
      engine.member = {};
      await areas.sync(force: true);
      expect(_ops(areas), [toyamaOp]);
      expect(memberCache.files, isEmpty);
      expect(areas.index.search('みほん台'), isEmpty);
    });
  });

  group('when it does not work', () {
    test('no session: refreshed once, then only the public files, no message', () async {
      final engine = FakeAreaEngine()
        ..token = null
        ..refreshed = null;
      final areas = engine.areas();
      await areas.start();
      expect(engine.refreshes, 1);
      expect(engine.memberRequests, isEmpty);
      expect(_ops(areas), [toyamaOp]);
      expect(areas.checkFailed, isFalse);
      expect(areas.incomplete, isTrue);

      // Signed in a moment later (first start): asked at once.
      engine.token = 'good';
      await areas.signedIn();
      expect(_ops(areas), [toyamaOp, memberOp]);
      expect(areas.incomplete, isFalse);
      final asked = engine.requests.length;
      await areas.signedIn();
      expect(engine.requests, hasLength(asked), reason: 'nothing to ask again');
    });

    test('401: a refreshed token and once more; refused again: the copies stay', () async {
      final engine = FakeAreaEngine()..token = 'expired';
      final memberCache = MemoryAreaCache();
      final areas = engine.areas(memberCache: memberCache);
      await areas.start();
      expect(engine.refreshes, 1);
      expect(_ops(areas), [toyamaOp, memberOp]);

      engine
        ..token = 'expired'
        ..refreshed = 'expired'
        ..member = {'m2': memberAreaFile(version: 'm2')}
        ..requests.clear();
      await areas.sync(force: true);
      expect(engine.memberRequests, ['/v1/member/areas', '/v1/member/areas']);
      expect(_ops(areas), [toyamaOp, memberOp]);
      expect(memberCache.files.keys, ['jp-16@m1']);
      expect(areas.checkFailed, isFalse);
    });

    test('404, an engine without the endpoint: as if empty', () async {
      final engine = FakeAreaEngine()..memberStatus = 404;
      final areas = engine.areas();
      await areas.start();
      expect(_ops(areas), [toyamaOp]);
      expect(areas.checkFailed || areas.incomplete, isFalse);
    });

    for (final status in [429, 503]) {
      testWidgets('$status: waits Retry-After, no message, then asks by itself', (tester) async {
        var now = toyama(10, 0);
        final engine = FakeAreaEngine()
          ..memberStatus = status
          ..retryAfter = '20';
        final areas = engine.areas(clock: () => now);
        await areas.start();
        expect(engine.memberRequests, hasLength(1));
        expect(_ops(areas), [toyamaOp]);
        expect(areas.checkFailed, isFalse);
        // Nothing before the time is over, whoever asks.
        now = now.add(const Duration(seconds: 19));
        await areas.sync(force: true);
        await tester.pump(const Duration(seconds: 19));
        expect(engine.memberRequests, hasLength(1));

        engine.memberStatus = null;
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(_ops(areas), [toyamaOp, memberOp]);
        areas.dispose();
      });
    }

    testWidgets('busy for long: a few tries further and further apart, then none by itself', (tester) async {
      var now = toyama(10, 0);
      final engine = FakeAreaEngine()
        ..memberStatus = 503
        ..retryAfter = '1'
        ..busyFiles = true
        ..member = {'m1': memberAreaFile(area: 'jp-13')};
      final areas = engine.areas(chosen: const ['jp-13'], clock: () => now);
      await areas.start();
      expect(areas.checkFailed, isFalse, reason: 'still waiting');
      for (var i = 0; i < 300; i++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(engine.memberRequests.where((r) => r == '/v1/member/areas'), hasLength(5));
      // Now the rider has nothing of an area they picked: said, with "try again".
      expect(areas.checkFailed, isTrue);
      areas.dispose();
    });

    test('offline: starts with the stored copies of both', () async {
      final engine = FakeAreaEngine();
      final cache = MemoryAreaCache(), memberCache = MemoryAreaCache();
      await engine.areas(cache: cache, memberCache: memberCache).start();
      engine.offline = true;
      final again = engine.areas(cache: cache, memberCache: memberCache);
      final started = again.start();
      await again.stored;
      expect(_ops(again), [toyamaOp, memberOp]);
      await started;
      expect(_ops(again), [toyamaOp, memberOp]);
      expect(again.checkFailed, isTrue, reason: 'the public check, as before');
      expect(memberCache.files, hasLength(1));
    });
  });

  group('after the first review', () {
    testWidgets('a kept area changes while the server is busy: no request before the time', (tester) async {
      var now = toyama(10, 0);
      final engine = FakeAreaEngine()
        ..memberStatus = 429
        ..retryAfter = '600';
      final areas = engine.areas(clock: () => now);
      await areas.start();
      // Use up the tries; in the last one the rider picks another area.
      for (var i = 0; i < 4; i++) {
        now = now.add(const Duration(minutes: 10));
        if (i == 3) engine.memberGate = Completer();
        await tester.pump(const Duration(minutes: 10));
      }
      unawaited(areas.choose(['jp-13'])); // while the last request is open
      await tester.pump();
      engine.memberGate!.complete();
      await _frames(tester);
      final asked = engine.memberRequests.length;
      expect(asked, 5);
      // "Try again" too early: one check, by itself, when the time is over.
      await areas.sync(force: true);
      expect(engine.memberRequests, hasLength(asked));
      expect(areas.waiting, isTrue);
      engine.memberStatus = null;
      now = now.add(const Duration(minutes: 10));
      await tester.pump(const Duration(minutes: 10));
      await tester.pump();
      expect(_ops(areas), contains(memberOp));
      areas.dispose();
    });

    testWidgets('a server that asks to wait for a day: asked again after an hour', (tester) async {
      var now = toyama(10, 0);
      final engine = FakeAreaEngine()
        ..memberStatus = 503
        ..retryAfter = '86400';
      final areas = engine.areas(clock: () => now);
      await areas.start();
      engine.memberStatus = null;
      now = now.add(const Duration(hours: 1));
      await tester.pump(const Duration(minutes: 59));
      expect(engine.memberRequests, hasLength(1));
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(_ops(areas), contains(memberOp));
      areas.dispose();
    });

    testWidgets('an ended route of a public operator: ended, whatever the signed-in files do', (tester) async {
      final engine = FakeAreaEngine()..memberStatus = 503;
      final api = FakeApi()
        ..importedCodes['r5hn21b'] = PublicTarget(
          kind: 'route',
          id: '$toyamaOp:route-gone',
          operatorId: toyamaOp,
          routeIds: ['$toyamaOp:route-gone'],
        );
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, now: toyama(10, 6), links: links.stream, areas: engine.areas());
      await tester.runAsync(pumpEventQueue);
      links.add(Uri.parse('https://buspilot.org/r/r5hn21b'));
      await _frames(tester);
      expect(find.byKey(const Key('public-ended')), findsOneWidget);
      await links.close();
    });

    testWidgets('"Delete my data" while waiting for a busy server: nothing is asked or kept', (tester) async {
      var now = toyama(10, 0);
      final engine = FakeAreaEngine()
        ..memberStatus = 503
        ..retryAfter = '20';
      final memberCache = MemoryAreaCache();
      final areas = engine.areas(clock: () => now, memberCache: memberCache);
      await areas.start();
      expect(areas.waiting, isTrue);
      await areas.clear();
      engine
        ..memberStatus = null
        ..requests.clear();
      now = now.add(const Duration(hours: 2));
      await tester.pump(const Duration(hours: 2));
      expect(engine.requests, isEmpty);
      expect(memberCache.files, isEmpty);
      areas.dispose();
    });

    test('only the signed-in file of a followed stop is here: a picked area is not ready', () async {
      final engine = FakeAreaEngine();
      final cache = MemoryAreaCache()..kept = jsonEncode({'chosen': <String>[], 'operators': [memberOp]});
      final areas = engine.areas(cache: cache, chosen: null);
      await areas.start();
      expect(_ops(areas), [memberOp]);
      engine.offline = true;
      await areas.choose(['jp-16']);
      expect(areas.needsChoice, isTrue);
      expect(areas.isHere('jp-16'), isFalse);
      engine.offline = false;
      await areas.sync(force: true);
      expect(areas.needsChoice, isFalse);
      expect(_ops(areas), [toyamaOp, memberOp]);
    });

    test('a wanted public file does not wait for the signed-in answer', () async {
      final engine = FakeAreaEngine();
      final never = Completer<String?>();
      final areas = Areas(
        source: HttpAreaSource(baseUrl: FakeAreaEngine.base, client: engine.client),
        cache: MemoryAreaCache()..kept = '{"chosen":[],"operators":[]}',
        memberSource: MemberAreaSource(
          baseUrl: FakeAreaEngine.base,
          token: ({bool force = false}) => never.future,
          client: engine.client,
        ),
        parse: parseHere,
      );
      await areas
          .want(toyamaOp, found: () => areas.refIndex.operators.containsKey(toyamaOp))
          .timeout(const Duration(seconds: 5));
      expect(_ops(areas), [toyamaOp]);
    });

    test('a line that arrives after "Delete my data" is not kept', () async {
      final files = MemoryFileCache();
      final answer = Completer<http.Response>();
      final engine = HttpEngineLive(
        baseUrl: FakeAreaEngine.base,
        token: ({bool force = false}) async => 'good',
        files: files,
        client: MockClient((_) => answer.future),
      );
      final line = engine.routeShapes('feed:r1');
      await pumpEventQueue();
      await files.clear();
      answer.complete(http.Response('{"shapes":[]}', 200, headers: {'etag': '"a"'}));
      await line;
      await pumpEventQueue();
      expect(files.files, isEmpty);
    });

    testWidgets('the signed-in file comes while the rider searches: the stop chosen before still works', (
      tester,
    ) async {
      final engine = FakeAreaEngine()..token = null..refreshed = null;
      final areas = engine.areas();
      await pumpApp(tester, api: FakeApi(), now: toyama(10, 6), areas: areas, start: false, settle: false).then(
        (state) => tester.runAsync(() async {
          await state.start();
          await areas.sync(force: true);
        }),
      );
      await tester.pumpAndSettle();
      expect(_ops(areas), [toyamaOp]);
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('find-query')), 'nishicho');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();

      engine
        ..token = 'good'
        ..refreshed = 'good';
      await tester.runAsync(() => areas.sync(force: true));
      await tester.pumpAndSettle();
      expect(_ops(areas), [toyamaOp, memberOp]);
      await tester.enterText(find.byKey(const ValueKey('find-query')).last, '富山駅前');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile).last);
      await tester.pumpAndSettle();
      final shown = tester.widget<RideResultsScreen>(find.byType(RideResultsScreen));
      expect(shown.from.area.version, 'v1+m1');
      expect(shown.to.area.version, 'v1+m1');
      expect(directRides(shown.from, shown.to, toyama(10, 6)), isNotEmpty);
    });

    for (final lang in ['ja', 'en']) {
      testWidgets('nothing of a picked area yet and the server busy ($lang): said calmly, then goes on', (
        tester,
      ) async {
        var now = toyama(10, 6);
        final engine = FakeAreaEngine(member: {'m1': memberAreaFile(area: 'jp-13')})
          ..memberStatus = 503
          ..retryAfter = '20'
          ..busyFiles = true;
        final areas = engine.areas(chosen: const [], clock: () => now);
        await pumpApp(tester, api: FakeApi(), clockSource: () => now, language: lang, areas: areas);
        await tester.runAsync(pumpEventQueue); // the start's own check ends
        unawaited(areas.choose(['jp-13']));
        await _frames(tester);
        await tester.tap(find.byKey(const ValueKey('find-field')));
        await _frames(tester);
        expect(find.byType(AreaSetupScreen), findsOneWidget);
        expect(find.byKey(const ValueKey('area-busy')), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        // The list says it too.
        await tester.tap(find.byKey(const ValueKey('area-pick')));
        await _frames(tester);
        expect(find.byKey(const ValueKey('area-list-busy')), findsOneWidget);
        engine.memberStatus = null;
        now = now.add(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('area-list-busy')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('area-continue')));
        await tester.pumpAndSettle();
        expect(find.byType(FindSearchScreen), findsOneWidget);
      });
    }

    for (final (kind, id) in [('route', 'route-west'), ('stop', 'stop-eki-2')]) {
      testWidgets('a $kind link of a signed-in operator: try again while busy, nothing added; then it opens', (
        tester,
      ) async {
        var now = toyama(10, 6);
        final code = kind == 'stop' ? '5f11dww' : 'r5hn21b';
        final api = FakeApi()
          ..importedCodes[code] = PublicTarget(
            kind: kind,
            id: memberRef(id),
            operatorId: memberOp,
            routeIds: kind == 'route' ? [memberRef(id)] : null,
          );
        final engine = FakeAreaEngine()
          ..memberStatus = 429
          ..retryAfter = '20'
          ..busyFiles = true;
        final links = StreamController<Uri>();
        await pumpApp(
          tester,
          api: api,
          clockSource: () => now,
          links: links.stream,
          areas: engine.areas(chosen: null, clock: () => now),
        );
        await tester.runAsync(pumpEventQueue); // the start's own check ends
        links.add(Uri.parse('https://buspilot.org/${kind[0]}/$code'));
        await _frames(tester);
        expect(find.byKey(const Key('public-retry')), findsOneWidget);
        expect(find.byKey(const Key('public-ended')), findsNothing);
        expect(find.textContaining('No connection'), findsNothing);
        expect(api.calls.where((c) => c.startsWith('joinPublic')), isEmpty);

        engine.memberStatus = null;
        now = now.add(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
        await tester.tap(find.byKey(const Key('public-retry')));
        await tester.pumpAndSettle();
        expect(api.calls, contains('joinPublic:${memberRef('route-west')}'));
        await links.close();
      });
    }

    testWidgets('a first start: the signed-in files come once the app has signed in', (tester) async {
      final engine = FakeAreaEngine()..token = null..refreshed = null;
      // The follows change nothing, so no other check fetches them.
      final areas = engine.areas(cache: MemoryAreaCache()..kept = '{"chosen":["jp-16"],"operators":[]}');
      final api = _SignsIn(() => engine..token = 'good'..refreshed = 'good');
      final state = await pumpApp(tester, api: api, now: toyama(10, 6), areas: areas, start: false, settle: false);
      await tester.runAsync(() async {
        await state.start();
        await pumpEventQueue();
      });
      await tester.pumpAndSettle();
      expect(_ops(areas), [toyamaOp, memberOp]);
    });
  });

  group('the token', () {
    test('goes to signed-in area addresses of the engine only', () async {
      final sent = <Uri>[];
      final source = MemberAreaSource(
        baseUrl: FakeAreaEngine.base,
        token: ({bool force = false}) async => 'good',
        client: MockClient((r) async {
          sent.add(r.url);
          return http.Response('{}', 200);
        }),
      );
      for (final url in [
        '/v1/public/areas/jp-13/abc.json',
        'https://elsewhere.test/v1/member/areas/jp-13/abc.json',
        '//elsewhere.test/v1/member/areas/jp-13/abc.json',
        'http://engine.test/v1/member/areas/jp-13/abc.json',
        '/v1/member/areas/../../public/areas/jp-13/abc.json',
        '/v1/member/areas/%2e%2e/%2e%2e/public/areas/jp-13/abc.json',
        '/v1/member/areas/jp-13/abc.json?x=1',
      ]) {
        await expectLater(source.fetchAreaFile(url), throwsFormatException, reason: url);
      }
      expect(sent, isEmpty);
      await source.fetchAreaFile('/v1/member/areas/jp-13/abc.json');
      expect('${sent.single}', 'https://engine.test/v1/member/areas/jp-13/abc.json');
    });

    test('a redirect is not followed', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final paths = <String>[];
      server.listen((r) {
        paths.add(r.uri.path);
        r.response
          ..statusCode = 302
          ..headers.set('location', '/v1/public/areas')
          ..close();
      });
      addTearDown(() => server.close(force: true));
      await HttpOverrides.runZoned(() async {
        final source = MemberAreaSource(
          baseUrl: 'http://127.0.0.1:${server.port}',
          token: ({bool force = false}) async => 'good',
        );
        await expectLater(source.fetchCatalogue(), throwsA(isA<HttpException>()));
      }, createHttpClient: (c) => _RealClient().createHttpClient(c));
      expect(paths, ['/v1/member/areas']);
    });

    /// Lines: [live] and [public] are the answers' statuses.
    Future<({List<String> asked, Object result})> shapes({
      String? token = 'good',
      String? refreshed = 'good',
      int live = 200,
      int public = 200,
      bool kept = false,
    }) async {
      const body = '{"shapes":[{"directions":[0],"coordinates":[[135,35],[135.1,35.1]]}]}';
      final asked = <String>[];
      final files = MemoryFileCache();
      if (kept) files.files['route-shapes:feed:r1'] = CachedFile(utf8.encode(body), tag: '"k"');
      final engine = HttpEngineLive(
        baseUrl: FakeAreaEngine.base,
        token: ({bool force = false}) async => force ? refreshed : token,
        files: files,
        client: MockClient((r) async {
          final auth = r.headers['Authorization'];
          asked.add(r.url.path.split('/')[2]);
          if (r.url.path.startsWith('/v1/public/')) {
            expect(auth, isNull);
            return http.Response(body, public);
          }
          if (auth != 'Bearer good') return http.Response('{}', 401);
          return http.Response(body, live);
        }),
      );
      Object result;
      try {
        result = (await engine.routeShapes('feed:r1')).length;
      } on EngineUnavailable catch (e) {
        result = e.status ?? 'unavailable';
      }
      await pumpEventQueue();
      return (asked: asked, result: result);
    }

    test('lines: signed in from the signed-in address, else from the public one without it', () async {
      Future<void> check(Future<({List<String> asked, Object result})> f, List<String> asked, Object result) async {
        final r = await f;
        expect(r.asked, asked);
        expect(r.result, result);
      }

      await check(shapes(), ['live'], 1);
      await check(shapes(token: 'old'), ['live', 'live'], 1);
      await check(shapes(token: 'old', refreshed: 'old'), ['live', 'live', 'public'], 1);
      await check(shapes(token: null), ['public'], 1);
      // An engine without the signed-in address.
      await check(shapes(live: 404), ['live', 'public'], 1);
      await check(shapes(live: 404, public: 404), ['live', 'public'], 0);
      await check(shapes(live: 404, public: 404, kept: true), ['live', 'public'], 0);
      // Not for everyone and not signed in just now: the kept line stays.
      await check(shapes(token: null, public: 404, kept: true), ['public'], 1);
      await check(shapes(live: 429), ['live'], 429);
      await check(shapes(live: 429, kept: true), ['live'], 1);
      await check(shapes(live: 503, kept: true), ['live'], 1);
    });
  });

  group('on the phone', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('member_areas'));
    tearDown(() => dir.delete(recursive: true));

    test('iOS keeps them where no backup looks, Android in its folder without backups', () async {
      Future<Directory> support() async => Directory('support');
      Future<Directory> cache() async => Directory('cache');
      expect((await folderOutOfBackups(iOS: true, support: support, cache: cache)).path, 'cache');
      expect((await folderOutOfBackups(iOS: false, support: support, cache: cache)).path, 'support');
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
    });

    test('two folders; "Delete my data" empties both, also with a download on its way', () async {
      final engine = FakeAreaEngine();
      Future<Directory> root() async => dir;
      final areas = engine.areas(cache: FileAreaCache(root), memberCache: FileAreaCache(root, 'member-areas'));
      await areas.start();
      await areas.choose(['jp-16']);
      List<String> files() => [
        for (final e in dir.listSync(recursive: true))
          if (e is File) e.path.substring(dir.path.length + 1),
      ];
      expect(files(), containsAll(['areas/jp-16@v1.json', 'member-areas/jp-16@m1.json', 'member-areas/catalogue.json']));

      engine
        ..public = {'v2': areaFile(version: 'v2')}
        ..member = {'m2': memberAreaFile(version: 'm2')};
      final running = areas.sync(force: true);
      await areas.clear();
      await running;
      await pumpEventQueue();
      expect(files(), isEmpty);
      expect(areas.areas, isEmpty);
      expect(areas.catalogue, isNull);
    });

    test('the state cache moves out of the folder with backups, and nothing stays there', () async {
      final before = await Directory('${dir.path}/support').create();
      final now = await Directory('${dir.path}/cache').create();
      final old = File('${before.path}/state_cache.json')..writeAsStringSync('old');
      File('${old.path}.tmp').writeAsStringSync('half');
      FileCacheFile file() => FileCacheFile(() async => now, () async => before);
      expect(await file().read(), 'old');
      expect(before.listSync(), isEmpty);
      // A newer one stays; "Delete my data" as the first thing takes both.
      old.writeAsStringSync('older');
      expect(await file().read(), 'old');
      expect(before.listSync(), isEmpty);
      old.writeAsStringSync('older');
      await file().delete();
      expect([...before.listSync(), ...now.listSync()], isEmpty);
    });

    test('the state cache, with the timetables of followed routes, stays out of backups too', () {
      expect(File('lib/src/state/state_cache.dart').readAsStringSync(), contains('root ?? folderOutOfBackups'));
      expect(FileCacheFile(() async => dir), isA<CacheFile>());
    });
  });

  for (final lang in ['ja', 'en']) {
    testWidgets('in the app ($lang): signed in, search finds the operator, the sheet names ODPT', (tester) async {
      final ja = lang == 'ja';
      final engine = FakeAreaEngine();
      final areas = engine.areas();
      final state = await pumpApp(
        tester,
        api: FakeApi(),
        now: toyama(10, 6),
        language: lang,
        areas: areas,
        start: false,
        settle: false,
      );
      await tester.runAsync(() async {
        await state.start();
        await areas.sync(force: true);
      });
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('find-query')), 'mihondai');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(ja ? '時刻表' : 'Timetable').first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('open-data-info')), 200);
      await tester.tap(find.byKey(const ValueKey('open-data-info')));
      await tester.pumpAndSettle();
      Future<void> shows(Finder f) => tester.scrollUntilVisible(
        f,
        80,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('open-data-sheet')),
          matching: find.byType(Scrollable),
        ),
      );
      await shows(find.textContaining('ODPT Basic License'));
      await shows(find.text(ja ? 'Buspilotが2026年10月5日に取得' : 'Fetched by Buspilot on Oct 5, 2026'));
      await shows(find.byKey(const ValueKey('open-data-odpt')));
      await shows(find.byKey(const ValueKey('open-data-note')));
      await shows(find.textContaining('hello@buspilot.org'));

      await tester.runAsync(state.deleteMyData);
      await tester.pumpAndSettle();
      expect(areas.areas, isEmpty);
    });
  }
}

/// A public source whose new file does not arrive once the operator [moved].
class _LatePublic implements AreaSource {
  _LatePublic(this.engine, this.next);
  final FakeAreaEngine engine;
  final Json next;
  bool moved = false;

  AreaSource get _http => HttpAreaSource(baseUrl: FakeAreaEngine.base, client: engine.client);

  @override
  Future<CatalogueAnswer> fetchCatalogue({String? etag}) async =>
      moved ? (body: jsonEncode(next), etag: null) : await _http.fetchCatalogue(etag: etag);

  @override
  Future<Uint8List> fetchAreaFile(String url) => _http.fetchAreaFile(url);
}

/// Two seconds of frames: [WidgetTester.pumpAndSettle] would never end while
/// a progress bar shows.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Signs in with [onSignIn].
class _SignsIn extends FakeApi {
  _SignsIn(this.onSignIn);
  final void Function() onSignIn;

  @override
  Future<String> ensureSignedIn() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    onSignIn();
    return super.ensureSignedIn();
  }
}

class _RealClient extends HttpOverrides {}
