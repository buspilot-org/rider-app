// Where a timetable-only bus should be (rider-app#80; internal
// stop-lifecycle.md, D7 and D10): by time between the stops, held at a stop
// until that stop is gone (15 s after its departure), on the map along the
// shape or straight, hollow; follow mode for it as for a live bus.

import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/data/line_geometry.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/route_progress.dart';
import 'package:buspilot_rider/src/ui/route_map.dart';
import 'package:buspilot_rider/src/ui/stop_timeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'after_midnight_test.dart' show jst, lateCatalog, late2430;
import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// 2026-11-23 hh:mm in Kobe (a Monday).
DateTime kobe(int h, int m, [int s = 0]) => DateTime.utc(2026, 11, 23, h - 9, m, s);

/// The visits of trip [tripId] (on [day], if given) at every stop of the
/// only pattern of [catalog], at [now], as the route screen gets them.
List<Visit?> tripVisits(
  Catalog catalog,
  String tripId,
  DateTime now, {
  String? day,
  List<TripInstance> instances = const [],
}) {
  final route = catalog.routes.single;
  final pattern = route.patterns.single;
  return [
    for (final s in pattern.stops)
      visitsAt(
        catalog: catalog,
        route: route,
        pattern: pattern,
        sequence: s.sequence,
        instances: instances,
        now: now,
      ).where((v) => v.trip?.id == tripId && (day == null || formatDate(v.serviceDay!) == day)).firstOrNull,
  ];
}

/// A timetable-only visit arriving at [arr] (leaving at [dep]) as
/// visitsAt makes it at [now]: gone 15 s after it leaves.
Visit _tv(DateTime arr, DateTime now, {DateTime? dep, bool origin = false, bool terminal = false}) {
  final leaves = terminal ? arr : (dep ?? arr);
  return Visit(
    kind: now.isAfter(leaves.add(timetableGoneAfter)) ? VisitKind.passed : VisitKind.scheduled,
    scheduled: arr,
    time: origin ? leaves : arr,
    departure: dep,
    origin: origin,
    terminal: terminal,
  );
}

