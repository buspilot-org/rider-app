// Imported routes without a short name have only a long one, which the badge
// then shows: it must not take the room of the text beside it (rider-app#235).
import 'dart:convert';
import 'dart:typed_data';

import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/l10n/app_localizations.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:buspilot_rider/src/ui/find/ride_detail_screen.dart';
import 'package:buspilot_rider/src/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

const _long = 'C3-3：菊池温泉→御代志→山室→坪井→桜町バスターミナル→熊本駅前→蓮台寺入口';
const _other = 'C9-4：杉並台団地→楠団地→清水ヶ丘→三軒町→水道町→桜町バスターミナル→熊本駅前→蓮台寺入口';

/// The test area with two routes at the same stops; with [short], a long
/// short name beside another name.
class _Source extends FakeAreaSource {
  _Source({this.short});
  final String? short;

  @override
  Future<Uint8List> fetchAreaFile(String url) async => utf8.encode(jsonEncode({
    ...areaFile(),
    'routes': [
      for (final (id, name) in [('L1', _long), ('L2', _other)])
        {'id': id, 'ref': toyamaRef(id), 'op': 0, 'gtfsId': id, 'name': {'ja': name}, 'type': 3, 'shortName': ?short},
    ],
    'patterns': [
      for (final i in [0, 1])
        {'route': i, 'stops': [1, 5, 6], 'times': [0, 0, 300, 300, 600, 600]},
    ],
    'calendars': [
      {'op': 0, 'weekdays': 127, 'start': '2026-12-01', 'end': '2027-04-01'},
    ],
    'trips': [
      for (final i in [0, 1])
        {'id': 't$i', 'ref': toyamaRef('t$i'), 'gtfsId': 't$i', 'pattern': i, 'calendar': 0, 'start': 32400 + i * 600},
    ],
  }));
}

void main() {
  setUpAll(initTimeZones);

  final now = DateTime.utc(2026, 12, 20, 3);

  Future<void> open(WidgetTester tester, Widget screen, {String? short}) async {
    tester.view.physicalSize = const Size(1080, 2424);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await pumpApp(tester, now: now, areas: fakeAreas(_Source(short: short)),
        api: FakeApi()..publicRefs.addAll([toyamaRef('L1'), toyamaRef('L2')]));
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => screen));
    await tester.pumpAndSettle();
  }

  AlertSettingsScreen settings() => AlertSettingsScreen(stopId: toyamaRef('stop-kencho'), routeId: toyamaRef('L1'));

  /// Every name of [tile] has room, and the tile is only some lines tall (the
  /// test font is about twice as wide as the app's).
  void expectRoom(WidgetTester tester, Finder tile) {
    expect(tester.getSize(tile).height, lessThan(260));
    for (final name in [_long, _other]) {
      for (final e in find.descendant(of: tile, matching: find.text(name)).evaluate()) {
        expect(e.size!.width, greaterThan(110));
      }
    }
  }

  testWidgets('alert settings: the long name once, whole', (tester) async {
    await open(tester, settings());
    final tile = find.byKey(const Key('alert-route'));
    expectRoom(tester, tile);
    expect(find.descendant(of: tile, matching: find.text(_long)), findsOneWidget);
    expect(tester.widget<RouteBadge>(find.descendant(of: tile, matching: find.byType(RouteBadge))).whole, isTrue);
  });

  const short = '山室・坪井・桜町バスターミナル経由 蓮台寺入口ゆき 急行';

  for (final short in [null, short]) {
    testWidgets('alert settings: choosing routes with long names, ${short == null ? 'no' : 'and a long'} short name', (tester) async {
      await open(tester, settings(), short: short);
      await tester.ensureVisible(find.byKey(const Key('follow-more')));
      await tester.tap(find.byKey(const Key('follow-more')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('buses-some')));
      await tester.tap(find.byKey(const Key('buses-some')));
      await tester.pumpAndSettle();
      for (final (id, name) in [('L1', _long), ('L2', _other)]) {
        final tile = find.byKey(Key('route-${toyamaRef(id)}'));
        await tester.ensureVisible(tile);
        expectRoom(tester, tile);
        expect(find.descendant(of: tile, matching: find.text(name)), findsOneWidget);
      }
    });
  }

  testWidgets('a long short name leaves room for the name beside it: alert settings', (tester) async {
    await open(tester, settings(), short: short);
    expectRoom(tester, find.byKey(const Key('alert-route')));
  });

  testWidgets('a long short name leaves room for the name beside it: home', (tester) async {
    await open(tester, settings(), short: short);
    Navigator.of(tester.element(find.byType(AlertSettingsScreen))).pop();
    await tester.pumpAndSettle();
    final home = find.widgetWithText(ListTile, _long);
    await tester.scrollUntilVisible(home, 200, scrollable: find.byType(Scrollable).first);
    expectRoom(tester, home);
  });

  for (final joined in [false, true]) {
    testWidgets('page of a bus: the long name once, whole${joined ? ', as a link' : ''} (rider-app#237)', (tester) async {
      tester.view.physicalSize = const Size(1080, 2424);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final state = await pumpApp(tester, now: now, areas: fakeAreas(_Source()),
          api: FakeApi()..publicRefs.addAll([if (joined) toyamaRef('L1')]));
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('find-query')), 'kencho');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Timetable'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_long).first);
      await tester.pumpAndSettle();
      expect(find.byType(RideDetailScreen), findsOneWidget);
      expect(state.catalog.route(toyamaRef('L1')) != null, joined);
      final name = find.descendant(of: find.byType(RideDetailScreen), matching: find.text(_long));
      expect(name, findsOneWidget);
      expect(tester.widget<Text>(name).maxLines, isNull);
      expect(find.byKey(ValueKey('route-link-${toyamaRef('L1')}')), joined ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('in a row, the text beside a long badge keeps its room, on a small phone too', (tester) async {
    for (final width in [320.0, 360.0, 800.0]) {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final route = BusRoute({'id': 'r', 'operator_id': 'o', 'name': {'ja': _long}});
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Row(children: [
            BadgeBeside(child: RouteBadge(route: route)),
            const Expanded(child: Text('beside', key: Key('beside'))),
          ]),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(const Key('beside'))).width, greaterThan(width * 0.5));
    }
  });

  testWidgets('an ordinary short name is not cut beside other text, with large text too', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final (width, scale, name) in [
      (320.0, 1.0, '熊本駅前循環線'),
      (360.0, 1.0, '熊本駅前循環線'),
      (360.0, 1.3, '空港連絡バス'),
      (360.0, 2.0, '都心循環'),
      (800.0, 2.0, '熊本駅前循環線'),
    ]) {
      tester.view.physicalSize = Size(width, 700);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final route = BusRoute({'id': 'r', 'operator_id': 'o', 'name': {'ja': name}});
      Future<double> pump(Widget Function(Widget) around) async {
        await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: UnconstrainedBox(child: around(RouteBadge(route: route)))),
        ));
        return tester.getSize(find.byType(RouteBadge)).width;
      }

      expect(await pump((b) => BadgeBeside(child: b)), await pump((b) => b), reason: '$name at $width, text $scale');
    }
  });
}
