// A bus at a stop, from "coming" to "gone" (rider-app#79 and #83; concept
// internal stop-lifecycle.md, decisions D1–D14): live or timetable at a
// glance, the first stop departs, "soon" from 3 min, planned trips without
// the large countdown, the timetable headline before / running / over.

import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/route_progress.dart' show LeftHow, leftHow;
import 'package:buspilot_rider/src/l10n/app_localizations.dart';
import 'package:buspilot_rider/src/ui/stop_timeline.dart';
import 'package:buspilot_rider/src/ui/theme.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'after_midnight_test.dart' show jst, lateCatalog, late2430, visits;
import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// 2026-11-23 hh:mm in Kobe (a Monday).
DateTime kobe(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

/// Follows the stop at [seq] of the demo pattern (1 = Shin-Kobe, the first
/// stop; 6 = the school, the last stop).
Json _sub(int seq) => {
  'id': 'sub-$seq',
  'operator_id': opId,
  'pattern_id': patternId,
  'stop_sequence': seq,
  'trigger': 'minutes',
  'trigger_value': 5,
  'notify_passed': false,
  'muted_until': null,
};

/// The 07:30 trip, on its way to its first stop (or there) with [events].
Json _active(List<Json> events) =>
    instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'active', events: events);

Future<void> _card(WidgetTester tester, List<Json> instances, DateTime now, {int seq = 1, String lang = 'en'}) async {
  final api = FakeApi(joined: true, instances: instances);
  api.subscriptions.add(_sub(seq));
  await pumpApp(tester, api: api, now: now, language: lang);
}

String _chip(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: find.byKey(const ValueKey('stop-status')), matching: find.byType(Text)))
    .data!;

