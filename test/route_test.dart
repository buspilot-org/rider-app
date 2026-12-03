import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/home_screen.dart';
import 'package:buspilot_rider/src/ui/route_map.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

DateTime kobe(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

void main() {
  setUpAll(initTimeZones);

  Future<void> openRoute(WidgetTester tester) async {
    await tester.tap(find.text('Morning route A'));
    await tester.pumpAndSettle();
  }

  testWidgets('lists stops in order; a stop served twice appears twice', (tester) async {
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
            event(2, 'departed', arrived: kobe(7, 35), departed: kobe(7, 36)),
            event(3, 'arrived', arrived: kobe(7, 39)),
            event(4, 'upcoming', eta: kobe(7, 45)),
            event(5, 'upcoming', eta: kobe(7, 51)),
            event(6, 'upcoming', eta: kobe(7, 55)),
          ],
        ),
      ],
    );
    await pumpApp(tester, api: api);
    await openRoute(tester);

    // Without a map the list follows the bus (compact) by default.
    expect(find.text('… 2 more stops …'), findsOneWidget);
    expect(find.text('Shin-Kobe Station'), findsNothing);
    // Tapping the gap shows its stops.
    await tester.tap(find.text('… 2 more stops …'));
    await tester.pumpAndSettle();
    expect(find.text('Shin-Kobe Station'), findsOneWidget);
    await tester.tap(find.byKey(const Key('list-follow')));
    await tester.pumpAndSettle();
    expect(find.text('Kitano-zaka'), findsNWidgets(2));
    expect(find.text('Shin-Kobe Station'), findsOneWidget);
    expect(find.text('School'), findsOneWidget);
    // Today's trips to choose from.
    expect(find.text('Running · 07:30 trip'), findsOneWidget);
    await tester.tap(find.byKey(const Key('other-trips')));
    await tester.pumpAndSettle();
    // The running trip with its live mark, the next one with how soon it
    // leaves (#88).
    final sheet = find.byKey(const Key('trips-sheet'));
    expect(find.descendant(of: sheet, matching: find.text('Running')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.byIcon(Icons.sensors)), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('08:10')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('in 30 min')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    // Status line: where the bus is, and how long to the next stop.
    expect(find.text('At Sannomiya'), findsOneWidget);
    expect(find.text('Motomachi in about 5 min'), findsOneWidget);
    // The bus stood at the first two stops: departed, not passed (#14).
    expect(find.text('Departed'), findsNWidgets(2));
    expect(find.text('Passed'), findsNothing);
    expect(find.text('Bus at stop'), findsOneWidget);
    expect(find.text('In about 5 min · 07:45'), findsOneWidget);

    // Order follows stop_sequence.
    final y = [
      for (final seq in [1, 2, 3, 4, 5, 6])
        tester.getTopLeft(find.byKey(ValueKey('stop-$seq'))).dy,
    ];
    expect(y, orderedEquals([...y]..sort()));

    // No map for an arrival-times-only audience.
    expect(find.byType(RouteMap), findsNothing);
  });

  testWidgets('follow the second visit of a stop with alert settings', (tester) async {
    final api = FakeApi(joined: true);
    await pumpApp(tester, api: api);
    await openRoute(tester);

    await tester.tap(find.byKey(const ValueKey('stop-5')));
    await tester.pumpAndSettle();
    expect(find.text('Tell me when the bus is …'), findsOneWidget);

    await tester.tap(find.text('10 min away'));
    await tester.tap(find.text('Also tell me when the bus has passed my stop'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-alert')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    // The stop, on this route (a loop: alerts at each pass).
    expect(api.calls, contains('saveSubscription:s2'));
    final saved = api.subscriptions.single;
    expect(saved['stop_id'], 's2');
    expect(saved['subscription_route'], [
      {'route_id': routeId},
    ]);
    expect(saved['scope'], 'routes');
    expect(saved['schedule'], 'service_days');
    expect(saved['trigger'], 'minutes');
    expect(saved['trigger_value'], 10);
    expect(saved['notify_passed'], true);

    // Back on the route; then home shows the followed stop.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Kitano-zaka'), findsOneWidget);
    expect(find.text('Follow your stop'), findsNothing);
  });

  testWidgets('a route without patterns shows no bus instead of crashing', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true));
    // A route an editor just created, before it has patterns.
    final state = AppScope.read(tester.element(find.byType(HomeScreen)));
    final json = demoCatalog();
    (json['routes'] as List).single['trip_pattern'] = <Map<String, dynamic>>[];
    state.catalog = Catalog(json);
    await tester.tap(find.text('Morning route A'));
    await tester.pumpAndSettle();
    expect(find.text('No bus today'), findsOneWidget);
  });

  testWidgets('pause alerts for today', (tester) async {
    final api = FakeApi(joined: true);
    api.subscriptions.add({
      'id': 'sub-2',
      'operator_id': opId,
      'pattern_id': patternId,
      'stop_sequence': 2,
      'trigger': 'stops',
      'trigger_value': 1,
      'notify_passed': false,
      'muted_until': null,
    });
    await pumpApp(tester, api: api);
    await tester.tap(find.byTooltip('Alert settings'));
    await tester.pumpAndSettle();
    // One pattern: its name (plain text, often English) is not shown (#17).
    expect(find.text('Morning loop'), findsNothing);

    await tester.ensureVisible(find.text('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-alert')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    final saved = api.subscriptions.single;
    // Paused until the next midnight in Kobe.
    expect(saved['muted_until'], '2026-11-23T15:00:00.000Z');
    expect(saved['trigger'], 'stops');
    expect(find.textContaining('Paused through'), findsOneWidget);
  });

  group('bus marker on the route map', () {
    Json sub(int seq) => {
      'id': 'sub-$seq',
      'operator_id': opId,
      'pattern_id': patternId,
      'trip_instance_id': null,
      'stop_sequence': seq,
      'trigger': 'minutes',
      'trigger_value': 5,
      'notify_passed': false,
      'muted_until': null,
    };

    Future<bool> arrivingFlag(WidgetTester tester, {required String status, required String state4, int followed = 4}) async {
      final api = FakeApi(
        joined: true,
        instances: [
          instance(
            id: 'ti-0730',
            tripId: trip0730,
            serviceDate: '2026-11-23',
            status: status,
            events: [
              event(3, 'departed', arrived: kobe(7, 39), departed: kobe(7, 40)),
              event(4, state4, eta: kobe(7, 42)),
            ],
          ),
        ],
      )..routeVisibility = 'public';
      api.subscriptions.add(sub(followed));
      await pumpApp(tester, api: api, mapStyleUrl: 'https://tiles.example/style.json');
      await openRoute(tester);
      // No stop locations: the map shows "not available" without a platform view.
      return tester.widget<RouteMap>(find.byType(RouteMap)).arriving;
    }

    testWidgets('arriving when the bus approaches a followed stop', (tester) async {
      expect(await arrivingFlag(tester, status: 'active', state4: 'approaching'), isTrue);
    });

    testWidgets('not arriving when the approached stop is not followed', (tester) async {
      expect(await arrivingFlag(tester, status: 'active', state4: 'approaching', followed: 5), isFalse);
    });

    testWidgets('not arriving once the bus is at the stop', (tester) async {
      expect(await arrivingFlag(tester, status: 'active', state4: 'arrived'), isFalse);
    });

    testWidgets('passed stops go to the map muted, as in the list (#101)', (tester) async {
      final api = FakeApi(
        joined: true,
        instances: [
          instance(
            id: 'ti-0730',
            tripId: trip0730,
            serviceDate: '2026-11-23',
            status: 'active',
            events: [
              event(3, 'departed', arrived: kobe(7, 39), departed: kobe(7, 40)),
              event(4, 'upcoming', eta: kobe(7, 46)),
            ],
          ),
        ],
      )..routeVisibility = 'public';
      await pumpApp(tester, api: api, mapStyleUrl: 'https://tiles.example/style.json');
      await openRoute(tester);
      final passed = tester.widget<RouteMap>(find.byType(RouteMap)).passedSequences;
      expect(passed, contains(3));
      expect(passed, isNot(contains(4)));
      expect(passed, isNot(contains(5)));
    });
  });
}
