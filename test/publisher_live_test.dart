// Imported routes whose publisher tells where its buses are and how late they
// run (server#47, rider-app#218): expected times, stops left out, cancelled
// trips and the bus on the map, and back to the marked timetable without them.
import 'dart:async';

import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/area/area_search.dart';
import 'package:buspilot_rider/src/area/area_trips.dart' hide Departure;
import 'package:buspilot_rider/src/area/ride_live.dart';
import 'package:buspilot_rider/src/area/stop_live.dart';
import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/route_progress.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/publisher_runs.dart';
import 'package:buspilot_rider/src/ui/find/find_widgets.dart';
import 'package:buspilot_rider/src/ui/find/ride_detail_screen.dart';
import 'package:buspilot_rider/src/ui/find/stop_departures_screen.dart';
import 'package:buspilot_rider/src/ui/route_map.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialPageRoute;

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';

/// 2026-11-23 (Monday) hh:mm in Toyama.
DateTime toyama(int h, int m, [int s = 0]) => DateTime.utc(2026, 11, 23, h - 9, m, s);

final west = toyamaRef('route-west');
final nishicho = toyamaRef('stop-nishicho');
final topic = 'route:$west';

const _stops = ['stop-eki-1', 'stop-nishicho', 'stop-grand', 'stop-sogawa', 'stop-eki-2'];
const _arrive = [0, 300, 420, 600, 1140];
const _leave = [0, 300, 480, 600, 1140];

/// The publisher's own stop numbers: not 1, 2, 3 … as in the app.
const _sequences = [10, 20, 30, 40, 50];

String _iso(DateTime t) => t.toIso8601String();

/// The run of trip-west-[trip] as the engine shows it (default: 10:30 from
/// 富山駅前, 10:35 西町). [late]: seconds, null: the publisher tells no times.
Json run({
  int trip = 1,
  int? late = 0,
  String status = 'active',
  int passed = 0,
  Set<int> skipped = const {},
  DateTime? vehicleAt,
  bool stops = true,
  List<String> ids = _stops,
}) {
  final start = toyama(0, 0).add(Duration(seconds: const [36000, 37800, 39600][trip]));
  DateTime at(int seconds) => start.add(Duration(seconds: seconds));
  return {
    'id': '${toyamaRef('trip-west-$trip')}@2026-11-23',
    'kind': 'scheduled',
    'status': status,
    'serviceDate': '2026-11-23',
    'routeId': west,
    'tripId': toyamaRef('trip-west-$trip'),
    'access': 'map',
    'scheduledStart': _iso(at(0)),
    'scheduledEnd': _iso(at(1140)),
    'tracked': true,
    'stale': false,
    'lastSeenAt': vehicleAt == null ? null : _iso(vehicleAt),
    'offRoute': false,
    'delayS': status == 'active' ? late : null,
    'vehicle': vehicleAt == null
        ? null
        : {'lon': 137.2141, 'lat': 36.6890, 'heading': 90, 'recordedAt': _iso(vehicleAt)},
    'atStartStop': null,
    if (stops)
      'stops': [
        for (var i = 0; i < ids.length; i++)
          {
            'sequence': _sequences[i],
            'stop': {'id': 'uuid-$i', 'ref': toyamaRef(ids[i])},
            'state': i < passed ? 'passed' : 'upcoming',
            'scheduledArrival': _iso(at(_arrive[i])),
            'scheduledDeparture': _iso(at(_leave[i])),
            'eta': late == null || i < passed || skipped.contains(i) || status == 'cancelled'
                ? null
                : _iso(at(_arrive[i] + late)),
            'arrivedAt': null,
            'departedAt': null,
            'passedAt': null,
            if (skipped.contains(i)) 'skipped': true,
          },
      ],
  };
}

