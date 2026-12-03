import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/data/line_geometry.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/route_progress.dart';
import 'package:buspilot_rider/src/l10n/app_localizations.dart';
import 'package:buspilot_rider/src/ui/route_map.dart';
import 'package:buspilot_rider/src/ui/stop_card.dart' show stopStatus;
import 'package:buspilot_rider/src/ui/stop_timeline.dart' show RouteStatusLine, nextStopLabel;
import 'package:buspilot_rider/src/ui/theme.dart' show buildTheme;
import 'package:buspilot_rider/src/ui/widgets.dart' show visitText;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

DateTime kobe(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

Visit _v(VisitKind kind, DateTime? time, {String status = 'active', Json? ev}) => Visit(
  kind: kind,
  scheduled: time,
  time: time,
  instance: TripInstance({'id': 'i', 'service_date': '2026-11-23', 'status': status}),
  event: ev == null ? null : StopEvent(ev),
);

void main() {
  setUpAll(initTimeZones);

  group('bus progress', () {
    test('between two stops by time, at a stop, not yet at the first stop', () {
      final visits = [
        _v(VisitKind.passed, kobe(7, 30)),
        _v(VisitKind.onTheWay, kobe(7, 40)),
        _v(VisitKind.onTheWay, kobe(7, 50)),
      ];
      final p = busProgress(visits, kobe(7, 34))!;
      expect(p.from, 0);
      expect(p.share, closeTo(0.4, 0.001));
      expect(p.atStop, isFalse);
      // A late bus never looks like it is at the next stop.
      expect(busProgress(visits, kobe(7, 45))!.share, 0.9);

      final at = busProgress([_v(VisitKind.passed, kobe(7, 30)), _v(VisitKind.atStop, kobe(7, 39))], kobe(7, 40))!;
      expect(at.position, 1);
      expect(at.atStop, isTrue);

      expect(busProgress([_v(VisitKind.onTheWay, kobe(7, 45))], kobe(7, 40)), isNull);
      expect(busProgress([_v(VisitKind.passed, kobe(7, 30), status: 'completed')], kobe(7, 40)), isNull);
    });

    test('the next stop comes after the last stop the bus reached', () {
      final visits = [
        _v(VisitKind.passed, kobe(7, 30), ev: event(1, 'departed')),
        // No event for this stop although the bus is past it.
        _v(VisitKind.onTheWay, kobe(7, 35)),
        _v(VisitKind.passed, kobe(7, 38), ev: event(3, 'departed')),
        _v(VisitKind.onTheWay, kobe(7, 45), ev: event(4, 'upcoming')),
      ];
      expect(nextStopIndex(visits), 3);
      // Timetable only (no events): passed by time counts.
      expect(nextStopIndex([_v(VisitKind.passed, kobe(7, 30)), _v(VisitKind.scheduled, kobe(7, 45))]), 1);
    });

    test('departed where the bus stood, passed where it did not stop', () {
      expect(leftHow(_v(VisitKind.passed, null, ev: event(1, 'departed'))), LeftHow.departed);
      expect(leftHow(_v(VisitKind.passed, null, ev: event(1, 'passed'))), LeftHow.passedBy);
      expect(leftHow(_v(VisitKind.passed, null, ev: event(1, 'passed', arrived: kobe(7, 30)))), LeftHow.departed);
      expect(leftHow(_v(VisitKind.passed, null)), LeftHow.unknown);
      // The last stop: arrived, also where the engine marked it departed.
      final last = Visit(
        kind: VisitKind.passed,
        scheduled: null,
        time: null,
        event: StopEvent(event(6, 'departed', arrived: kobe(7, 55), departed: kobe(7, 56))),
        terminal: true,
        instance: TripInstance(instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'completed')),
      );
      expect(leftHow(last), LeftHow.arrived);
      // Timetable only (no trip instance): we cannot know it arrived.
      expect(leftHow(Visit(kind: VisitKind.passed, scheduled: null, time: null, terminal: true)), LeftHow.unknown);
    });
  });

  group('timetable-only status (#78)', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final ja = lookupAppLocalizations(const Locale('ja'));

    /// The demo pattern (07:30 trip: stops at +0, +5, +9, +15, +21, +25
    /// min), with departures after the arrival where given (seconds after
    /// the start) and, for a loop, the first stop again at the end.
    Catalog catalogWith({Map<int, int> departures = const {}, bool loop = false}) {
      final json = demoCatalog();
      final pattern = ((json['routes'] as List).first['trip_pattern'] as List).first as Json;
      final stops = (pattern['pattern_stop'] as List).cast<Json>();
      for (final s in stops) {
        final d = departures[s['stop_sequence']];
        if (d != null) s['departure_offset'] = d;
      }
      if (loop) stops.last['stop_id'] = stops.first['stop_id'];
      return Catalog(json);
    }

    Visit visitAt(Catalog catalog, int sequence, DateTime now, {List<TripInstance> instances = const []}) {
      final route = catalog.routes.single;
      final pattern = route.patterns.single;
      return visitsAt(
        catalog: catalog,
        route: route,
        pattern: pattern,
        sequence: sequence,
        instances: instances,
        now: now,
      ).first; // the 07:30 trip
    }

    DateTime at(int h, int m, [int s = 0]) => kobe(h, m).add(Duration(seconds: s));

    test('a timetable stop is passed 15 s after its departure (#99), not 15 min', () {
      // Sannomiya: arrives 07:39, leaves 07:40.
      final catalog = catalogWith(departures: {3: 600});
      expect(visitAt(catalog, 3, at(7, 40, 14)).kind, VisitKind.scheduled);
      final gone = visitAt(catalog, 3, at(7, 40, 16));
      expect(gone.kind, VisitKind.passed);
      expect(gone.time!.isAtSameMomentAs(kobe(7, 39)), isTrue);
      // Without a departure in the data: 15 s after the arrival.
      expect(visitAt(catalogWith(), 3, at(7, 39, 14)).kind, VisitKind.scheduled);
      expect(visitAt(catalogWith(), 3, at(7, 39, 16)).kind, VisitKind.passed);
      expect(timetableGoneAfter, const Duration(seconds: 15));
    });

    test('a planned trip with an instance but no live data keeps 15 min', () {
      final catalog = catalogWith(departures: {3: 600});
      final planned = [
        TripInstance(instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'planned')),
      ];
      expect(visitAt(catalog, 3, at(7, 50), instances: planned).kind, VisitKind.scheduled);
      expect(visitAt(catalog, 3, at(7, 54, 1), instances: planned).kind, VisitKind.passed);
      // Live behaviour unchanged: an active trip without an event is on its way.
      final active = [
        TripInstance(instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'active')),
      ];
      expect(visitAt(catalog, 3, at(7, 58), instances: active).kind, VisitKind.onTheWay);
    });

    test('a time in the past never says arriving or due', () {
      final catalog = catalogWith(departures: {3: 600});
      for (final now in [at(7, 39), at(7, 39, 30), at(7, 40), at(7, 40, 15)]) {
        final v = visitAt(catalog, 3, now);
        expect(v.kind, VisitKind.scheduled);
        final label = nextStopLabel(en, v, v.time!, '07:39', now);
        expect(label, 'Due now · 07:39');
        expect(nextStopLabel(ja, v, v.time!, '07:39', now), 'まもなく · 07:39');
        expect(stopStatus(v, now), isNull);
      }
      // Still ahead, within 3 min (D2): soon, by the timetable (#79).
      for (final now in [at(7, 36), at(7, 38, 30)]) {
        final soon = visitAt(catalog, 3, now);
        expect(nextStopLabel(en, soon, soon.time!, '07:39', now), 'Due now · 07:39');
        expect(nextStopLabel(ja, soon, soon.time!, '07:39', now), 'まもなく · 07:39');
      }
      // Further ahead: the countdown by the timetable.
      final coming = visitAt(catalog, 3, at(7, 35));
      expect(nextStopLabel(en, coming, coming.time!, '07:39', at(7, 35)), 'In 4 min · 07:39');
      expect(nextStopLabel(ja, coming, coming.time!, '07:39', at(7, 35)), 'あと4分 · 07:39');
      // A planned trip waiting for its bus: only the timetable time.
      final planned = [
        TripInstance(instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'planned')),
      ];
      final late = visitAt(catalog, 3, at(7, 50), instances: planned);
      expect(nextStopLabel(en, late, late.time!, '07:39', at(7, 50)), '07:39 by the timetable');
      expect(nextStopLabel(ja, late, late.time!, '07:39', at(7, 50)), '時刻表では 07:39');
    });

    test('the first stop departs: its departure time and departure wording', () {
      // Shin-Kobe: the bus waits a minute, leaves 07:31.
      final catalog = catalogWith(departures: {1: 60});
      final v = visitAt(catalog, 1, at(7, 20));
      expect(v.origin, isTrue);
      expect(v.terminal, isFalse);
      expect(v.time!.isAtSameMomentAs(kobe(7, 31)), isTrue);
      expect(nextStopLabel(en, v, v.time!, '07:31', at(7, 20)), 'In 11 min · Departs 07:31');
      expect(nextStopLabel(ja, v, v.time!, '07:31', at(7, 20)), 'あと11分 · 07:31 発');
      for (final now in [at(7, 28), at(7, 30, 30)]) {
        expect(nextStopLabel(en, v, v.time!, '07:31', now), 'Departing now · 07:31');
        expect(nextStopLabel(ja, v, v.time!, '07:31', now), 'まもなく出発 · 07:31');
      }
      final now = visitAt(catalog, 1, at(7, 31, 10));
      expect(nextStopLabel(en, now, now.time!, '07:31', at(7, 31, 10)), 'Departing now · 07:31');
      expect(nextStopLabel(ja, now, now.time!, '07:31', at(7, 31, 10)), 'まもなく出発 · 07:31');
      expect(visitAt(catalog, 1, at(7, 31, 16)).kind, VisitKind.passed);
      expect(en.statusEtaDepartSoon('Shin-Kobe Station'), 'Departs from Shin-Kobe Station soon');
      expect(ja.statusEtaDepartSoon('新神戸駅'), 'まもなく新神戸駅を出発します');
    });

    test('the last stop arrives: arrival wording and arrival time', () {
      // School: arrives 07:55; a departure there does not count.
      final catalog = catalogWith(departures: {6: 1800});
      final v = visitAt(catalog, 6, at(7, 54, 30));
      expect(v.terminal, isTrue);
      expect(v.origin, isFalse);
      expect(nextStopLabel(en, v, v.time!, '07:55', at(7, 54, 30)), 'Due now · 07:55');
      expect(nextStopLabel(ja, v, v.time!, '07:55', at(7, 54, 30)), 'まもなく · 07:55');
      expect(visitAt(catalog, 6, at(7, 55, 14)).kind, isNot(VisitKind.passed));
      expect(visitAt(catalog, 6, at(7, 55, 16)).kind, VisitKind.passed);
      // Gone: grey without a label, never "arrived" (#79).
      expect(leftHow(visitAt(catalog, 6, at(7, 58))), LeftHow.unknown);
    });

    /// Pumps [child] built with a context in [lang], as the app does.
    Future<void> pumpIn(WidgetTester tester, String lang, Widget Function(BuildContext) child) => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: Scaffold(body: Builder(builder: child)),
      ),
    );

    testWidgets('home card text: past times and the first stop', (tester) async {
      final catalog = catalogWith(departures: {1: 60, 3: 600});
      final op = catalog.operator(opId);
      final cases = <(int, DateTime, String, String)>[
        // Sannomiya 07:39, leaves 07:40: due now by the timetable, never arriving.
        (3, at(7, 40, 10), '07:39 · now by the timetable', '07:39 · 時刻表では まもなく'),
        // Shin-Kobe leaves 07:31.
        (1, at(7, 20), 'Departs 07:31 · in 11 min', '07:31 発 · あと11分'),
        (1, at(7, 31, 10), 'Departs 07:31 · now by the timetable', '07:31 発 · 時刻表では まもなく'),
        // Within 3 min (D2): soon by the timetable.
        (3, at(7, 36), '07:39 · now by the timetable', '07:39 · 時刻表では まもなく'),
        // Gone, no more buses today: the last bus by the timetable, its
        // departure (D14), never 通過 or 出発済み.
        (1, at(7, 40), 'Last bus today: 07:31 by the timetable', '今日の最終: 時刻表では 07:31 発'),
        (3, at(7, 50), 'Last bus today: 07:40 by the timetable', '今日の最終: 時刻表では 07:40 発'),
        // The last stop: its arrival (着).
        (6, at(8, 0), 'Last bus today: arr. 07:55 by the timetable', '今日の最終: 時刻表では 07:55 着'),
      ];
      for (final (lang, pick) in [('en', 2), ('ja', 3)]) {
        final texts = <String>[];
        await pumpIn(tester, lang, (context) {
          texts
            ..clear()
            ..addAll([for (final c in cases) visitText(context, visitAt(catalog, c.$1, c.$2), op, c.$2)]);
          return const SizedBox();
        });
        expect(texts, [for (final c in cases) pick == 2 ? c.$3 : c.$4]);
      }
    });

    testWidgets('status line before the start: the departure from the first stop', (tester) async {
      // Shin-Kobe: arrives 07:30, leaves 07:31.
      final catalog = catalogWith(departures: {1: 60});
      final op = catalog.operator(opId);
      final pattern = catalog.routes.single.patterns.single;
      final now = at(7, 0);
      await pumpIn(
        tester,
        'en',
        (_) => RouteStatusLine(
          stops: [
            for (final s in pattern.stops)
              (name: s.stopId, visit: visitAt(catalog, s.sequence, now), followed: false, paused: false),
          ],
          operator: op,
          now: now,
        ),
      );
      expect(find.text('Leaves at 07:31'), findsOneWidget);
    });

    test('a loop: departs at the start of the trip, arrives at its end', () {
      final catalog = catalogWith(loop: true);
      final start = visitAt(catalog, 1, at(7, 29, 30));
      final end = visitAt(catalog, 6, at(7, 54, 30));
      expect((start.origin, start.terminal), (true, false));
      expect((end.origin, end.terminal), (false, true));
      expect(nextStopLabel(en, start, start.time!, '07:30', at(7, 29, 30)), 'Departing now · 07:30');
      expect(nextStopLabel(en, end, end.time!, '07:55', at(7, 54, 30)), 'Due now · 07:55');
      // Same stop, two passes: the first is gone, the last still to come.
      expect(visitAt(catalog, 1, at(7, 40)).kind, VisitKind.passed);
      expect(visitAt(catalog, 6, at(7, 40)).kind, VisitKind.scheduled);
    });
  });

  group('compact list', () {
    test('previous, next two, terminal and followed stops; gaps collapse', () {
      String show(List<CompactRow> rows) =>
          rows.map((r) => r.stop?.toString() ?? '[${r.from}-${r.to}]').join(' ');
      // 12 stops, bus between 4 and 5, rider follows 9.
      expect(show(compactStops(count: 12, travelled: 4.3, next: 5, followed: {9})), '[0-3] 4 5 6 [7-8] 9 10 11');
      // A run of one stop is shown as the stop.
      expect(show(compactStops(count: 12, travelled: 4.3, next: 5, followed: {8})), '[0-3] 4 5 6 7 8 [9-10] 11');
      // Before the first stop; an opened gap.
      expect(show(compactStops(count: 8, travelled: -1, next: 0, followed: {}, revealed: {2, 3, 4, 5, 6})), '0 1 2 3 4 5 6 7');
      // Opened stops stay open as the bus moves on.
      expect(show(compactStops(count: 12, travelled: 2.5, next: 3, followed: {}, revealed: {6, 7, 8})), '[0-1] 2 3 4 5 6 7 8 [9-10] 11');
      // A loop: the same stop twice is two indices; a followed stop behind the bus stays.
      expect(show(compactStops(count: 10, travelled: 6.2, next: 7, followed: {1})), '0 1 [2-5] 6 7 8 9');
      // Next is the terminal.
      expect(show(compactStops(count: 6, travelled: 4.5, next: 5, followed: {})), '[0-3] 4 5');
      expect(show(compactStops(count: 8, travelled: -1, next: 0, followed: {})), '0 1 [2-6] 7');
    });
  });

  group('line geometry', () {
    // A loop: east, north, back west and down to the start.
    final line = MeasuredLine(const [
      LngLat(135.00, 34.70),
      LngLat(135.01, 34.70),
      LngLat(135.01, 34.71),
      LngLat(135.00, 34.71),
      LngLat(135.00, 34.70),
    ]);

    // East–west legs are shorter than north–south ones at this latitude.
    final east = line.project(const LngLat(135.01, 34.70));
    final north = line.project(const LngLat(135.01, 34.71)) - east;

    test('stops are found in order, also where a loop comes back', () {
      final m = line.measureStops(const [LngLat(135.00, 34.70), LngLat(135.01, 34.705), null, LngLat(135.00, 34.70)]);
      expect(m[0], 0);
      expect(m[1], closeTo(east + north / 2, 1));
      expect(m[2], isNull);
      // The last stop is the start again: at the end, not at 0.
      expect(m[3], closeTo(line.length, 1));
    });

    test('out and back on one street: stops on the way out stay on the way out', () {
      // Out east along 34.700, back west 10 m north of it.
      final street = MeasuredLine(const [
        LngLat(135.00, 34.7000),
        LngLat(135.02, 34.7000),
        LngLat(135.02, 34.7001),
        LngLat(135.00, 34.7001),
      ]);
      // An outbound stop slightly nearer the return carriageway.
      final m = street.measureStops(const [LngLat(135.00, 34.7000), LngLat(135.01, 34.70007), LngLat(135.00, 34.7001)]);
      final half = street.project(const LngLat(135.02, 34.7000));
      expect(m[1]!, lessThan(half));
      expect(m[2]!, closeTo(street.length, 1));
    });

    test('split at the bus, or by time between the stops', () {
      final m = line.measureStops(const [LngLat(135.00, 34.70), LngLat(135.01, 34.71), LngLat(135.00, 34.70)]);
      final atBus = line.travelledDistance(travelled: 0.5, stopMeasures: m, vehicle: const LngLat(135.01, 34.702));
      expect(atBus, closeTo(east + north * 0.2, 1));
      final byTime = line.travelledDistance(travelled: 1.5, stopMeasures: m);
      expect(byTime, closeTo(line.length * 0.75, 1));
      final split = line.splitAt(byTime);
      expect(split.done.first.lng, 135.00);
      final at = line.pointAt(byTime);
      expect(split.done.last.lat, at.lat);
      expect(split.rest.first.lat, at.lat);
      expect(at.lng, closeTo(135.00, 1e-9));
      expect(split.rest.last.lat, 34.70);
      expect(line.travelledDistance(travelled: -1, stopMeasures: m), 0);
      expect(line.travelledDistance(travelled: 3, stopMeasures: m), line.length);
    });
  });

  group('stop list and status line', () {
    Future<void> openRoute(WidgetTester tester) async {
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
    }

    testWidgets('between two stops, late, followed stop highlighted', (tester) async {
      final api = FakeApi(
        joined: true,
        instances: [
          instance(
            id: 'ti-0730',
            tripId: trip0730,
            serviceDate: '2026-11-23',
            status: 'active',
            events: [
              event(1, 'departed', arrived: kobe(7, 30), departed: kobe(7, 31)),
              event(2, 'departed', arrived: kobe(7, 38), departed: kobe(7, 38)),
              event(3, 'upcoming', eta: kobe(7, 44)),
              event(4, 'upcoming', eta: kobe(7, 50)),
            ],
          ),
        ],
      );
      api.subscriptions.add({
        'id': 'sub-4',
        'operator_id': opId,
        'pattern_id': patternId,
        'stop_sequence': 4,
        'trigger': 'minutes',
        'trigger_value': 5,
        'notify_passed': false,
        'muted_until': null,
      });
      await pumpApp(tester, api: api);
      await openRoute(tester);

      expect(find.text('Between Kitano-zaka and Sannomiya'), findsOneWidget);
      // The rider's stop, not just the next one; 07:50 is 5 min late.
      expect(find.text('Motomachi in about 10 min'), findsOneWidget);
      expect(find.text('Running about 5 min late'), findsOneWidget);
      // The filled bell and the row tint mark it; no "My stop" chip (#88).
      expect(find.text('My stop'), findsNothing);
      expect(find.byIcon(Icons.notifications_active), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Motomachi, Followed stop, alerts on')), findsOneWidget);
      expect(find.text('In about 4 min · 07:44 · ~5 min late'), findsOneWidget);
      // No map for arrival-only riders; the list and status line still work.
      expect(find.byType(RouteMap), findsNothing);
    });

    testWidgets('before the start, and finished', (tester) async {
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api, now: kobe(7, 0));
      await openRoute(tester);
      expect(find.text('Leaves at 07:30'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      api.instances = [
        instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'completed', events: [
          for (var s = 1; s <= 6; s++) event(s, 'departed', arrived: kobe(7, 30 + s), departed: kobe(7, 30 + s)),
        ]),
        instance(id: 'ti-0810', tripId: trip0810, serviceDate: '2026-11-23', status: 'completed'),
      ];
      final state = await pumpApp(tester, api: api, now: kobe(9, 0));
      await openRoute(tester);
      expect(find.text('This trip has ended'), findsOneWidget);
      expect(state.instances, hasLength(2));
    });

    testWidgets('timetable only, after the start time: not "leaves at"', (tester) async {
      await pumpApp(tester, api: FakeApi(joined: true), now: kobe(7, 50));
      await openRoute(tester);
      expect(find.textContaining('Leaves at'), findsNothing);
      // Running by the timetable: where the bus should be (#80).
      expect(find.text('Between Motomachi and Kitano-zaka now (estimate)'), findsOneWidget);
      expect(find.text('Scheduled to leave at 07:30. No live information yet.'), findsNothing);
      // The trip line carries the 時刻表 badge.
      expect(find.byKey(const Key('route-timetable')), findsOneWidget);
    });

    testWidgets('timetable only, over: reached its last stop by the timetable, then the next trip (#83)', (tester) async {
      // 07:58: the 07:30 trip was due at the school at 07:55; 15 s later
      // it is over and the 08:10 trip is next.
      await pumpApp(tester, api: FakeApi(joined: true), now: kobe(7, 58));
      await openRoute(tester);
      expect(find.text('Not started · 08:10 trip'), findsOneWidget);
      expect(find.text('Leaves at 08:10'), findsOneWidget);
      await pickTrip(tester, '07:30');
      expect(find.text('Last stop: arr. 07:55'), findsOneWidget);
      expect(find.text('This trip has ended'), findsNothing);
      // Never "arrived" or "departed" at a timetable stop; the first stop
      // left by the timetable.
      expect(find.text('Arrived'), findsNothing);
      expect(find.text('Departed'), findsOneWidget);
    });

    testWidgets('timetable only, the last trip of the day is over: in Japanese', (tester) async {
      await pumpApp(tester, api: FakeApi(joined: true), now: kobe(8, 40), language: 'ja');
      await tester.tap(find.text('朝便A'));
      await tester.pumpAndSettle();
      expect(find.text('終点 08:35 着'), findsOneWidget);
    });

    testWidgets('small landscape screen with large text: no overflow', (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final api = FakeApi(
        joined: true,
        instances: [
          instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'active', events: [
            event(1, 'departed', arrived: kobe(7, 30), departed: kobe(7, 31)),
            event(2, 'upcoming', eta: kobe(7, 46)),
          ]),
        ],
      )..routeVisibility = 'public';
      await pumpApp(tester, api: api, mapStyleUrl: 'https://example.com/style.json');
      await openRoute(tester);
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(RouteMap), findsOneWidget);
    });

    for (final (size, lang) in [
      for (final s in const [Size(320, 568), Size(375, 667), Size(402, 874)])
        for (final l in const ['ja', 'en']) (s, l),
    ]) {
      testWidgets('phone ${size.width.toInt()}×${size.height.toInt()} ($lang): map, status and list fit', (
        tester,
      ) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final api = FakeApi(
          joined: true,
          instances: [
            instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'active', events: [
              event(1, 'departed', arrived: kobe(7, 30), departed: kobe(7, 31)),
              event(2, 'upcoming', eta: kobe(7, 46)),
            ]),
          ],
        )..routeVisibility = 'public';
        api.subscriptions.add({
          'id': 'sub-4',
          'operator_id': opId,
          'pattern_id': patternId,
          'stop_sequence': 4,
          'trigger': 'minutes',
          'trigger_value': 5,
          'notify_passed': false,
          'muted_until': null,
        });
        await pumpApp(tester, api: api, mapStyleUrl: 'https://example.com/style.json', language: lang);
        // Below the followed stop's card on a small phone.
        final routeTile = find.text(lang == 'ja' ? '朝便A' : 'Morning route A');
        await tester.ensureVisible(routeTile);
        await tester.pumpAndSettle();
        await tester.tap(routeTile);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(RouteMap), findsOneWidget);
        // Compact list too.
        await tester.tap(find.byKey(const Key('list-follow')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('full screen map, back closes it first', (tester) async {
      final api = FakeApi(joined: true)..routeVisibility = 'public';
      await pumpApp(tester, api: api, mapStyleUrl: 'https://example.com/style.json');
      await openRoute(tester);
      await tester.tap(find.byKey(const Key('map-fullscreen')));
      await tester.pumpAndSettle();
      expect(find.text('Shin-Kobe Station'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // Still on the route, with the list again.
      expect(find.text('Shin-Kobe Station'), findsOneWidget);
      expect(find.byType(RouteMap), findsOneWidget);
    });

    testWidgets('map visible but no bus on it: the list has its own follow switch', (tester) async {
      final api = FakeApi(
        joined: true,
        instances: [
          instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'active', events: [
            event(1, 'departed', arrived: kobe(7, 30), departed: kobe(7, 31)),
            event(2, 'upcoming', eta: kobe(7, 46)),
          ]),
        ],
      )..routeVisibility = 'public';
      tester.view.physicalSize = const Size(1170, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pumpApp(tester, api: api, mapStyleUrl: 'https://example.com/style.json');
      await openRoute(tester);
      // With a map, follow starts off: every stop.
      expect(find.text('Motomachi'), findsOneWidget);
      await tester.tap(find.byKey(const Key('list-follow')));
      await tester.pumpAndSettle();
      // Compact: Motomachi and the second Kitano-zaka fold into one row.
      expect(find.text('… 2 more stops …'), findsOneWidget);
      expect(find.text('Motomachi'), findsNothing);
      // And back.
      await tester.tap(find.byKey(const Key('list-follow')));
      await tester.pumpAndSettle();
      expect(find.text('Motomachi'), findsOneWidget);
    });

    testWidgets('a finished trip: arrived at the last stop, folded behind the next trip', (tester) async {
      tester.view.physicalSize = const Size(1170, 3000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final api = FakeApi(
        joined: true,
        instances: [
          instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'completed', events: [
            for (var s = 1; s <= 6; s++) event(s, 'departed', arrived: kobe(7, 30 + s), departed: kobe(7, 31 + s)),
          ]),
        ],
      );
      api.subscriptions.add({
        'id': 'sub-6',
        'operator_id': opId,
        'pattern_id': patternId,
        'stop_sequence': 6,
        'trigger': 'minutes',
        'trigger_value': 5,
        'notify_passed': false,
        'muted_until': null,
      });
      await pumpApp(tester, api: api, now: kobe(7, 50));
      await openRoute(tester);
      // The 07:30 trip is over: the next one is shown.
      expect(find.text('Not started · 08:10 trip'), findsOneWidget);
      expect(find.textContaining('07:30'), findsNothing);
      // The finished one is in today's trips, folded into one grey line;
      // the next one says how soon it leaves (#88).
      await tester.tap(find.byKey(const Key('other-trips')));
      await tester.pumpAndSettle();
      expect(find.text("Today's trips"), findsOneWidget);
      expect(find.text('Finished (1)'), findsOneWidget);
      expect(find.text('in 20 min'), findsOneWidget);
      await tester.tap(find.byKey(const Key('trips-over')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byKey(const Key('trips-sheet')), matching: find.text('07:30')));
      await tester.pumpAndSettle();
      expect(find.text('Finished · 07:30 trip'), findsOneWidget);
      expect(find.text('This trip has ended'), findsOneWidget);
      // Never "departed" at the last stop.
      expect(find.text('Departed'), findsNWidgets(5));
      expect(find.text('Arrived'), findsOneWidget);
    });

    testWidgets('after the last trip: 運行終了 for a while, then the next trip on another day', (tester) async {
      final api = FakeApi(
        joined: true,
        instances: [
          for (final (id, trip, h) in [('ti-0730', trip0730, 7), ('ti-0810', trip0810, 8)])
            instance(id: id, tripId: trip, serviceDate: '2026-11-23', status: 'completed', events: [
              for (var s = 1; s <= 6; s++) event(s, 'departed', arrived: kobe(h, 30 + s), departed: kobe(h, 31 + s)),
            ]),
        ],
      );
      // The 08:10 trip reached the school at 08:36.
      await pumpApp(tester, api: api, now: kobe(8, 50));
      await openRoute(tester);
      expect(find.text('Finished · 08:10 trip'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await pumpApp(tester, api: api, now: kobe(10, 0));
      await openRoute(tester);
      expect(find.text('Next · tomorrow 07:30'), findsOneWidget);
    });

    testWidgets('a cancelled trip does not win over the running one', (tester) async {
      final api = FakeApi(
        joined: true,
        instances: [
          instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'cancelled'),
          instance(id: 'ti-0810', tripId: trip0810, serviceDate: '2026-11-23', status: 'active', events: [
            event(1, 'departed', arrived: kobe(8, 10), departed: kobe(8, 11)),
          ]),
        ],
      );
      await pumpApp(tester, api: api, now: kobe(8, 15));
      await openRoute(tester);
      expect(find.text('Running · 08:10 trip'), findsOneWidget);
    });

    testWidgets('the destination says arrived on the home card, also without a stop event', (tester) async {
      final api = FakeApi(
        joined: true,
        instances: [
          for (final (id, trip) in [('ti-0730', trip0730), ('ti-0810', trip0810)])
            instance(id: id, tripId: trip, serviceDate: '2026-11-23', status: 'completed'),
        ],
      );
      api.subscriptions.add({
        'id': 'sub-6',
        'operator_id': opId,
        'pattern_id': patternId,
        'stop_sequence': 6,
        'trigger': 'minutes',
        'trigger_value': 5,
        'notify_passed': false,
        'muted_until': null,
      });
      await pumpApp(tester, api: api, now: kobe(10, 0));
      expect(find.textContaining('Arrived'), findsOneWidget);
      expect(find.textContaining('Passed'), findsNothing);
    });

    testWidgets('a day without service: no bus today, and when the next one runs', (tester) async {
      // Saturday 2026-11-28; the demo calendar runs on weekdays.
      final saturday = DateTime.utc(2026, 11, 28, 1);
      await pumpApp(tester, api: FakeApi(joined: true), now: saturday);
      await openRoute(tester);
      expect(find.text('No bus today'), findsOneWidget);
      expect(find.text('Next · Mon 07:30'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await pumpApp(tester, api: FakeApi(joined: true), now: saturday, language: 'ja');
      await tester.tap(find.text('朝便A'));
      await tester.pumpAndSettle();
      expect(find.text('次の便 · 月曜 07:30'), findsOneWidget);
    });

    testWidgets('the map can be folded away and stays folded', (tester) async {
      final api = FakeApi(joined: true)..routeVisibility = 'public';
      final state = await pumpApp(tester, api: api, mapStyleUrl: 'https://example.com/style.json');
      await openRoute(tester);
      expect(find.byType(RouteMap), findsOneWidget);
      await tester.tap(find.byKey(const Key('map-hide')));
      await tester.pumpAndSettle();
      expect(find.byType(RouteMap), findsNothing);
      expect(find.text('Show map'), findsOneWidget);
      expect(state.store.routeMapHidden, isTrue);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await openRoute(tester);
      expect(find.byType(RouteMap), findsNothing);
      await tester.tap(find.byKey(const Key('map-show')));
      await tester.pumpAndSettle();
      expect(find.byType(RouteMap), findsOneWidget);
      expect(state.store.routeMapHidden, isFalse);
    });
  });
}
