// The iPhone app has no push yet: it offers no alerts and shows no beta card.
// Following a stop stays, for its next bus on home.
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/push/push_service.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/fake_push.dart';
import 'fakes/harness.dart';

final _names = RegExp('alert|notif|remind|通知|お知らせします|お知らせは', caseSensitive: false);
final _bells = {
  Icons.notifications_none,
  Icons.notifications_outlined,
  Icons.notifications_active,
  Icons.notifications_paused_outlined,
  Icons.notifications_off_outlined,
  Icons.add_alert_outlined,
};

/// No text, tooltip, screen reader label or icon on the screen names alerts.
void _expectNoAlerts(WidgetTester tester) {
  expect(find.textContaining(_names, findRichText: true), findsNothing);
  expect(find.byWidgetPredicate((w) => w is Tooltip && _names.hasMatch(w.message ?? '')), findsNothing);
  expect(find.byWidgetPredicate((w) => w is Semantics && _names.hasMatch(w.properties.label ?? '')), findsNothing);
  expect(find.byWidgetPredicate((w) => w is Icon && _bells.contains(w.icon)), findsNothing);
}

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 15000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Json _notice(String id, String kind, String reason, [Json extra = const {}]) => {
  'id': id,
  'subscription_id': 'gone',
  'kind': kind,
  'reason': reason,
  'scope': 'routes',
  'stop_id': 's4',
  'stop_name': {'en': 'Motomachi', 'ja': '元町'},
  'route_ids': [routeId],
  'created_at': '2026-11-23T00:00:00Z',
  ...extra,
};

final _follow = Subscription(id: 'f1', operatorId: opId, stopId: 's4', routeIds: [routeId], triggerValue: 5);

void main() {
  setUpAll(initTimeZones);

  for (final lang in ['en', 'ja']) {
    testWidgets('the settings of a follow: which buses, but no alerts ($lang)', (tester) async {
      _tall(tester);
      final api = FakeApi(joined: true);
      final muted = DateTime.utc(2027);
      api.subscriptions.add({..._follow.toJson(), 'muted_until': muted.toIso8601String(), 'trigger_value': 10});
      final state = await pumpApp(tester, api: api, platform: 'ios', language: lang);
      _expectNoAlerts(tester);

      await tester.tap(find.byTooltip(lang == 'ja' ? 'フォローの設定' : 'Follow settings'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertSettingsScreen), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
      _expectNoAlerts(tester);

      await tester.tap(find.byKey(const Key('save-alert')));
      await tester.pump(const Duration(milliseconds: 500));
      _expectNoAlerts(tester);
      await tester.pumpAndSettle();
      // What another phone of the rider or an earlier version set stays.
      final saved = state.catalog.subscriptions.single;
      expect(saved.triggerValue, 10);
      expect(saved.mutedUntil, muted);
    });

    testWidgets('a stop can still be followed from the route ($lang)', (tester) async {
      _tall(tester);
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api, platform: 'ios', language: lang);
      await tester.tap(find.text(lang == 'ja' ? '朝便A' : 'Morning route A').first);
      await tester.pumpAndSettle();
      _expectNoAlerts(tester);
      await tester.tap(find.byIcon(Icons.star_border).first);
      await tester.pumpAndSettle();
      _expectNoAlerts(tester);
      await tester.tap(find.byKey(const Key('save-alert')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(api.subscriptions, hasLength(1));
      expect(find.byIcon(Icons.star), findsOneWidget);
      _expectNoAlerts(tester);
    });

    testWidgets('notes about follows that ended or changed ($lang)', (tester) async {
      _tall(tester);
      final api = FakeApi(joined: true);
      // The follow the moved ones go on with.
      api.subscriptions.add(_follow.toJson());
      api.followNotices.addAll([
        _notice('a', 'ended', 'stop_removed'),
        _notice('b', 'narrowed', 'route_removed'),
        _notice('c', 'ended', 'route_removed'),
        _notice('d', 'ended', 'route_removed', {'route_ids': <String>['unknown']}),
        _notice('e', 'narrowed', 'route_removed', {'route_ids': <String>['unknown']}),
        _notice('f', 'ended', 'trip_removed', {'trip_id': 'deleted', 'trip_stop_time': 27900}),
        _notice('g', 'ended', 'trip_removed', {'trip_id': 'deleted'}),
        _notice('h', 'ended', 'trip_skips_stop', {'trip_id': trip0810}),
        _notice('i', 'ended', 'trip_skips_stop', {'trip_id': 'deleted'}),
        _notice('j', 'ended', 'no_access'),
        _notice('k', 'ended', 'no_access', {'audience_name': {'en': 'U-10', 'ja': 'U-10'}}),
        for (final (id, from, to) in [('l', 27120, 27300), ('m', 27120, 27120), ('n', 27120, null)])
          _notice(id, 'moved', 'trip_removed', {'trip_id': trip0730, 'trip_stop_time': from, 'new_subscription_id': 'f1', 'new_trip_id': trip0810, 'new_trip_stop_time': to}),
      ]);
      await pumpApp(tester, api: api, platform: 'ios', language: lang);
      expect(find.byKey(const Key('notice-close')), findsNWidgets(14));
      _expectNoAlerts(tester);
    });
  }

  testWidgets('find a bus: no reminder at a stop or for one bus', (tester) async {
    await pumpApp(tester, api: FakeApi(), platform: 'ios', now: DateTime.utc(2026, 11, 23, 1), areas: fakeAreas(FakeAreaSource()));
    await tester.tap(find.byKey(const ValueKey('find-field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('find-query')), 'nishi');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Timetable'));
    await tester.pumpAndSettle();
    _expectNoAlerts(tester);
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ride-follow')), findsNothing);
    _expectNoAlerts(tester);
  });

  testWidgets('no beta card on the iPhone', (tester) async {
    await pumpApp(tester, api: FakeApi(), platform: 'ios', store: await freshStore(betaNoteClosed: false));
    expect(find.text('No bus services yet'), findsOneWidget);
    expect(find.byKey(const Key('beta-note')), findsNothing);
  });

  test('alerts are offered on Android always, on the iPhone once push works', () async {
    final store = await freshStore();
    AppState app(String platform, PushService push) => AppState(api: FakeApi(), store: store, platform: platform, push: push);
    expect(app('android', const NoPushService()).offersAlerts, isTrue);
    expect(app('ios', const NoPushService()).offersAlerts, isFalse);
    expect(app('ios', FakePush()).offersAlerts, isTrue);
  });
}
