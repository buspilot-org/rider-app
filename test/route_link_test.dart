import 'dart:async';

import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:buspilot_rider/src/ui/live_trip_screen.dart';
import 'package:buspilot_rider/src/ui/route_link.dart';
import 'package:buspilot_rider/src/ui/route_map.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:buspilot_rider/src/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// 2026-11-23 hh:mm in Kobe.
DateTime kobe(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

final _link = find.byKey(const ValueKey('route-link-$routeId'));

/// The link's tooltip (material_ui's Tooltip; it leaves the semantics to
/// the link, so find.byTooltip does not see it).
Finder _tooltip(String message) => find.byWidgetPredicate((w) => w is Tooltip && w.message == message);

/// Wherever a route is shown, a tap opens it (#102).
void main() {
  setUpAll(initTimeZones);

  testWidgets('opened for a stop on a tablet held sideways: room for card, map and list', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in const [Size(1024, 768), Size(1133, 744), Size(1366, 1024)]) {
      tester.view.physicalSize = size;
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
              event(2, 'upcoming', eta: kobe(7, 46)),
            ],
          ),
        ],
      )..routeVisibility = 'public';
      await pumpApp(tester, api: api, now: kobe(7, 40), mapStyleUrl: 'https://tiles.example/style.json');
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(
              MaterialPageRoute<void>(
                builder: (_) => const RouteScreen(
                  routeId: routeId,
                  patternId: patternId,
                  highlightSequence: 3,
                  showStopFirst: true,
                ),
              ),
            ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size');
      expect(find.byType(RouteMap), findsOneWidget);
      final list = tester.getRect(find.byKey(const PageStorageKey('route-stops')));
      expect(list.height, greaterThan(30), reason: '$size');
    }
  });

  group('stop card', () {
    testWidgets('the chip opens the route with the bus the card shows', (tester) async {
      // Shin-Kobe at 07:40: the 07:30 bus has left, the card shows the 08:10
      // trip; the route on its own would show the 07:30 trip.
      final api = FakeApi(joined: true)..subscriptions.add(demoFollow(1));
      await pumpApp(tester, api: api, now: kobe(7, 40));
      expect(find.text('Departs from Shin-Kobe Station at 08:10'), findsOneWidget);

      expect(_link, findsOneWidget);
      await tester.tap(_link);
      await tester.pumpAndSettle();
      expect(find.byType(RouteScreen), findsOneWidget);
      expect(find.textContaining('08:10 trip'), findsOneWidget);
      expect(find.textContaining('07:30 trip'), findsNothing);
    });

    testWidgets('a 48 px target with a tooltip, read out as a button', (tester) async {
      final api = FakeApi(joined: true)..subscriptions.add(demoFollow(1));
      await pumpApp(tester, api: api, now: kobe(7, 40));
      final size = tester.getSize(_link);
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(_tooltip('See route A'), findsOneWidget);
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(_link),
        matchesSemantics(label: 'See route A', isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('in Japanese', (tester) async {
      final api = FakeApi(joined: true)..subscriptions.add(demoFollow(1));
      await pumpApp(tester, api: api, now: kobe(7, 40), language: 'ja');
      expect(_tooltip('Aの路線を見る'), findsOneWidget);
    });

    testWidgets('no bus today: the chip still marks the followed stop', (tester) async {
      final api = FakeApi(joined: true)..subscriptions.add(demoFollow(1));
      // Saturday 2026-11-28, 09:00 in Kobe: school days only.
      await pumpApp(tester, api: api, now: DateTime.utc(2026, 11, 28, 0, 0));
      await tester.tap(_link);
      await tester.pumpAndSettle();
      final screen = tester.widget<RouteScreen>(find.byType(RouteScreen));
      expect(screen.patternId, patternId);
      expect(screen.highlightSequence, 1);
    });

    testWidgets('the rest of the card still opens what it did', (tester) async {
      final api = FakeApi(joined: true)..subscriptions.add(demoFollow(1));
      await pumpApp(tester, api: api, now: kobe(7, 40));
      await tester.tap(find.text('Departs from Shin-Kobe Station at 08:10'));
      await tester.pumpAndSettle();
      // The card opens the route at the stop, also with the card's bus.
      expect(find.byType(RouteScreen), findsOneWidget);
      expect(find.textContaining('08:10 trip'), findsOneWidget);
    });
  });

  group('live trip', () {
    testWidgets('the chip on home and in the trip open the route with the trip', (tester) async {
      final api = FakeApi(joined: true)..liveTrips = [liveTrip(routeId: routeId)];
      await pumpApp(tester, api: api, now: kobe(9, 50));

      // Home: the tile opens the trip, its chip the route.
      expect(_link, findsOneWidget);
      await tester.tap(_link);
      await tester.pumpAndSettle();
      expect(find.byType(RouteScreen), findsOneWidget);
      expect(find.byType(LiveTripScreen), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Museum tour'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveTripScreen), findsOneWidget);
      // The trip title stays its own text, not part of the button.
      final handle = tester.ensureSemantics();
      final inBar = find.descendant(of: find.byType(AppBar), matching: _link);
      expect(tester.getSemantics(inBar), matchesSemantics(label: 'See route A', isButton: true, hasTapAction: true));
      expect(find.bySemanticsLabel('Museum tour'), findsWidgets);
      handle.dispose();
      await tester.tap(inBar);
      await tester.pumpAndSettle();
      final screen = tester.widget<RouteScreen>(find.byType(RouteScreen));
      expect(screen.routeId, routeId);
      expect(screen.tripInstanceId, 'live-1');
    });
  });

  testWidgets('a news post about a route opens it', (tester) async {
    final api = FakeApi(joined: true)
      ..posts = [
        {
          'id': 'p-route',
          'operator_id': opId,
          'route_id': routeId,
          'category': 'delay',
          'title': {'en': 'Route A runs late', 'ja': '朝便Aが遅れています'},
          'body': {'en': 'About 10 minutes.', 'ja': '10分ほど遅れています。'},
          'published_at': '2026-11-23T00:00:00Z',
        },
      ];
    await pumpApp(tester, api: api, now: kobe(7, 40));
    await tester.tap(find.byTooltip('News'));
    await tester.pumpAndSettle();
    expect(find.text('Route A runs late'), findsOneWidget);
    // A node of its own: the post is not read out as the button.
    final handle = tester.ensureSemantics();
    expect(tester.getSemantics(_link), matchesSemantics(label: 'See route A', isButton: true, hasTapAction: true));
    handle.dispose();
    await tester.tap(_link);
    await tester.pumpAndSettle();
    expect(find.byType(RouteScreen), findsOneWidget);
  });

  group('alert settings', () {
    testWidgets('from the bell on home: the route at the top opens it at the stop', (tester) async {
      final api = FakeApi(joined: true)..subscriptions.add(demoFollow(1));
      await pumpApp(tester, api: api, now: kobe(7, 40));
      await tester.tap(find.byTooltip('Alert settings'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertSettingsScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('alert-route')));
      await tester.pumpAndSettle();
      final screen = tester.widget<RouteScreen>(find.byType(RouteScreen));
      expect(screen.patternId, patternId);
      expect(screen.highlightSequence, 1);
    });

    testWidgets('a live trip\'s stop: the route opens with that trip and its own pattern', (tester) async {
      final api = FakeApi(joined: true)..liveTrips = [liveTrip(routeId: routeId)];
      final state = await pumpApp(tester, api: api, now: kobe(9, 50));
      await tester.tap(find.text('Museum tour'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sannomiya'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertSettingsScreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('alert-route')));
      await tester.pumpAndSettle();
      final screen = tester.widget<RouteScreen>(find.byType(RouteScreen));
      expect(screen.tripInstanceId, 'live-1');
      expect(screen.patternId, state.liveTrip('live-1')!.patternId);
    });

    testWidgets('the chevron is decorative: the tile is read once', (tester) async {
      final api = FakeApi(joined: true)..subscriptions.add(demoFollow(1));
      await pumpApp(tester, api: api, now: kobe(7, 40));
      await tester.tap(find.byTooltip('Alert settings'));
      await tester.pumpAndSettle();
      final handle = tester.ensureSemantics();
      expect(find.bySemanticsLabel(RegExp('See route')), findsNothing);
      handle.dispose();
    });

    testWidgets('another follow from the route screen: still no link back', (tester) async {
      final api = FakeApi(joined: true)..subscriptions.add(demoFollow(1));
      await pumpApp(tester, api: api, now: kobe(7, 0));
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stop-1')));
      await tester.pumpAndSettle();
      // Already followed: 「another departure」 is further down the list.
      await tester.scrollUntilVisible(
        find.byKey(const Key('follow-another')),
        200,
        scrollable: find.descendant(of: find.byType(AlertSettingsScreen), matching: find.byType(Scrollable)).first,
      );
      await tester.tap(find.byKey(const Key('follow-another')));
      await tester.pumpAndSettle();
      final screen = tester.widget<AlertSettingsScreen>(find.byType(AlertSettingsScreen));
      expect(screen.another, isTrue);
      expect(screen.linkRoute, isFalse);
      expect(tester.widget<ListTile>(find.byKey(const Key('alert-route'))).onTap, isNull);
    });

    testWidgets('from the route screen: no link back to the same route', (tester) async {
      // Before the first bus: every stop is in the list.
      await pumpApp(tester, api: FakeApi(joined: true), now: kobe(7, 0));
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stop-1')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertSettingsScreen), findsOneWidget);
      final tile = tester.widget<ListTile>(find.byKey(const Key('alert-route')));
      expect(tile.onTap, isNull);
      expect(tile.trailing, isNull);
    });
  });

  testWidgets('only routes the rider can see', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true), now: kobe(7, 40));
    expect(canOpenRoute(state.catalog, routeId), isTrue);
    expect(canOpenRoute(state.catalog, 'not-mine'), isFalse);
    expect(canOpenRoute(state.catalog, null), isFalse);
    // A route outside the catalog: a plain chip, no tap, no button.
    final foreign = BusRoute({
      'id': 'not-mine',
      'operator_id': opId,
      'name': {'en': 'Other'},
      'short_name': 'X',
    });
    tester.state<NavigatorState>(find.byType(Navigator).first).push(
      MaterialPageRoute<void>(builder: (_) => Scaffold(body: Center(child: RouteLink(route: foreign)))),
    );
    await tester.pumpAndSettle();
    expect(find.byType(RouteBadge), findsOneWidget);
    expect(find.byKey(const ValueKey('route-link-not-mine')), findsNothing);
    expect(find.byType(InkWell), findsNothing);
    await tester.tap(find.text('X'));
    await tester.pumpAndSettle();
    expect(find.byType(RouteScreen), findsNothing);
  });
}
