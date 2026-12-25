// Public routes of operators who want to be found in search (server#113):
// their files next to the open data, and the bus's live state on its page.
import 'dart:async';
import 'dart:convert';

import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/area/area_trips.dart';
import 'package:buspilot_rider/src/area/ride_live.dart';
import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/topics.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/fake_engine.dart';
import 'fakes/fake_listed.dart';
import 'fakes/harness.dart';

List<String> _ops(Areas a) => [for (final x in a.areas) for (final o in x.operators) o.id];

void main() {
  setUpAll(initTimeZones);

  group('files', () {
    Future<Areas> loaded(FakeListedSource listed, {AreaSource? open, List<String>? chosen = const ['jp-16']}) async {
      final a = areasWithListed(listed, open: open, chosen: chosen);
      await a.start();
      return a;
    }

    test('the open data and the listed operators are one area to search in', () async {
      final a = await loaded(FakeListedSource());
      expect(a.areas, hasLength(1));
      expect(_ops(a), [toyamaOp, opId]);
      expect(a.index.search('さんのみや'), isEmpty);
      expect(a.index.search('三宮'), hasLength(1));
      expect(a.index.search('西町'), hasLength(1));
      final op = a.areas.single.operators.last;
      expect(op.isOffice, isTrue);
      expect(a.areas.single.operators.first.isOffice, isFalse);
    });

    test('they are not imported: the catalog is built without them', () async {
      final listed = FakeListedSource();
      final a = await loaded(listed);
      final index = a.refIndex, key = a.followedKey;
      expect(key, isNot(contains('l1')));
      listed.change('l2', listedAreaFile(route: false));
      await a.listedChanged('l2');
      expect(a.areas.single.version, contains('l2'));
      expect(a.refIndex, same(index));
      expect(a.followedKey, key);
    });

    test('told of another version: read at once, and what was taken off is gone', () async {
      final listed = FakeListedSource();
      final a = await loaded(listed);
      final asked = listed.catalogueRequests;
      await a.listedChanged('l1');
      expect(listed.catalogueRequests, asked, reason: 'the version on the phone');
      listed.change('l2', null);
      await a.listedChanged('l2');
      expect(_ops(a), [toyamaOp]);
      expect(a.index.search('三宮'), isEmpty);
      // Nor does it come back from the phone's memory.
      await a.sync();
      expect(_ops(a), [toyamaOp]);
    });

    test('an operator that moved from open data is there once, as Office has it', () async {
      final file = listedAreaFile();
      ((file['operators'] as List).single as Map)['id'] = toyamaOpRow;
      final a = await loaded(FakeListedSource()..file = file);
      final ops = a.areas.single.operators;
      expect(ops.where((o) => o.isOffice), hasLength(1));
      expect(ops.map((o) => o.id), isNot(contains(toyamaOp)));
      expect(a.index.search('西町'), isEmpty);
    });

    test('the server cannot answer: the open data is searched as ever, and nothing is said', () async {
      final a = await loaded(FakeListedSource()..offline = true);
      expect(_ops(a), [toyamaOp]);
      expect(a.checkFailed, isFalse);
      expect(a.incomplete, isFalse);
    });

    testWidgets('taken off, but the download fails twice: tried again by itself until it is gone', (tester) async {
      final listed = FakeListedSource();
      final a = (await tester.runAsync(() => loaded(listed)))!;
      listed
        ..change('l2', null)
        ..offline = true;
      await a.listedChanged('l2');
      expect(_ops(a), contains(opId));
      expect(a.waiting, isFalse, reason: 'the open data waits for nothing');
      await tester.pump(const Duration(seconds: 31));
      expect(_ops(a), contains(opId));
      listed.offline = false;
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(_ops(a), [toyamaOp]);
      final asked = listed.catalogueRequests;
      await tester.pump(const Duration(minutes: 5));
      expect(listed.catalogueRequests, asked, reason: 'done');
      a.dispose();
    });

    test('a busy server says when to ask again', () async {
      final source = HttpAreaSource.listed(
        baseUrl: 'https://engine.test',
        client: MockClient((r) async => http.Response('{}', 503, headers: {'retry-after': '5'})),
      );
      await expectLater(
        source.fetchCatalogue(),
        throwsA(isA<AreaBusy>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 5))),
      );
    });

    test('only for areas the rider searches in', () async {
      final listed = FakeListedSource();
      await loaded(listed, chosen: const []);
      expect(listed.fileRequests, isEmpty);
    });

    test('an older engine has no such files', () async {
      final source = HttpAreaSource.listed(
        baseUrl: 'https://engine.test',
        client: MockClient((r) async {
          expect(r.url.path, '/v1/public/listed-areas');
          return http.Response('{}', 404);
        }),
      );
      expect(AreaCatalogue.fromJson((jsonDecode((await source.fetchCatalogue()).body!) as Map).cast()).areas, isEmpty);
    });

    test('the search topic comes right after me', () {
      expect(planTopics(targets: const [], operators: const [opId], search: true).topics, ['me', 'search', 'operator:$opId']);
      expect(planTopics(targets: const [], operators: const [], search: true, skip: {'search'}).topics, ['me']);
      expect(planTopics(targets: const [], operators: const []).topics, ['me']);
    });
  });

  group('the live trip of a bus', () {
    late Ride ride;
    final now = DateTime.parse(at(27000));

    setUp(() async {
      final a = areasWithListed(FakeListedSource());
      await a.start();
      final area = a.areas.single;
      ride = Ride(
        TripRun(
          area: area,
          tripIndex: area.trips.indexWhere((t) => t.id == trip0730),
          serviceDate: DateTime.utc(2026, 11, 23),
          midnight: DateTime.parse(at(0)),
        ),
        0,
        2,
      );
    });

    test('is the one of its day, times and stops', () {
      RideLive? find(List<Json> v) => RideLive.find(ride.run, v, now);
      expect(find([listedView(id: 'b', start: 29400), listedView()])?.trip.id, 'live-a');
      expect(find([listedView(stops: false)])?.trip.id, 'live-a', reason: 'long before it leaves');
      expect(find([]), isNull);
      expect(find([listedView(start: 29400)]), isNull);
      expect(find([listedView()..['kind'] = 'live']), isNull);
      expect(find([listedView()..['serviceDate'] = '2026-11-24']), isNull);
      expect(find([listedView()..['scheduledEnd'] = at(27000 + 1560)]), isNull);
      final other = listedView();
      (((other['stops'] as List)[2] as Map)['stop'] as Map)['id'] = 's9';
      expect(find([other]), isNull, reason: 'another pattern at the same time');
    });

    test('by its id when the engine names it, whatever else is alike', () {
      final cancelled = listedView(id: 'c', tripId: trip0730, status: 'cancelled', stops: false);
      final other = listedView(id: 'o', tripId: 'other', status: 'planned', stops: false);
      expect(RideLive.find(ride.run, [other, cancelled], now)?.trip.id, 'c');
      expect(RideLive.find(ride.run, [other], now), isNull);
      expect(RideLive.find(ride.run, [cancelled..['serviceDate'] = '2026-11-24'], now), isNull);
    });

    test('two that fit: none, never the wrong one', () {
      expect(RideLive.find(ride.run, [listedView(), listedView(id: 'live-b')], now), isNull);
    });
  });

  group('screens', () {
    late FakeApi api;
    late FakeEngine engine;
    late FakeListedSource listed;

    setUp(() {
      api = FakeApi();
      engine = FakeEngine();
      listed = FakeListedSource();
    });

    var later = false;

    /// [minutesLater]: how far the clock is moved by [later].
    Future<void> open(WidgetTester tester, {DateTime? now, String language = 'en', int minutesLater = 0}) {
        later = false;
        final start = now ?? DateTime.parse(at(26400));
        return pumpApp(
          tester,
          api: api,
          engine: engine,
          clockSource: () => later ? start.add(Duration(minutes: minutesLater)) : start,
          language: language,
          areas: areasWithListed(listed),
        );
    }

    Future<void> type(WidgetTester tester, String q) async {
      await tester.enterText(find.byKey(const ValueKey('find-query')), q);
      await tester.pumpAndSettle();
    }

    Future<void> toRide(WidgetTester tester, {String dep = '07:30 dep.', String from = 'Shin-Kobe Station', String to = 'Sannomiya'}) async {
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      for (final name in [to, from]) {
        await type(tester, name);
        await tester.tap(find.text(name).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(dep));
      await tester.pumpAndSettle();
    }

    Future<void> send(WidgetTester tester, List<Json> trips) async {
      engine.streams.last.add(LiveStreamData(trips, topic: 'route:$routeId'));
      await tester.pumpAndSettle();
    }

    testWidgets('live only while the page is open; planned, on its way, late, gone, cancelled', (tester) async {
      await open(tester);
      expect(engine.topicLists.last, isNot(contains('route:$routeId')));
      await toRide(tester);
      expect(engine.topicLists.last, contains('route:$routeId'));
      expect(find.textContaining('you see here whether it is on time'), findsOneWidget);
      expect(find.byKey(const ValueKey('open-data-info')), findsNothing, reason: 'not open data');

      await send(tester, [listedView(status: 'planned')]);
      expect(find.byKey(const ValueKey('ride-live')), findsNothing);
      await send(tester, [listedView()]);
      expect(find.byKey(const ValueKey('ride-live')), findsOneWidget);
      expect(find.text('On time'), findsOneWidget);
      await send(tester, [listedView(lateS: 360)]);
      expect(find.textContaining('6 min late'), findsWidgets);
      expect(find.textContaining('Sannomiya'), findsWidgets);
      expect(find.textContaining('07:45'), findsOneWidget);
      await send(tester, [listedView(stale: true)]);
      expect(find.byKey(const ValueKey('ride-live')), findsNothing);
      expect(find.textContaining('can\'t tell right now'), findsOneWidget);
      await send(tester, [listedView(passed: 1)]);
      expect(find.byKey(const ValueKey('ride-left')), findsOneWidget);
      await send(tester, [listedView(status: 'cancelled')]);
      expect(find.byKey(const ValueKey('ride-cancelled')), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(engine.topicLists.last, ['me', 'search']);
      expect(api.calls.where((c) => c.startsWith('joinPublic')), isEmpty, reason: 'looking adds nothing');
    });

    testWidgets('the route is not public any more while its bus is shown: the timetable again', (tester) async {
      await open(tester);
      await toRide(tester);
      await send(tester, [listedView()]);
      expect(find.byKey(const ValueKey('ride-live')), findsOneWidget);
      final catalogs = api.calls.where((c) => c == 'catalog').length;
      engine.streams.last.add(const LiveStreamGone('route:$routeId', 'not_found'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ride-live')), findsNothing);
      expect(api.calls.where((c) => c == 'catalog'), hasLength(catalogs), reason: 'not one of the rider\'s routes');
    });

    testWidgets('its time is over and nothing came from it: never said to have left', (tester) async {
      await open(tester, now: DateTime.parse(at(26400)), minutesLater: 27);
      await toRide(tester);
      later = true;
      await send(tester, [listedView(tripId: trip0730, status: 'planned')]);
      expect(find.byKey(const ValueKey('ride-left')), findsNothing);
      expect(find.textContaining('Nothing has come from this bus yet'), findsOneWidget);
      expect(find.textContaining('by the timetable'), findsNothing);
      await send(tester, [listedView(tripId: trip0730, lateS: 1200)]);
      expect(find.textContaining('20 min late'), findsWidgets);
    });

    testWidgets('left the stop: a rider on it still sees when it arrives', (tester) async {
      await open(tester);
      await toRide(tester);
      await send(tester, [listedView(tripId: trip0730, passed: 1, lateS: 360)]);
      expect(find.byKey(const ValueKey('ride-left')), findsOneWidget);
      expect(find.textContaining('07:45'), findsOneWidget);
      expect(find.text('The times below are as planned.'), findsOneWidget);
    });

    testWidgets('the connection breaks: says so after a moment, but a cancelled bus stays cancelled', (tester) async {
      for (final status in ['active', 'cancelled']) {
        await open(tester);
        await toRide(tester);
        await send(tester, [listedView(tripId: trip0730, lateS: 360, status: status)]);
        engine.error = Exception('offline');
        engine.streams.last.addError(Exception('offline'));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byKey(ValueKey(status == 'active' ? 'ride-live' : 'ride-cancelled')), findsOneWidget);
        await tester.pump(const Duration(seconds: 31));
        await tester.pump(const Duration(seconds: 11));
        expect(find.textContaining("can't be loaded right now"), status == 'active' ? findsOneWidget : findsNothing);
        expect(find.byKey(const ValueKey('ride-live')), findsNothing);
        expect(find.byKey(const ValueKey('ride-cancelled')), status == 'active' ? findsNothing : findsOneWidget);
        engine.error = null;
        // The next connection, so no timer is left.
        await tester.pump(const Duration(minutes: 4));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('back in the app long after, without a connection: nothing old is called live', (tester) async {
      await open(tester, minutesLater: 90);
      await toRide(tester);
      await send(tester, [listedView(tripId: trip0730, lateS: 1200)]);
      expect(find.byKey(const ValueKey('ride-live')), findsOneWidget);
      engine.error = Exception('offline');
      engine.streams.last.addError(Exception('offline'));
      later = true;
      await tester.pump(const Duration(seconds: 31));
      expect(find.byKey(const ValueKey('ride-live')), findsNothing);
      engine.error = null;
      await tester.pump(const Duration(minutes: 4));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('back from another page after a while: not taken for a bus without news', (tester) async {
      await open(tester);
      await toRide(tester);
      await send(tester, [listedView(tripId: trip0730, lateS: 360)]);
      await tester.tap(find.byKey(const ValueKey('ride-follow')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 61));
      expect(engine.topicLists.last, isNot(contains('route:$routeId')));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(engine.topicLists.last, contains('route:$routeId'));
      expect(find.byKey(const ValueKey('ride-live')), findsOneWidget);
    });

    testWidgets('cancelled while the page is open, and not in the topic: seen within minutes', (tester) async {
      await open(tester, minutesLater: 6);
      await toRide(tester);
      await send(tester, const []);
      expect(find.byKey(const ValueKey('ride-cancelled')), findsNothing);
      engine.routes[routeId] = [listedView(tripId: trip0730, status: 'cancelled', stops: false)];
      later = true;
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ride-cancelled')), findsOneWidget);
    });

    testWidgets('a cancelled bus the topic leaves out: known from the whole route', (tester) async {
      engine.routes[routeId] = [listedView(tripId: trip0730, status: 'cancelled', stops: false)];
      await open(tester);
      await toRide(tester);
      await send(tester, const []);
      expect(find.byKey(const ValueKey('ride-cancelled')), findsOneWidget);
    });

    testWidgets('a bus of tomorrow, cancelled already: says so, though the engine has only today (#240)', (tester) async {
      api.instances = [instance(id: 'ti-t', tripId: trip0730, serviceDate: '2026-11-24', status: 'cancelled')];
      // 21:00: today's buses are over.
      await open(tester, now: DateTime.parse(at(75600)), minutesLater: 6);
      await toRide(tester, dep: '07:30');
      expect(find.byKey(const ValueKey('ride-cancelled')), findsOneWidget);
      final asked = api.stateCalls;
      await tester.pump(const Duration(seconds: 31));
      expect(api.stateCalls, asked, reason: 'not with every look at the clock');
      // It runs after all: seen within minutes.
      api.instances = [];
      later = true;
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ride-cancelled')), findsNothing);
    });

    for (final offline in [false, true]) {
      testWidgets('cancelled for tomorrow, and midnight comes${offline ? ' without a connection' : ''}: stays cancelled (#240)', (
        tester,
      ) async {
        api.instances = [instance(id: 'ti-t', tripId: trip0730, serviceDate: '2026-11-24', status: 'cancelled')];
        engine.routes[routeId] = [];
        // 23:57, then 00:01.
        await open(tester, now: DateTime.parse(at(86220)), minutesLater: 4);
        await toRide(tester, dep: '07:30');
        await send(tester, []);
        expect(find.byKey(const ValueKey('ride-cancelled')), findsOneWidget);
        final cancelled = listedView(tripId: trip0730, status: 'cancelled', stops: false)..['serviceDate'] = '2026-11-24';
        engine.routes[routeId] = [cancelled];
        if (offline) {
          engine.error = Exception('offline');
          engine.streams.last.addError(Exception('offline'));
        }
        later = true;
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(seconds: 31));
          expect(find.byKey(const ValueKey('ride-cancelled')), findsOneWidget, reason: 'look $i');
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('ride-cancelled')), findsOneWidget, reason: 'look $i');
        }
        if (offline) {
          engine.error = null;
          await tester.pump(const Duration(minutes: 4));
          return;
        }
        // The engine's word for the new day counts: it runs after all.
        await send(tester, [cancelled..['status'] = 'planned']);
        expect(find.byKey(const ValueKey('ride-cancelled')), findsNothing);
      });
    }

    testWidgets('finished and no longer in the topic: says it has ended (#221)', (tester) async {
      await open(tester, minutesLater: 180);
      await toRide(tester);
      await send(tester, [listedView(tripId: trip0730, passed: 1)]);
      expect(find.byKey(const ValueKey('ride-left')), findsOneWidget);
      // The whole route has it without stops, hours later.
      later = true;
      engine.routes[routeId] = [listedView(tripId: trip0730, status: 'completed', stops: false)];
      await send(tester, []);
      await tester.pump(const Duration(minutes: 6));
      await tester.pumpAndSettle();
      expect(find.text('This trip has ended'), findsOneWidget);
      expect(find.textContaining('you see here whether it is on time'), findsNothing);
      expect(find.textContaining('can\'t tell right now'), findsNothing);
    });

    testWidgets('finished, then gone from the topic before the route is read again', (tester) async {
      await open(tester);
      await toRide(tester);
      await send(tester, [listedView(tripId: trip0730, status: 'completed')]);
      expect(find.text('This trip has ended'), findsOneWidget);
      await send(tester, []);
      expect(find.text('This trip has ended'), findsOneWidget);
    });

    testWidgets('long over and the engine knows nothing of it: by the timetable, no promise', (tester) async {
      await open(tester, minutesLater: 180);
      await toRide(tester);
      await send(tester, []);
      expect(find.textContaining('you see here whether it is on time'), findsOneWidget);
      later = true;
      await send(tester, []);
      expect(find.textContaining("By the timetable, this bus's trip is over"), findsOneWidget);
      expect(find.textContaining('you see here whether it is on time'), findsNothing);
      expect(find.byKey(const ValueKey('ride-left')), findsNothing, reason: 'not known to have run');
    });

    testWidgets('finished, then no connection: still ended', (tester) async {
      await open(tester, minutesLater: 180);
      await toRide(tester);
      await send(tester, [listedView(tripId: trip0730, status: 'completed')]);
      later = true;
      engine.error = Exception('offline');
      engine.streams.last.addError(Exception('offline'));
      await tester.pump(const Duration(seconds: 31));
      await tester.pump(const Duration(seconds: 11));
      expect(find.text('This trip has ended'), findsOneWidget);
      engine.error = null;
      await tester.pump(const Duration(minutes: 4));
    });

    testWidgets('while connecting again a late bus is not called over by the timetable', (tester) async {
      await open(tester, minutesLater: 180);
      await toRide(tester);
      await send(tester, [listedView(tripId: trip0730, lateS: 1500)]);
      later = true;
      engine.error = Exception('offline');
      engine.streams.last.addError(Exception('offline'));
      await tester.pump(const Duration(seconds: 31));
      expect(find.byKey(const ValueKey('ride-live')), findsNothing);
      expect(find.textContaining('By the timetable'), findsNothing);
      expect(find.text('The times below are as planned.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      expect(find.textContaining("can't be loaded right now"), findsOneWidget);
      engine.error = null;
      await tester.pump(const Duration(minutes: 4));
    });

    testWidgets('cancelled, then the engine drops it: still cancelled, unless it runs after all', (tester) async {
      // Planned when the page opened: that list is older than the news.
      engine.routes[routeId] = [listedView(tripId: trip0730, status: 'planned', stops: false)];
      await open(tester, minutesLater: 6);
      await toRide(tester);
      await send(tester, [listedView(tripId: trip0730, status: 'cancelled')]);
      await send(tester, []);
      expect(find.byKey(const ValueKey('ride-cancelled')), findsOneWidget);
      later = true;
      await send(tester, []);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ride-cancelled')), findsNothing);
    });

    testWidgets('cancelled by the route list alone, and it runs after all', (tester) async {
      engine.routes[routeId] = [listedView(tripId: trip0730, status: 'cancelled', stops: false)];
      await open(tester, minutesLater: 6);
      await toRide(tester);
      await send(tester, []);
      expect(find.byKey(const ValueKey('ride-cancelled')), findsOneWidget);
      later = true;
      engine.routes[routeId] = [listedView(tripId: trip0730, status: 'planned', stops: false)];
      await send(tester, []);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ride-cancelled')), findsNothing);
    });

    testWidgets('cancelled in an old route list, but it ran: ended, not cancelled', (tester) async {
      engine.routes[routeId] = [listedView(tripId: trip0730, status: 'cancelled', stops: false)];
      await open(tester);
      await toRide(tester);
      await send(tester, [listedView(tripId: trip0730, status: 'completed')]);
      await send(tester, []);
      expect(find.text('This trip has ended'), findsOneWidget);
      expect(find.byKey(const ValueKey('ride-cancelled')), findsNothing);
    });

    testWidgets('an engine that does not know the topic: the stream goes on without it', (tester) async {
      await open(tester);
      await toRide(tester);
      expect(engine.topicLists.last, contains('search'));
      engine.streams.last.addError(const EngineUnavailable('unknown topic', status: 400));
      await tester.pumpAndSettle();
      expect(engine.topicLists.last, ['me', 'route:$routeId']);
    });

    testWidgets('went back while the route was being added: no alert', (tester) async {
      await open(tester);
      await toRide(tester);
      await tester.tap(find.byKey(const ValueKey('ride-follow')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('find-follow-save')), 200);
      final gate = api.joinGate = Completer<void>();
      await tester.tap(find.byKey(const ValueKey('find-follow-save')));
      await tester.pump();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.startsWith('saveSubscription')), isEmpty);
    });

    testWidgets('a bus of the open data has no live connection and no map button', (tester) async {
      await open(tester, now: DateTime.parse(at(36360)));
      await toRide(tester, dep: '10:35 dep.', from: 'Nishicho', to: 'Sogawa');
      expect(engine.topicLists.expand((t) => t).where((t) => t.startsWith('route:')), isEmpty);
      expect(find.byKey(const ValueKey('ride-map')), findsNothing);
      expect(find.textContaining('delays are not known'), findsOneWidget);
    });

    testWidgets('the map: adds the route, then shows this bus on it', (tester) async {
      await open(tester);
      await toRide(tester);
      expect(find.textContaining('This adds the route to the app'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ride-map')));
      await tester.pumpAndSettle();
      expect(api.calls, contains('joinPublic:$routeId'));
      final screen = tester.widget<RouteScreen>(find.byType(RouteScreen));
      expect(screen.routeId, routeId);
      expect(screen.patternId, patternId);
      expect(screen.highlightSequence, 1);
      expect(screen.tripKey, '$trip0730@2026-11-23');
      await tester.tap(find.byType(BackButton).last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ride-map')), findsOneWidget);
      expect(find.textContaining('This adds the route to the app'), findsNothing, reason: 'it is there now');
    });

    for (final (status, text) in [
      (PublicJoinStatus.notFound, 'not shown in Buspilot any more'),
      (PublicJoinStatus.limitReached, 'already has many routes'),
      (PublicJoinStatus.rateLimited, 'try again in an hour'),
    ]) {
      testWidgets('the route cannot be added (${status.name}): says why, stays here', (tester) async {
        api.joinAnswers.add(status);
        await open(tester);
        await toRide(tester);
        await tester.tap(find.byKey(const ValueKey('ride-map')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.textContaining(text), findsOneWidget);
        expect(find.byType(RouteScreen), findsNothing);
        await tester.pumpAndSettle();
      });
    }

    testWidgets('an alert: the route is added first, then its stop followed', (tester) async {
      await open(tester);
      await toRide(tester);
      await tester.tap(find.byKey(const ValueKey('ride-follow')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Alerts go by where the bus really is'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('find-follow-save')), 200);
      await tester.tap(find.byKey(const ValueKey('find-follow-save')));
      await tester.pumpAndSettle();
      final join = api.calls.indexOf('joinPublic:$routeId');
      final follow = api.calls.indexWhere((c) => c.startsWith('saveSubscription'));
      expect(join, isNonNegative, reason: '${api.calls}');
      expect(follow, greaterThan(join), reason: '${api.calls}');
    });

    testWidgets("a stop's timetable leads to the bus", (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await type(tester, 'Sannomiya');
      await tester.tap(find.byTooltip('Timetable').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('tap a bus to see whether it is on time'), findsOneWidget);
      await tester.tap(find.text('07:39').first);
      await tester.pumpAndSettle();
      expect(find.text('Get on'), findsOneWidget);
      expect(find.text('Get off'), findsNothing);
      await send(tester, [listedView()]);
      expect(find.byKey(const ValueKey('ride-live')), findsOneWidget);
    });

    testWidgets('taken off while the app is open: gone from search by the stream', (tester) async {
      await open(tester);
      listed.change('l2', null);
      // This stream was opened by the start, outside the test's clock.
      await tester.runAsync(() async {
        engine.streams.last.add(const LiveStreamSearch('l2'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await type(tester, 'Sannomiya');
      expect(find.byTooltip('Timetable'), findsNothing);
    });

    testWidgets('Japanese, large text on a small phone: nothing overflows', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, language: 'ja');
      await tester.ensureVisible(find.byKey(const ValueKey('find-field')));
      await toRide(tester, dep: '07:30 発', from: '新神戸駅', to: '三宮');
      await send(tester, [listedView(lateS: 360)]);
      expect(find.byKey(const ValueKey('ride-live')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
