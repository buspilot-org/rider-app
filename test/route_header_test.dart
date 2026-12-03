// The top of the route screen (rider-app#86, #87, #88): the two-line title,
// one live or timetable mark per trip, "as of" only when the data is old,
// the bell alone for a followed stop, and the trips sheet.
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/ui/route_trips.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// 2026-11-23 (Monday) hh:mm in Kobe.
DateTime kobe(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

BusRoute _route(String name, String? short) => BusRoute({
  'id': 'r',
  'operator_id': 'o',
  'name': {'ja': name, 'en': name},
  'short_name': short,
});

final _op = Operator({
  'id': 'o',
  'name': {'ja': '富山市', 'en': 'Toyama City'},
});

Json _follow(int seq, {DateTime? mutedUntil}) => {
  'id': 'sub-$seq',
  'operator_id': opId,
  'pattern_id': patternId,
  'stop_sequence': seq,
  'trigger': 'minutes',
  'trigger_value': 5,
  'notify_passed': false,
  'muted_until': mutedUntil?.toIso8601String(),
};

/// The 07:30 trip on its way (live) at 07:40.
List<Json> _live() => [
  instance(
    id: 'ti-0730',
    tripId: trip0730,
    serviceDate: '2026-11-23',
    status: 'active',
    events: [
      event(1, 'departed', arrived: kobe(7, 30), departed: kobe(7, 31)),
      event(2, 'departed', arrived: kobe(7, 35), departed: kobe(7, 36)),
      event(3, 'upcoming', eta: kobe(7, 44)),
    ],
  ),
];

Future<void> _openRoute(WidgetTester tester) async {
  await tester.tap(find.text('Morning route A'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initTimeZones);

  group('title, the name once (#86)', () {
    test('the long name under the chip where it says more', () {
      expect(routeSecondLine(_route('まいどはやバス 西ルート（富山駅経由）', '西ルート'), _op, 'ja'), 'まいどはやバス 西ルート（富山駅経由）');
    });

    test('the same short and long name (spaces apart): the operator instead', () {
      expect(routeSecondLine(_route('まいどはやバス　西ルート', 'まいどはやバス 西ルート'), _op, 'ja'), '富山市');
      expect(routeSecondLine(_route('西ルート', null), _op, 'ja'), '富山市');
      expect(routeSecondLine(_route('西ルート', ''), _op, 'ja'), '富山市');
    });

    test('full-width letters and digits count as the same text', () {
      expect(routeSecondLine(_route('１系統', '1系統'), _op, 'ja'), '富山市');
    });

    test('nothing when the operator would repeat the chip too', () {
      expect(routeSecondLine(_route('富山市', null), _op, 'ja'), isNull);
      expect(routeSecondLine(_route('西ルート', null), null, 'ja'), isNull);
    });

    testWidgets('the app bar: the chip, then the name', (tester) async {
      await pumpApp(tester, api: FakeApi(joined: true), now: kobe(7, 0));
      await _openRoute(tester);
      final bar = find.byType(AppBar);
      expect(find.descendant(of: bar, matching: find.text('A')), findsOneWidget);
      expect(find.descendant(of: bar, matching: find.byKey(const Key('route-title-second'))), findsOneWidget);
      expect(find.descendant(of: bar, matching: find.text('Morning route A')), findsOneWidget);
    });
  });

  group('one mark per trip (#87)', () {
    testWidgets('a live trip: one line with the live mark; tap explains it', (tester) async {
      await pumpApp(tester, api: FakeApi(joined: true, instances: _live()), now: kobe(7, 40));
      await _openRoute(tester);
      expect(find.text('Running · 07:30 trip'), findsOneWidget);
      expect(find.byKey(const Key('route-live')), findsOneWidget);
      expect(find.byKey(const Key('route-timetable')), findsNothing);
      // The trip is not named a second time.
      expect(find.textContaining('07:30 trip'), findsOneWidget);
      await tester.tap(find.byKey(const Key('route-live')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('live-note')), findsOneWidget);
    });

    testWidgets('a timetable-only trip: the timetable mark once, short rows', (tester) async {
      await pumpApp(tester, api: FakeApi(joined: true), now: kobe(7, 41));
      await _openRoute(tester);
      expect(find.text('Running · 07:30 trip'), findsOneWidget);
      expect(find.byKey(const Key('route-timetable')), findsOneWidget);
      expect(find.byKey(const Key('route-live')), findsNothing);
      expect(find.textContaining('by the timetable'), findsNothing);
      expect(find.bySemanticsLabel('About the timetable'), findsOneWidget);
    });

    testWidgets('a live bus off its route: no ライブ mark, the note says why', (tester) async {
      final trips = _live();
      trips.single['off_route_since'] = kobe(7, 38).toIso8601String();
      await pumpApp(tester, api: FakeApi(joined: true, instances: trips), now: kobe(7, 40));
      await _openRoute(tester);
      expect(find.text('Running · 07:30 trip'), findsOneWidget);
      expect(find.byKey(const Key('route-live')), findsNothing);
      expect(find.byKey(const Key('route-timetable')), findsNothing);
    });

    testWidgets('an extra trip on the route: its title, not "… trip"', (tester) async {
      final extra = {
        ...liveTrip(status: 'active', events: [event(1, 'departed', arrived: kobe(10, 0), departed: kobe(10, 1))]),
        'route_id': routeId,
        'pattern_id': patternId,
      };
      await pumpApp(tester, api: FakeApi(joined: true, instances: [extra]), now: kobe(10, 5));
      await _openRoute(tester);
      await tester.tap(find.byKey(const Key('other-trips')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byKey(const Key('trips-sheet')), matching: find.text('Museum tour')));
      await tester.pumpAndSettle();
      expect(find.text('Running · Museum tour'), findsOneWidget);
      expect(find.textContaining('Museum tour trip'), findsNothing);
    });

    testWidgets('a planned trip that has not started: no mark', (tester) async {
      await pumpApp(tester, api: FakeApi(joined: true, instances: [
        instance(id: 'ti-0810', tripId: trip0810, serviceDate: '2026-11-23', status: 'planned'),
      ]), now: kobe(8, 0));
      await _openRoute(tester);
      expect(find.text('Not started · 08:10 trip'), findsOneWidget);
      expect(find.byKey(const Key('route-live')), findsNothing);
    });

    testWidgets('"as of" only when the data is old', (tester) async {
      final store = await freshStore();
      final api = FakeApi(joined: true, instances: _live());
      await pumpApp(tester, api: api, now: kobe(7, 40), store: store);
      await _openRoute(tester);
      expect(find.textContaining('As of'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      api.offline = true;
      final state = await pumpApp(tester, api: api, now: kobe(7, 40), store: store);
      expect(state.offline, isTrue);
      await _openRoute(tester);
      expect(find.textContaining('Offline · as of'), findsOneWidget);
    });
  });

  group('followed stop: the bell alone (#88)', () {
    testWidgets('no "My stop" chip; a paused alert shows the paused bell', (tester) async {
      final api = FakeApi(joined: true, instances: _live());
      api.subscriptions.add(_follow(4, mutedUntil: kobe(23, 0)));
      await pumpApp(tester, api: api, now: kobe(7, 40));
      await _openRoute(tester);
      await tester.tap(find.byKey(const Key('list-follow')));
      await tester.pumpAndSettle();
      expect(find.text('My stop'), findsNothing);
      expect(find.byIcon(Icons.notifications_paused_outlined), findsOneWidget);
      expect(find.byIcon(Icons.notifications_active), findsNothing);
      expect(find.bySemanticsLabel(RegExp('^Motomachi, Followed stop, alerts paused')), findsOneWidget);
    });
  });

  group('the trips sheet (#88)', () {
    testWidgets('the shown trip tinted and checked, the next one with its countdown', (tester) async {
      await pumpApp(tester, api: FakeApi(joined: true, instances: _live()), now: kobe(7, 40));
      await _openRoute(tester);
      await tester.tap(find.byKey(const Key('other-trips')));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const Key('trips-sheet'));
      expect(find.descendant(of: sheet, matching: find.text("Today's trips")), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byIcon(Icons.check)), findsOneWidget);
      expect(find.bySemanticsLabel('07:30 trip, Running, Live, Shown'), findsOneWidget);
      expect(find.bySemanticsLabel('08:10 trip, in 30 min'), findsOneWidget);
      // Nothing is over yet: no folded line.
      expect(find.byKey(const Key('trips-over')), findsNothing);
      // Picking the next one shows it.
      await tester.tap(find.descendant(of: sheet, matching: find.text('08:10')));
      await tester.pumpAndSettle();
      expect(find.text('Not started · 08:10 trip'), findsOneWidget);
    });

    testWidgets('a cancelled trip stays in its place, not in the fold', (tester) async {
      await pumpApp(tester, api: FakeApi(joined: true, instances: [
        instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'cancelled'),
      ]), now: kobe(7, 58));
      await _openRoute(tester);
      await tester.tap(find.byKey(const Key('other-trips')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trips-over')), findsNothing);
      expect(find.bySemanticsLabel('07:30 trip, Cancelled'), findsOneWidget);
    });

    testWidgets('trips that are over fold into one line, opened by a tap', (tester) async {
      await pumpApp(tester, api: FakeApi(joined: true), now: kobe(7, 58));
      await _openRoute(tester);
      await tester.tap(find.byKey(const Key('other-trips')));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const Key('trips-sheet'));
      expect(find.text('Finished (1)'), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('07:30')), findsNothing);
      await tester.tap(find.byKey(const Key('trips-over')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: sheet, matching: find.text('07:30')), findsOneWidget);
    });
  });
}