void main() {
  setUpAll(initTimeZones);

  group('timetable position (#80)', () {
    // The demo pattern by the 07:30 trip: Shin-Kobe 07:30, Kitano-zaka
    // 07:35, Sannomiya 07:39, Motomachi 07:45, Kitano-zaka 07:51, School
    // 07:55. No trip instance: timetable only.
    final catalog = Catalog(demoCatalog());
    BusProgress? at(DateTime now) => timetableProgress(tripVisits(catalog, trip0730, now), now);

    test('nothing before the first departure', () {
      expect(at(kobe(7, 29)), isNull);
      expect(busProgress(tripVisits(catalog, trip0730, kobe(7, 29)), kobe(7, 29)), isNull);
    });

    test('at the first stop from its departure until it is gone, then on by time', () {
      final start = at(kobe(7, 30))!;
      expect(start.position, 0);
      expect(start.atStop, isTrue);
      expect(start.estimate, isTrue);
      // Held: the list still says 「時刻表では まもなく出発」.
      expect(at(kobe(7, 30, 10))!.position, 0);
      // Gone at 07:30:15; at Kitano-zaka at 07:35 by the timetable.
      final moving = at(kobe(7, 32, 30))!;
      expect(moving.atStop, isFalse);
      expect(moving.from, 0);
      expect(moving.share, closeTo(135 / 285, 0.001));
      expect(at(kobe(7, 34))!.share, closeTo(225 / 285, 0.001));
    });

    test('waits at a stop until it is gone (D10), so list and dot agree', () {
      for (final now in [kobe(7, 35), kobe(7, 35, 5), kobe(7, 35, 15)]) {
        final visits = tripVisits(catalog, trip0730, now);
        final p = timetableProgress(visits, now)!;
        expect(p.position, 1, reason: '$now');
        expect(p.atStop, isTrue);
        // The stop is not gone in the list either: it is the next stop.
        expect(visits[1]!.kind, isNot(VisitKind.passed));
        expect(nextStopIndex(visits), 1);
      }
      // 07:35:16: Kitano-zaka is gone, the bus moves on to Sannomiya (07:39).
      final p = at(kobe(7, 37))!;
      expect(p.from, 1);
      expect(p.share, closeTo(105 / 225, 0.001));
    });

    test('the second pass at the same stop is its own place', () {
      // Motomachi 07:45 is gone at 07:45:15; Kitano-zaka again at 07:51.
      final p = at(kobe(7, 49))!;
      expect(p.from, 3);
      expect(p.share, closeTo(225 / 345, 0.001));
    });

    test('at the last stop until 15 s after its arrival, then over', () {
      final last = at(kobe(7, 55))!;
      expect(last.position, 5);
      expect(last.atStop, isTrue);
      expect(at(kobe(7, 55, 10)), isNotNull);
      expect(at(kobe(7, 56)), isNull);
      // Over: the whole line is behind it.
      final rows = [
        for (final v in tripVisits(catalog, trip0730, kobe(7, 58))) (name: '', visit: v, followed: false, paused: false),
      ];
      expect(travelledPosition(rows, kobe(7, 58)), 6);
    });

    test('a short hop: a stop due before the one behind is gone is reached at once', () {
      final now = kobe(10, 0, 20);
      final visits = [
        _tv(kobe(10, 0), now, origin: true),
        // Due at 10:00:10, but the first stop is gone only at 10:00:15.
        _tv(kobe(10, 0, 10), now),
        _tv(kobe(10, 6), now, terminal: true),
      ];
      final p = timetableProgress(visits, now)!;
      expect(p.position, 1);
      expect(p.atStop, isTrue);
    });

    test('a timing stop: at the stop from its arrival to 15 s after its departure', () {
      List<Visit> visits(DateTime now) => [
        _tv(kobe(10, 0), now, origin: true),
        _tv(kobe(10, 10), now, dep: kobe(10, 15)),
        _tv(kobe(10, 25), now, terminal: true),
      ];
      for (final now in [kobe(10, 10), kobe(10, 14), kobe(10, 15, 15)]) {
        expect(timetableProgress(visits(now), now)!.position, 1, reason: '$now');
      }
      // Gone at 10:15:15, at the last stop at 10:25.
      final p = timetableProgress(visits(kobe(10, 20, 15)), kobe(10, 20, 15))!;
      expect(p.from, 1);
      expect(p.share, closeTo(300 / 585, 0.001));
    });

    test('a loop: back at the first stop, as its last pass', () {
      // A → B → C → A.
      List<Visit> loop(DateTime now) => [
        _tv(kobe(9, 0), now, origin: true),
        _tv(kobe(9, 10), now),
        _tv(kobe(9, 20), now),
        _tv(kobe(9, 30), now, terminal: true),
      ];
      expect(timetableProgress(loop(kobe(9, 0)), kobe(9, 0))!.position, 0);
      final back = timetableProgress(loop(kobe(9, 30, 5)), kobe(9, 30, 5))!;
      expect(back.position, 3);
      expect(back.atStop, isTrue);
      expect(timetableProgress(loop(kobe(9, 31)), kobe(9, 31)), isNull);
    });

    test("after midnight: last night's 24:30 trip runs at 00:40, on its service day", () {
      // The demo pattern at 24:30 on 2026-11-24: Kitano-zaka 00:35 (gone
      // 00:37), Sannomiya 00:39, Motomachi 00:45.
      final late = lateCatalog();
      final now = jst(25, 0, 42);
      final visits = tripVisits(late, late2430, now, day: '2026-11-24');
      expect(visits.every((v) => v != null), isTrue);
      final p = timetableProgress(visits, now)!;
      // Sannomiya (00:39) is gone at 00:39:15: between Sannomiya and Motomachi.
      expect(p.from, 2);
      expect(p.share, closeTo(165 / 345, 0.001));
      // Tonight's run of the same trip has not started.
      expect(timetableProgress(tripVisits(late, late2430, now, day: '2026-11-25'), now), isNull);
    });

    test('no estimate for a trip with a trip instance (D7)', () {
      final planned = [
        TripInstance(instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'planned')),
      ];
      final now = kobe(7, 38);
      final visits = tripVisits(catalog, trip0730, now, instances: planned);
      expect(visits.first!.timetableOnly, isFalse);
      expect(timetableProgress(visits, now), isNull);
      expect(busProgress(visits, now), isNull);
    });
  });

  group('estimated place on the map', () {
    const a = LngLat(135.0, 34.0), b = LngLat(135.01, 34.0), c = LngLat(135.01, 34.01);

    test('straight between the stops without a shape', () {
      final p = estimatedPosition(travelled: 0.25, stops: const [a, b, c])!;
      expect(p.lng, closeTo(135.0025, 1e-9));
      expect(p.lat, closeTo(34.0, 1e-9));
      expect(estimatedPosition(travelled: 1, stops: const [a, b, c]), b);
      expect(estimatedPosition(travelled: 2, stops: const [a, b, c]), c);
      expect(estimatedPosition(travelled: -1, stops: const [a, b, c]), isNull);
      // The trip is over (past the last stop): no bus.
      expect(estimatedPosition(travelled: 3, stops: const [a, b, c]), isNull);
      // The stop it comes from has no place: no bus.
      expect(estimatedPosition(travelled: 0.5, stops: const [null, b, c]), isNull);
    });

    test('along the shape between the stops placed on it', () {
      // The shape bends: a → (135.0, 34.01) → c. B is not on it.
      final line = MeasuredLine(const [a, LngLat(135.0, 34.01), c]);
      final measures = line.measureStops(const [a, c]);
      final half = estimatedPosition(travelled: 0.5, stops: const [a, c], line: line, stopMeasures: measures)!;
      // Half the way along the shape is near its corner, on the first leg,
      // not in the straight middle (135.005, 34.005).
      expect(half.lng, closeTo(135.0, 1e-6));
      expect(half.lat, greaterThan(34.009));
    });
  });

  group('route screen (#80)', () {
    Future<void> openRoute(WidgetTester tester, DateTime now, {String lang = 'en'}) async {
      await pumpApp(tester, api: FakeApi(joined: true), now: now, language: lang);
      await tester.tap(find.text(lang == 'ja' ? '朝便A' : 'Morning route A'));
      await tester.pumpAndSettle();
    }

    Iterable<StopTimelineRow> rows(WidgetTester tester) =>
        tester.widgetList<StopTimelineRow>(find.byType(StopTimelineRow));

    testWidgets('running by the timetable: where the bus should be, hollow, in plain words', (tester) async {
      await openRoute(tester, kobe(7, 38));
      expect(find.text('Between Kitano-zaka and Sannomiya now (estimate)'), findsOneWidget);
      expect(find.text('Sannomiya in 1 min'), findsNothing);
      expect(find.text('Sannomiya due now'), findsOneWidget);
      // The hollow bus in the list, never the live look.
      expect(rows(tester).every((r) => r.estimate), isTrue);
      expect(rows(tester).first.travelled, closeTo(1 + 165 / 225, 0.001));
    });

    testWidgets('held at a stop until it is gone', (tester) async {
      await openRoute(tester, kobe(7, 39, 10));
      // Sannomiya 07:39 is gone at 07:39:15 only.
      expect(find.text('At Sannomiya now (estimate)'), findsOneWidget);
      // The headline names the stop; the detail looks on to the next one.
      expect(find.text('Sannomiya due now'), findsNothing);
      expect(find.text('Motomachi in 6 min'), findsOneWidget);
      // 07:42: gone, on to Motomachi (07:45).
      await openRoute(tester, kobe(7, 42));
      expect(find.text('Between Sannomiya and Motomachi now (estimate)'), findsOneWidget);
      expect(find.text('Motomachi due now'), findsOneWidget);
    });

    testWidgets('ja: 時刻表では いま…', (tester) async {
      await openRoute(tester, kobe(7, 47, 30), lang: 'ja');
      expect(find.text('いま元町と北野坂の間（目安）'), findsOneWidget);
      expect(find.text('北野坂まで あと4分'), findsOneWidget);
      await openRoute(tester, kobe(7, 30), lang: 'ja');
      expect(find.text('いま新神戸駅に停車中（目安）'), findsOneWidget);
      expect(find.text('北野坂まで あと5分'), findsOneWidget);
    });

    testWidgets('stops gone by the timetable go to the map muted (#101)', (tester) async {
      final api = FakeApi(joined: true)..routeVisibility = 'public';
      await pumpApp(tester, api: api, now: kobe(7, 42), mapStyleUrl: 'https://tiles.example/style.json');
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
      // 07:42: Sannomiya (07:39) is gone, Motomachi (07:45) is not.
      final passed = tester.widget<RouteMap>(find.byType(RouteMap)).passedSequences;
      expect(passed, containsAll([1, 2, 3]));
      expect(passed, isNot(contains(4)));
    });

    testWidgets('before the start and after the trip: no estimate', (tester) async {
      await openRoute(tester, kobe(7, 20));
      expect(find.text('Leaves at 07:30'), findsOneWidget);
      // The timetable look (dashed, nothing travelled), but no bus yet.
      expect(rows(tester).first.travelled, lessThan(0));
      expect(find.byKey(const Key('list-follow')), findsNothing);
    });

    testWidgets('follow mode: the compact list near the estimated bus, one tap on and off', (tester) async {
      // 07:30:10: at the first stop by the timetable.
      await openRoute(tester, kobe(7, 30, 10));
      // No map on screen: follow mode is on, as for a live bus: the stops
      // near the bus and the last stop, the others folded.
      final toggle = find.byKey(const Key('list-follow'));
      expect(toggle, findsOneWidget);
      expect(find.text('All stops'), findsOneWidget);
      expect(find.byKey(const ValueKey('gap-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('stop-4')), findsNothing);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Near the bus only'), findsOneWidget);
      expect(find.byKey(const ValueKey('gap-2')), findsNothing);
      expect(find.byKey(const ValueKey('stop-4')), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gap-2')), findsOneWidget);
    });

    testWidgets('a planned Buspilot trip gets no estimate (D7)', (tester) async {
      final api = FakeApi(
        joined: true,
        instances: [instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'planned')],
      );
      await pumpApp(tester, api: api, now: kobe(7, 38));
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
      expect(rows(tester).any((r) => r.estimate), isFalse);
      expect(find.textContaining('By the timetable'), findsNothing);
    });
  });
}