/// [view]'s visit at its stop [place], as `GET /v1/live/stops/:ref` has it.
Json arrivalOf(Json view, int place) => {
  ...((view['stops'] as List)[place] as Map).cast<String, dynamic>()..remove('stop'),
  'tripInstanceId': view['id'],
  'tripId': view['tripId'],
  'kind': 'scheduled',
  'tripStatus': view['status'],
};

AreaData _area() => AreaData.fromJson(areaFile(realtime: true), version: 'v1');

/// The west route's trip-west-1 on the day of the tests.
TripRun _run(AreaData area) => departuresFrom(
  StopGroup.named(area, '西町'),
  toyama(10, 10),
).first.run;

typedef _App = ({AppState state, FakeEngine engine, FakeApi api, void Function(DateTime) at});

/// The app with the west route's stop 西町 followed.
Future<_App> _pump(
  WidgetTester tester, {
  DateTime? now,
  String language = 'en',
  bool realtime = true,
  bool follow = true,
  String mapStyleUrl = '',
}) async {
  var clock = now ?? toyama(10, 28);
  final api = FakeApi();
  final engine = FakeEngine();
  if (follow) {
    await api.createSubscription(Subscription(id: 'follow-1', operatorId: toyamaOp, stopId: nishicho, routeIds: [west]));
  }
  final state = await pumpApp(
    tester,
    api: api,
    engine: engine,
    language: language,
    mapStyleUrl: mapStyleUrl,
    clockSource: () => clock,
    areas: fakeAreas(FakeAreaSource(realtime: realtime)),
  );
  return (state: state, engine: engine, api: api, at: (DateTime t) => clock = t);
}