void main() {
  setUpAll(initTimeZones);

  group('live or timetable at a glance (#79)', () {
    testWidgets('live: the status chip with a static dot; timetable: the badge, no chip', (tester) async {
      await _card(
        tester,
        [
          _active([
            event(1, 'departed', arrived: kobe(7, 30), departed: kobe(7, 31)),
            event(4, 'upcoming', eta: kobe(7, 46)),
          ]),
        ],
        kobe(7, 40),
        seq: 4,
      );
      expect(_chip(tester), 'On time');
      expect(find.byKey(const ValueKey('live-dot')), findsOneWidget);
      expect(find.byKey(const ValueKey('card-timetable')), findsNothing);

      // Same operator, no trip instance: by the timetable (per trip, not per
      // operator).
      await _card(tester, const [], kobe(7, 40), seq: 4);
      expect(find.byKey(const ValueKey('stop-status')), findsNothing);
      expect(find.byKey(const ValueKey('live-dot')), findsNothing);
      expect(find.byKey(const ValueKey('card-timetable')), findsOneWidget);
      // The clock time in the text colour, the countdown in words.
      expect(tester.widget<Text>(find.text('07:45')).style?.color, BuspilotColors.light.text);
      expect(find.text('5 min by the timetable'), findsOneWidget);
    });

    testWidgets('tapping the 時刻表 badge opens the short note (D5)', (tester) async {
      await _card(tester, const [], kobe(7, 40), seq: 4, lang: 'ja');
      await tester.tap(find.byKey(const ValueKey('card-timetable')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timetable-note')), findsOneWidget);
      expect(find.text('到着時刻の予想が届いていないため、予定の時刻を表示しています。地図に輪の形で出るバスは、時刻表から計算した位置の目安です。遅れは分かりません。'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('timetable-note-ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timetable-note')), findsNothing);
      // Still on home: the tap did not open the card.
      expect(find.text('今日のマイ停留所'), findsOneWidget);
    });

    testWidgets('the note shows by itself once, the first time a timetable route opens (D5)', (tester) async {
      final store = await freshStore(timetableNoteSeen: false);
      await pumpApp(tester, api: FakeApi(joined: true), now: kobe(7, 0), store: store);
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timetable-note')), findsOneWidget);
      expect(store.timetableNoteSeen, isTrue);
      await tester.tap(find.byKey(const ValueKey('timetable-note-ok')));
      await tester.pumpAndSettle();
      expect(find.text('Leaves at 07:30'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timetable-note')), findsNothing);
      // The badge still opens it.
      await tester.tap(find.byKey(const Key('route-timetable')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timetable-note')), findsOneWidget);
    });

    testWidgets('a live route does not show the note', (tester) async {
      final store = await freshStore(timetableNoteSeen: false);
      final api = FakeApi(
        joined: true,
        instances: [
          _active([event(1, 'upcoming', eta: kobe(7, 30))]),
          instance(id: 'ti-0810', tripId: trip0810, serviceDate: '2026-11-23', status: 'planned'),
        ],
      );
      await pumpApp(tester, api: api, now: kobe(7, 20), store: store);
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timetable-note')), findsNothing);
      expect(find.byKey(const Key('route-timetable')), findsNothing);
      expect(store.timetableNoteSeen, isFalse);
    });

    testWidgets('a planned trip: clock time and 運行前, no large countdown (D11)', (tester) async {
      await _card(
        tester,
        [instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'planned')],
        kobe(7, 40),
        seq: 4,
        lang: 'ja',
      );
      expect(_chip(tester), '運行前');
      expect(find.byKey(const ValueKey('live-dot')), findsNothing);
      expect(find.text('07:45'), findsOneWidget);
      expect(find.text('あと 5分', findRichText: true), findsNothing);
    });
  });

  group('the first stop departs (D1)', () {
    testWidgets('coming: the departure, an early bus waits for it', (tester) async {
      // ETA 07:25 at the first stop, departs 07:30: the bus leaves at 07:30.
      await _card(tester, [
        _active([event(1, 'upcoming', eta: kobe(7, 25))]),
      ], kobe(7, 20));
      expect(_chip(tester), 'On time');
      expect(find.text('in 10 min', findRichText: true), findsOneWidget);
      expect(find.text('Departs from Shin-Kobe Station at 07:30'), findsOneWidget);
    });

    testWidgets('soon: 「まもなく出発」, never 到着', (tester) async {
      await _card(
        tester,
        [
          _active([event(1, 'upcoming', eta: kobe(7, 29))]),
        ],
        kobe(7, 27),
        lang: 'ja',
      );
      expect(_chip(tester), 'まもなく出発');
      expect(find.text('まもなく到着'), findsNothing);
      expect(find.byKey(const ValueKey('live-dot')), findsOneWidget);
    });

    testWidgets('late: should leave around, not reach', (tester) async {
      await _card(tester, [
        _active([event(1, 'upcoming', eta: kobe(7, 36))]),
      ], kobe(7, 20));
      expect(_chip(tester), 'A little late');
      expect(find.text('Should leave Shin-Kobe Station around 07:36 (about 6 min late)'), findsOneWidget);
      await _card(
        tester,
        [
          _active([event(1, 'upcoming', eta: kobe(7, 36))]),
        ],
        kobe(7, 20),
        lang: 'ja',
      );
      expect(find.text('「新神戸駅」を 07:36 ごろ出発予定（約6分遅れ）'), findsOneWidget);
    });

    testWidgets('waiting at the stop: its departure, then departing now', (tester) async {
      final waiting = [
        _active([event(1, 'arrived', arrived: kobe(7, 26))]),
      ];
      await _card(tester, waiting, kobe(7, 27));
      expect(_chip(tester), 'At the stop');
      expect(find.text('07:30'), findsOneWidget);
      expect(find.text('Departs from Shin-Kobe Station at 07:30'), findsOneWidget);
      expect(find.text('At your stop'), findsNothing);
      await _card(tester, waiting, kobe(7, 31), lang: 'ja');
      expect(_chip(tester), '停留所にいます');
      expect(find.text('まもなく出発します'), findsOneWidget);
      expect(find.text('07:30'), findsNothing);
    });
  });

  group('"soon" from 3 min, live and timetable (D2)', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final ja = lookupAppLocalizations(const Locale('ja'));

    test('the stop list says soon from 3 min before a live ETA', () {
      final active = TripInstance(_active([event(3, 'upcoming', eta: kobe(7, 39))]));
      final v = Visit(kind: VisitKind.onTheWay, scheduled: kobe(7, 39), time: kobe(7, 39), instance: active);
      expect(nextStopLabel(en, v, v.time!, '07:39', kobe(7, 35)), 'In about 4 min · 07:39');
      expect(nextStopLabel(en, v, v.time!, '07:39', kobe(7, 36)), 'Arriving soon · 07:39');
      expect(nextStopLabel(ja, v, v.time!, '07:39', kobe(7, 36)), 'まもなく到着 · 07:39');
    });

    test('a planned trip is never "soon" in the list, as on its card (D11)', () {
      final planned = TripInstance(
        instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'planned'),
      );
      final v = Visit(kind: VisitKind.scheduled, scheduled: kobe(7, 39), time: kobe(7, 39), instance: planned);
      expect(nextStopLabel(en, v, v.time!, '07:39', kobe(7, 37)), 'In about 2 min · 07:39');
      expect(nextStopLabel(ja, v, v.time!, '07:39', kobe(7, 40)), '時刻表では 07:39');
      final first = Visit(
        kind: VisitKind.scheduled,
        scheduled: kobe(7, 30),
        time: kobe(7, 30),
        instance: planned,
        origin: true,
      );
      expect(nextStopLabel(ja, first, first.time!, '07:30', kobe(7, 28)), 'あと約2分 · 07:30 発');
    });

    test('a live trip without a timetable departs at its planned departure', () {
      // The tour's first stop: arrives 10:00, leaves 10:10.
      final json = liveTrip(
        status: 'active',
        events: [event(1, 'arrived', arrived: kobe(9, 58))],
      );
      (json['trip_instance_stop'] as List).cast<Json>().first['planned_departure'] = '2026-11-23T01:10:00Z';
      final trip = TripInstance(json);
      final v = liveVisitAt(trip, 1, kobe(10, 2))!;
      expect(v.origin, isTrue);
      expect(v.kind, VisitKind.atStop);
      expect(v.leaves, kobe(10, 10));
    });

    testWidgets('the card: 「時刻表では まもなく」 from 3 min before', (tester) async {
      // Motomachi 07:45: 3 min before, soon; 4 min before, the countdown.
      await _card(tester, const [], kobe(7, 42), seq: 4, lang: 'ja');
      expect(find.text('時刻表では まもなく'), findsOneWidget);
      await _card(tester, const [], kobe(7, 41), seq: 4, lang: 'ja');
      expect(find.text('時刻表では あと4分'), findsOneWidget);
    });
  });

  test('a finished trip is at no stop, even when a middle stop was caught as arrived (rider-app#166)', () {
    // Outside the engine's window the route view has no stops, so the stop
    // states come from a row read while the trip ran.
    final trip = TripInstance(
      liveTrip(
        status: 'completed',
        events: [
          event(1, 'departed', arrived: kobe(9, 58), departed: kobe(10, 0)),
          event(2, 'arrived', arrived: kobe(10, 9)),
        ],
      ),
    );
    final v = liveVisitAt(trip, 2, kobe(12, 0))!;
    expect(v.kind, VisitKind.passed);
    expect(v.time, kobe(10, 9));
    // It stood there: 出発済み, not 通過 (went past without stopping).
    expect(leftHow(v), LeftHow.departed);
  });

  testWidgets('a live last stop still says arrived, in the list', (tester) async {
    final api = FakeApi(
      joined: true,
      instances: [
        instance(
          id: 'ti-0730',
          tripId: trip0730,
          serviceDate: '2026-11-23',
          status: 'completed',
          events: [
            for (var s = 1; s <= 6; s++) event(s, 'departed', arrived: kobe(7, 30 + s), departed: kobe(7, 31 + s)),
          ],
        ),
      ],
    );
    await pumpApp(tester, api: api, now: kobe(8, 50));
    await tester.tap(find.text('Morning route A'));
    await tester.pumpAndSettle();
    await pickTrip(tester, '07:30');
    expect(find.text('Arrived'), findsOneWidget);
    expect(find.text('This trip has ended'), findsOneWidget);
  });

  testWidgets('the stop timetable shows the note itself: the route screen does not repeat it (D5)', (tester) async {
    final store = await freshStore(timetableNoteSeen: false);
    expect(store.timetableNoteSeen, isFalse);
    // Offline (data may only be missing): no note by itself either.
    final api = FakeApi(joined: true);
    await pumpApp(tester, api: api, now: kobe(7, 0), store: store);
    api.offline = true;
    final state = await pumpApp(tester, api: api, now: kobe(7, 0), store: store);
    expect(state.offline, isTrue);
    await tester.tap(find.text('Morning route A'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('timetable-note')), findsNothing);
    expect(store.timetableNoteSeen, isFalse);
  });

  group('end of the day on a timetable card (D14)', () {
    testWidgets('middle and first stop: its departure 発; last stop: its arrival 着', (tester) async {
      await _card(tester, const [], kobe(10, 0), seq: 1, lang: 'ja');
      expect(find.text('今日の最終: 時刻表では 08:10 発'), findsOneWidget);
      await _card(tester, const [], kobe(10, 0), seq: 6, lang: 'ja');
      expect(find.text('今日の最終: 時刻表では 08:35 着'), findsOneWidget);
      expect(find.text('08:35 到着'), findsNothing);
      // No 運行前 under a timetable card.
      expect(find.textContaining('運行前'), findsNothing);
    });
  });

  group('route headline of a timetable-only trip (#83)', () {
    Future<void> headline(WidgetTester tester, Catalog catalog, DateTime now, String key) async {
      final pattern = catalog.routes.single.patterns.single;
      final rows = <TimelineStop>[
        for (final s in pattern.stops)
          (
            name: s.stopId,
            visit: visits(
              catalog,
              s.sequence,
              now,
            ).firstWhere((v) => v.trip?.id == key.split('@').first && formatDate(v.serviceDay!) == key.split('@').last),
            followed: false,
            paused: false,
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          home: Scaffold(
            body: RouteStatusLine(stops: rows, operator: catalog.operator(opId), now: now),
          ),
        ),
      );
    }

    testWidgets('after midnight: by the clock and the visit\'s service date', (tester) async {
      final catalog = lateCatalog();
      // Last night's 24:30 run (service day 11-24), at 00:20, 00:40, 01:00.
      const key = '$late2430@2026-11-24';
      await headline(tester, catalog, jst(25, 0, 20), key);
      expect(find.text('Leaves at 00:30'), findsOneWidget);
      // Sannomiya 00:39 is gone at 00:39:15: the bus waits there (#80, D10).
      await headline(tester, catalog, jst(25, 0, 39).add(const Duration(seconds: 10)), key);
      expect(find.text('At s3 now (estimate)'), findsOneWidget);
      // Due at the last stop 00:55, over 15 s later.
      await headline(tester, catalog, jst(25, 0, 55).add(const Duration(seconds: 10)), key);
      expect(find.text('At s5 now (estimate)'), findsOneWidget);
      // Over: the trip of the same day, due at the last stop 07:55.
      await headline(tester, catalog, jst(25, 7, 58), '$trip0730@2026-11-25');
      expect(find.text('Last stop: arr. 07:55'), findsOneWidget);
      expect(find.text('This trip has ended'), findsNothing);
    });
  });
}
