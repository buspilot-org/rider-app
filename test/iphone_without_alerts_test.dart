// The iPhone app has no push yet: it offers no alerts and shows no beta card.
// Following a stop stays, for its next bus on home.
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/l10n/app_localizations.dart';
import 'package:buspilot_rider/src/push/push_service.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/fake_push.dart';
import 'fakes/harness.dart';

/// 「お知らせ」 alone is also the name of the news and stays.
final _names = RegExp('alert|notif|remind|told|tell you|通知|知らせる|知らせます|知らせします|到着のお知らせ|お知らせ[はをも]', caseSensitive: false);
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
      api.subscriptions.add({..._follow.toJson(), 'muted_until': muted.toIso8601String(), 'trigger': 'stops', 'trigger_value': 2, 'notify_passed': true});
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
      expect(saved.trigger, AlertTrigger.stops);
      expect(saved.triggerValue, 2);
      expect(saved.notifyPassed, isTrue);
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

  for (final lang in ['en', 'ja']) {
    final ja = lang == 'ja';

    testWidgets('a bus found by search goes on home, without a reminder ($lang)', (tester) async {
      _tall(tester);
      final api = FakeApi();
      // 10:06 in Toyama.
      await pumpApp(tester, api: api, platform: 'ios', language: lang, now: DateTime.utc(2026, 11, 23, 1, 6), areas: fakeAreas(FakeAreaSource()));
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('find-query')), 'nishi');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(ja ? '時刻表' : 'Timetable'));
      await tester.pumpAndSettle();
      _expectNoAlerts(tester);

      final star = find.byKey(ValueKey('dep-follow-${toyamaRef('trip-west-1')}@2026-11-23-1'));
      final add = ja ? 'このバスをホームに追加' : 'Add this bus to home';
      expect(tester.widget<IconButton>(star).tooltip, add);
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('ride-follow')), matching: find.text(add)), findsOneWidget);
      _expectNoAlerts(tester);
      Navigator.of(tester.element(find.byKey(const ValueKey('ride-follow')))).pop();
      await tester.pumpAndSettle();

      await tester.tap(star);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('find-follow-min-5')), findsNothing);
      _expectNoAlerts(tester);
      await tester.tap(find.byKey(const ValueKey('find-follow-save')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      // The same follow as on Android with the choices left as they are.
      final made = Subscription.fromJson(api.subscriptions.single);
      expect((made.trigger, made.triggerValue, made.notifyPassed, made.mutedUntil), (AlertTrigger.minutes, 5, false, null));
      expect(api.subscriptions.single['trip_ref'], toyamaRef('trip-west-1'));
      expect(made.schedule.days, FollowDays.serviceDays);
      expect(find.descendant(of: star, matching: find.byIcon(Icons.star)), findsOneWidget);
      _expectNoAlerts(tester);

      await tester.tap(star);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('find-follow-settings')), findsOneWidget);
      _expectNoAlerts(tester);
    });

    testWidgets('dialogs and the pause note ($lang)', (tester) async {
      final app = await pumpApp(tester, api: FakeApi(joined: true), platform: 'ios', language: lang);
      final l = lookupAppLocalizations(Locale(lang));
      final off = app.alertsWord;
      expect(off, 'off');
      for (final text in [
        l.leaveConfirmBody(off),
        l.deleteConfirmBody(off),
        l.removeRouteConfirmBody(off),
        l.followPaused('X', off),
        l.followPausedNoName(off),
        l.followWaitingNew(off),
        l.followStoppedWaiting(off),
        l.followTeamNote('U-10', off),
        l.findFollowPublisher(off),
      ]) {
        expect(text, isNot(contains(_names)));
      }
    });
  }

  testWidgets('once push works on the iPhone, the alerts are back', (tester) async {
    _tall(tester);
    final api = FakeApi(joined: true)..subscriptions.add(_follow.toJson());
    await pumpApp(tester, api: api, platform: 'ios', push: FakePush());
    await tester.tap(find.byTooltip('Alert settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(find.text('Pause alerts'), findsOneWidget);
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