Future<void> _tell(WidgetTester tester, _App app, List<Json> views, {bool partial = false, List<String> removed = const []}) async {
  app.engine.streams.last.add(LiveStreamData(views, topic: topic, partial: partial, removed: removed));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _open(WidgetTester tester, Widget screen) async {
  unawaited(
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Takes the screen down, so no timer is left.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

Finder _text(String text) => find.textContaining(text, findRichText: true);

void main() {
  setUpAll(initTimeZones);

  group('the topic of an imported route', () {
    test('keeps the case of its ref, there and back', () {
      const ref = '1700000000000-Toyama:Route%20A';
      expect(const LiveTarget.route(ref).topic, 'route:$ref');
      final event = topicEvent('route', {'v': 1, 'topic': 'route:$ref', 'trips': const <Object>[]});
      expect((event! as LiveStreamData).topic, 'route:$ref');
    });

    testWidgets('is asked for a followed route of a publisher with live data only', (tester) async {
      final app = await _pump(tester);
      expect(app.engine.topicLists.last, contains(topic));
      expect(app.engine.topicLists.last, isNot(contains('route:${toyamaRef('route-east')}')));
      await _close(tester);
    });

    testWidgets('is not asked for when the publisher has none', (tester) async {
      final app = await _pump(tester, realtime: false);
      expect(app.engine.topicLists.expand((t) => t), isNot(contains(topic)));
      expect(app.engine.calls, isNot(contains(topic)));
      await _close(tester);
    });
  });

  group('visits', () {
    late Catalog catalog;
    late PublisherRuns runs;

    setUp(() {
      catalog = Catalog({
        'operators': [
          {'id': toyamaOp, 'name': {'ja': '富山市'}, 'timezone': 'Asia/Tokyo', 'source': 'import'},
        ],
        'routes': [
          {
            'id': west,
            'operator_id': toyamaOp,
            'name': {'ja': '西'},
            'trip_pattern': [
              {
                'id': '$west~0',
                'pattern_stop': [
                  for (var i = 0; i < 5; i++)
                    {
                      'stop_sequence': i + 1,
                      'stop_id': toyamaRef(_stops[i]),
                      'arrival_offset': _arrive[i],
                      'departure_offset': _leave[i],
                    },
                ],
                'trip': [
                  {'id': toyamaRef('trip-west-1'), 'start_time': 37800, 'service_calendar_id': 'cal'},
                ],
              },
            ],
          },
        ],
        'calendars': [
          {
            'id': 'cal',
            'operator_id': toyamaOp,
            'weekdays': 127,
            'start_date': '2026-04-01',
            'end_date': '2027-03-31',
          },
        ],
      });
      runs = PublisherRuns();
    });

    List<Visit> visits(Json view, DateTime now) {
      runs.replace(west, [view], now);
      final instances = runs.instances(catalog, now, streaming: (_) => true);
      final route = catalog.route(west)!;
      return [
        for (var i = 1; i <= 5; i++)
          visitsAt(
            catalog: catalog,
            route: route,
            pattern: route.patterns.single,
            sequence: i,
            instances: instances,
            now: now,
          ).single,
      ];
    }

    test('before the bus leaves: the expected time, late or not', () {
      final onTime = visits(run(status: 'planned'), toyama(10, 20));
      expect(onTime[1].kind, VisitKind.onTheWay);
      expect(onTime[1].time, toyama(10, 35));
      expect(onTime[1].tripPhase, TripPhase.notStarted);
      expect(onTime[1].timetableOnly, isFalse);
      expect(tripProgress(onTime[1], null, toyama(10, 20)), isNull);
      final late = visits(run(status: 'planned', late: 420), toyama(10, 20));
      expect(late[1].kind, VisitKind.delayed);
      expect(late[1].delay, const Duration(minutes: 7));
      // An early bus waits for its departure at the first stop.
      final early = visits(run(status: 'planned', late: -120), toyama(10, 20));
      expect(early[0].time!.isAtSameMomentAs(toyama(10, 30)), isTrue);
      expect(early[1].time, toyama(10, 33));
    });

    test('due but not there yet: now, never a time in the past', () {
      final now = toyama(10, 37);
      final v = visits(run(passed: 1), now);
      expect(v[1].kind, VisitKind.onTheWay);
      expect(v[1].time, now);
    });

    test('stops the bus has passed have no time; it stands between the last and the next', () {
      final now = toyama(10, 36);
      final v = visits(run(passed: 2), now);
      expect(v[1].kind, VisitKind.passed);
      expect(v[1].time, isNull);
      expect(v[1].timetableOnly, isFalse);
      expect(leftHow(v[1]), LeftHow.departed);
      expect(nextStopIndex(v), 2);
      final p = busProgress(v, now)!;
      expect(p.position, closeTo(1.5, 0.01));
      expect(p.estimate, isFalse);
    });

    test('late, and nobody says by how much: stops ahead are not gone by the clock', () {
      final now = toyama(10, 41);
      final v = visits(run(late: null, passed: 1), now);
      expect([for (final x in v) x.kind], [VisitKind.passed, for (var i = 0; i < 4; i++) VisitKind.scheduled]);
      expect(v[1].timetableOnly, isTrue);
      expect(v[1].overdue(now), isTrue);
      expect(nextStopIndex(v), 1);
      expect(busProgress(v, now)!.position, lessThan(1));
    });

    test('an expected time long past counts for nothing', () {
      final v = visits(run(passed: 1), toyama(10, 40));
      expect(v[1].kind, VisitKind.scheduled);
      expect(v[1].timetableOnly, isTrue);
    });

    test('a stop left out: said so, and never the next one', () {
      final now = toyama(10, 36);
      final v = visits(run(passed: 2, skipped: {2}), now);
      expect(v[2].kind, VisitKind.skipped);
      expect(v[2].time, isNull);
      expect(nextStopIndex(v), 3);
      final p = busProgress(v, now)!.position;
      expect(p, greaterThan(1));
      expect(p, lessThan(3));
    });

    test('cancelled, also without stops', () {
      expect(visits(run(status: 'cancelled'), toyama(10, 20)).map((v) => v.kind).toSet(), {VisitKind.cancelled});
      expect(
        visits(run(status: 'cancelled', stops: false), toyama(10, 20)).map((v) => v.kind).toSet(),
        {VisitKind.cancelled},
      );
    });

    test('only the position known: the times are the timetable, marked so; the bus is known', () {
      final v = visits(run(late: null, vehicleAt: toyama(10, 31)), toyama(10, 31));
      expect(v[1].timetableOnly, isTrue);
      expect(v[1].time!.isAtSameMomentAs(toyama(10, 35)), isTrue);
      expect(v[1].tracked!.live!.vehicle, isNotNull);
    });

    test('other stops than in the timetable on the phone: the timetable', () {
      final v = visits(run(late: 600, ids: _stops.reversed.toList()), toyama(10, 20));
      expect(v[1].timetableOnly, isTrue);
      final fewer = visits(run(late: 600, ids: _stops.sublist(0, 4)), toyama(10, 20));
      expect(fewer[1].timetableOnly, isTrue);
      // Far from now the engine tells no stops.
      expect(visits(run(stops: false), toyama(10, 20))[1].timetableOnly, isTrue);
    });

    test('nothing heard for a minute: gone; an older poll does not replace what the stream told', () {
      runs.replace(west, [run(late: 300)], toyama(10, 20));
      expect(runs.views(west, toyama(10, 21), streaming: false), hasLength(1));
      expect(runs.views(west, toyama(10, 21, 1), streaming: false), isEmpty);
      runs.replace(west, const [], toyama(10, 20, 5), asked: toyama(10, 19, 58));
      expect(runs.views(west, toyama(10, 20, 6), streaming: false), hasLength(1));
      runs.merge(west, const [], [run()['id'] as String], toyama(10, 20, 10));
      expect(runs.views(west, toyama(10, 20, 11), streaming: true), isEmpty);
    });
  });

  group('home', () {
    testWidgets('a followed ride: the expected time, live, with where the data is from', (tester) async {
      final app = await _pump(tester);
      expect(find.byKey(const ValueKey('card-timetable')), findsOneWidget);
      await _tell(tester, app, [run(status: 'planned', late: 420)]);
      expect(find.byKey(const ValueKey('card-timetable')), findsNothing);
      expect(find.byKey(const ValueKey('live-dot')), findsOneWidget);
      expect(_text('in 14 min'), findsOneWidget);
      expect(find.text('Should reach Nishicho around 10:42 (about 7 min late)'), findsOneWidget);
      expect(find.byKey(const ValueKey('open-data-info')), findsOneWidget);
      // Never on the phone's copy.
      expect(app.state.instances, hasLength(1));
      expect(app.state.store.readCache()!.instances, isEmpty);

      // Too old for the engine: the timetable again.
      await _tell(tester, app, const [], partial: true, removed: [run()['id'] as String]);
      expect(find.byKey(const ValueKey('card-timetable')), findsOneWidget);
      expect(_text('10:35'), findsWidgets);
      expect(_text('late'), findsNothing);
      await _close(tester);
    });

    testWidgets('cancelled, and a stop left out', (tester) async {
      final app = await _pump(tester);
      await _tell(tester, app, [run(status: 'cancelled')]);
      expect(find.text('Cancelled (10:35)'), findsOneWidget);
      await _tell(tester, app, [run(skipped: {1})]);
      expect(find.text('Does not stop here (10:35)'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('in Japanese', (tester) async {
      final app = await _pump(tester, language: 'ja');
      await _tell(tester, app, [run(skipped: {1})]);
      expect(find.text('この停留所には停まりません（10:35の便）'), findsOneWidget);
      expect(find.text('停まりません'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('no stream: the poll asks for it, and a lost connection ends in the timetable', (tester) async {
      final app = await _pump(tester);
      app.engine.routes[west] = [run(late: 420)];
      await tester.runAsync(app.state.refreshLive);
      await tester.pump();
      expect(app.engine.calls, contains('route:$west'));
      expect(find.byKey(const ValueKey('card-timetable')), findsNothing);
      app.engine.error = const EngineUnavailable('down');
      app.at(toyama(10, 30));
      await tester.runAsync(app.state.refreshLive);
      await tester.pump();
      expect(find.byKey(const ValueKey('card-timetable')), findsOneWidget);
      await _close(tester);
    });

    testWidgets('the engine has nothing on the route (switched off): the timetable, read once', (tester) async {
      final app = await _pump(tester);
      final loads = app.api.calls.where((c) => c == 'fetchCatalog').length;
      app.engine.calls.clear();
      app.engine.streams.last.add(LiveStreamGone(topic, 'not_found'));
      await tester.pump();
      await tester.runAsync(app.state.refreshLive);
      await tester.pump();
      expect(app.api.calls.where((c) => c == 'fetchCatalog').length, loads);
      expect(app.engine.calls, isNot(contains('route:$west')));
      expect(find.byKey(const ValueKey('card-timetable')), findsOneWidget);
      await _close(tester);
    });
  });

  group('route view', () {
    testWidgets('live times, a stop left out and where the bus is; then the timetable', (tester) async {
      final app = await _pump(tester, now: toyama(10, 38));
      await _tell(tester, app, [run(passed: 2, skipped: {2}, late: 300)]);
      await _open(tester, RouteScreen(routeId: west));
      expect(find.text('Live'), findsOneWidget);
      expect(_text('Running about 5 min late'), findsOneWidget);
      expect(_text('Between Nishicho and Sogawa'), findsOneWidget);
      // Follow mode is on without a map: all stops.
      await tester.tap(find.byKey(const Key('list-follow')));
      await tester.pump();
      expect(find.text('Does not stop here'), findsOneWidget);
      expect(find.text('Departed'), findsNWidgets(2));
      expect(find.text('10:35'), findsNothing, reason: 'nobody says when it was at Nishicho');

      await _tell(tester, app, const []);
      expect(find.text('Live'), findsNothing);
      expect(find.text('Timetable'), findsWidgets);
      expect(find.text('Does not stop here'), findsNothing);
      await _close(tester);
    });

    testWidgets('before the start: late already', (tester) async {
      final app = await _pump(tester, now: toyama(10, 25));
      await _open(tester, RouteScreen(routeId: west, tripKey: run()['id'] as String));
      await _tell(tester, app, [run(status: 'planned', late: 420)]);
      expect(find.text('Leaves at 10:37'), findsOneWidget);
      expect(find.text('Running about 7 min late'), findsOneWidget);
      expect(find.text('Live'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('a cancelled trip', (tester) async {
      final app = await _pump(tester, now: toyama(10, 25));
      await _open(tester, RouteScreen(routeId: west, tripKey: run()['id'] as String));
      await _tell(tester, app, [run(status: 'cancelled')]);
      expect(find.text('This trip is cancelled'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('the bus on the map, also when only its position is known', (tester) async {
      final app = await _pump(tester, now: toyama(10, 36), mapStyleUrl: 'https://example.org/style.json');
      await _open(tester, RouteScreen(routeId: west));
      RouteMap map() => tester.widget<RouteMap>(find.byType(RouteMap));
      expect(map().vehicle, isNull);
      await _tell(tester, app, [run(passed: 2, vehicleAt: toyama(10, 35))]);
      expect(map().tripInstanceId, run()['id']);
      expect(map().vehicle!.position.lat, 36.6890);
      expect(map().vehicleMaxAge, const Duration(minutes: 3));
      expect(map().estimate, isFalse);

      await _tell(tester, app, [run(late: null, vehicleAt: toyama(10, 35))]);
      expect(map().tripInstanceId, run()['id']);
      expect(map().vehicle, isNotNull);
      expect(find.text('Timetable'), findsWidgets);

      await _tell(tester, app, const []);
      expect(map().tripInstanceId, isNull);
      expect(map().vehicle, isNull);
      expect(map().estimate, isTrue);
      await _close(tester);
    });
  });

  group('stop view', () {
    test('late buses still to come are there, buses that left early are not', () {
      final stop = StopGroup.named(_area(), '西町');
      expect(livePoles(stop, toyama(10, 37)), [nishicho]);
      final late = liveDeparturesFrom(stop, toyama(10, 37), {
        nishicho: [arrivalOf(run(late: 420), 1), arrivalOf(run(trip: 2, status: 'cancelled'), 1)],
      });
      expect(late.first.departure.run.trip.id, toyamaRef('trip-west-1'));
      expect(late.first.live, isTrue);
      expect(late.first.time, toyama(10, 42));
      expect(late[1].cancelled, isTrue);
      expect(late[1].time, toyama(11, 5));
      final gone = liveDeparturesFrom(stop, toyama(10, 33), {
        nishicho: [arrivalOf(run(passed: 2, late: -180), 1)],
      });
      expect(gone.first.departure.run.trip.id, toyamaRef('trip-west-2'));
      expect(gone.first.visit, isNull);
    });

    test('a bus after midnight belongs to the day before', () {
      final area = _area();
      final stop = StopGroup.named(area, '西町');
      final now = toyama(0, 5);
      final d = departuresFrom(stop, now).first;
      expect(d.run.key, '${toyamaRef('trip-west-4')}@2026-11-22');
      final arrival = {
        ...arrivalOf(run(), 1),
        'tripInstanceId': d.run.key,
        'tripId': d.run.trip.id,
        'scheduledArrival': _iso(toyama(0, 15)),
        'scheduledDeparture': _iso(toyama(0, 15)),
        'eta': _iso(toyama(0, 21)),
      };
      final live = liveDeparturesFrom(stop, now, {nishicho: [arrival]}).first;
      expect(live.time, toyama(0, 21));
      expect(live.delay, const Duration(minutes: 6));
      // Another pass of the same bus (a loop) is not this one.
      final other = {...arrival, 'scheduledDeparture': _iso(toyama(0, 40))};
      expect(liveDeparturesFrom(stop, now, {nishicho: [other]}).first.visit, isNull);
    });

    test('a planned wait at the stop makes up for a late arrival', () {
      final stop = StopGroup.named(_area(), 'グランドプラザ前');
      final d = liveDeparturesFrom(stop, toyama(10, 30), {
        toyamaRef('stop-grand'): [arrivalOf(run(late: 200), 2)],
      }).first;
      // Planned 10:37 to 10:38, there at 10:40:20.
      expect(d.time, toyama(10, 40, 20));
      expect(d.delay, const Duration(minutes: 2, seconds: 20));
      expect(d.late, isFalse);
    });

    testWidgets('the first answer is empty: asked again soon, then seldom', (tester) async {
      final app = await _pump(tester, follow: false);
      int asked() => app.engine.calls.where((c) => c == 'stop:$nishicho').length;
      app.engine.stops[nishicho] = [];
      await _open(tester, StopDeparturesScreen(stop: StopGroup.named(app.state.areas.areas.single, '西町')));
      expect(asked(), 1);
      expect(find.byType(TimetableBadge), findsOneWidget);
      app.engine.stops[nishicho] = [arrivalOf(run(status: 'planned', late: 420), 1)];
      await tester.pump(const Duration(seconds: 9));
      await tester.pump();
      expect(asked(), 2);
      expect(find.byKey(const ValueKey('stop-live')), findsOneWidget);
      app.engine.stops.clear();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 30));
      }
      final before = asked();
      await tester.pump(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 30));
      expect(asked(), before);
      app.at(toyama(10, 31));
      await tester.pump(const Duration(seconds: 30));
      expect(asked(), before + 1);
      await _close(tester);
    });

    test('nobody is asked where no publisher has live data', () {
      final area = AreaData.fromJson(areaFile(), version: 'v1');
      expect(livePoles(StopGroup.named(area, '西町'), toyama(10, 37)), isEmpty);
    });

    testWidgets('expected times, cancelled and left out; back to the timetable when nothing comes', (tester) async {
      final app = await _pump(tester, follow: false);
      app.engine.stops[nishicho] = [
        arrivalOf(run(status: 'planned', late: 420), 1),
        arrivalOf(run(trip: 2, status: 'cancelled'), 1),
      ];
      await _open(tester, StopDeparturesScreen(stop: StopGroup.named(app.state.areas.areas.single, '西町')));
      expect(app.engine.calls, contains('stop:$nishicho'));
      expect(find.byKey(const ValueKey('stop-live')), findsOneWidget);
      expect(find.text('10:42'), findsOneWidget);
      expect(_text('~7 min late'), findsOneWidget);
      expect(_text('Cancelled · '), findsOneWidget);

      app.engine.stops[nishicho] = [arrivalOf(run(skipped: {1}), 1)];
      app.at(toyama(10, 29));
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(_text('Does not stop here · '), findsOneWidget);

      app.engine.error = const EngineUnavailable('down');
      app.at(toyama(10, 31));
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(find.byKey(const ValueKey('stop-live')), findsNothing);
      expect(find.byType(TimetableBadge), findsOneWidget);
      expect(find.text('10:35'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('covered by another screen nothing is asked', (tester) async {
      final app = await _pump(tester, follow: false);
      final area = app.state.areas.areas.single;
      await _open(tester, StopDeparturesScreen(stop: StopGroup.named(area, '西町')));
      await _open(tester, const SizedBox());
      app.engine.calls.clear();
      await tester.pump(const Duration(minutes: 2));
      expect(app.engine.calls.where((c) => c.startsWith('stop:')), isEmpty);
      await _close(tester);
    });
  });

  group('the page of one bus', () {
    test('found by its trip and day; with other stops only a cancellation counts', () {
      final r = _run(_area());
      final now = toyama(10, 20);
      final live = RideLive.find(r, [run(trip: 2), run(late: 420, status: 'planned')], now)!;
      expect(live.visitAt(1, now).time, toyama(10, 42));
      expect(live.knows(live.visitAt(1, now)), isTrue);
      expect(RideLive.find(r, [run(ids: _stops.sublist(1))], now), isNull);
      expect(RideLive.find(r, [run(ids: _stops.sublist(1), status: 'cancelled')], now)!.cancelled, isTrue);
    });

    testWidgets('live before it leaves, left out, and the timetable again', (tester) async {
      final app = await _pump(tester, follow: false);
      final ride = Ride(_run(app.state.areas.areas.single), 1, 3);
      await _open(tester, RideDetailScreen(ride: ride));
      expect(app.engine.topicLists.last, contains(topic));
      expect(find.byKey(const ValueKey('ride-live')), findsNothing);
      await _tell(tester, app, [run(status: 'planned', late: 420)]);
      expect(find.byKey(const ValueKey('ride-live')), findsOneWidget);
      expect(find.text('Should reach Nishicho around 10:42 (about 7 min late)'), findsOneWidget);

      await _tell(tester, app, [run(skipped: {3})]);
      expect(find.byKey(const ValueKey('ride-alight-skipped')), findsOneWidget);
      // Also when the publisher tells no times.
      await _tell(tester, app, [run(late: null, skipped: {3})]);
      expect(find.byKey(const ValueKey('ride-alight-skipped')), findsOneWidget);
      expect(find.textContaining('No expected times'), findsNothing);
      await _tell(tester, app, [run(skipped: {1})]);
      expect(find.text('This bus does not stop at Nishicho'), findsOneWidget);

      await _tell(tester, app, const []);
      expect(find.byKey(const ValueKey('ride-live')), findsNothing);
      expect(find.byType(TimetableBadge), findsOneWidget);
      await _close(tester);
    });
  });
}
