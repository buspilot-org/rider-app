// Follow a stop (rider-app#53, server#73): the one-tap default, the
// options under "More options", the follow in one line, and the note when a
// follow ends or loses routes.
import 'dart:async';

import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/push/push_alert.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:buspilot_rider/src/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// 2026-11-23 hh:mm in Kobe (a Monday).
DateTime kobe(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

Future<void> _openStop(WidgetTester tester, int seq, {String route = 'Morning route A'}) async {
  await tester.tap(find.text(route).first);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('stop-$seq')));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  // The follow screen is a lazy list: scroll until it is built.
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).last);
  // Built in the cache area is not on screen yet.
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  // Pinned at the bottom: no scrolling to follow.
  await tester.tap(find.byKey(const Key('save-alert')));
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pumpAndSettle();
}

String _summary(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('follow-summary'))).data!;

void main() {
  setUpAll(initTimeZones);

  group('a paused follow (server#260)', () {
    const en =
        'Live times and alerts are paused for now. When they start again, you don\'t need to do anything. '
        'To check whether your bus runs, please ask Kitano Demo International School.';
    final note = find.byKey(const ValueKey('follow-paused'));

    Json paused() => {
      ...Subscription(id: 'f1', operatorId: opId, stopId: 's4', routeIds: [routeId]).toJson(),
      'live_paused_at': '2026-11-22T10:00:00Z',
    };

    test('is kept in the cache and through changed settings, and never sent', () {
      final s = Subscription.fromJson(paused());
      expect(s.livePausedAt, DateTime.utc(2026, 11, 22, 10));
      expect(Subscription.fromJson(s.toJson()).livePausedAt, s.livePausedAt);
      expect(s.copyWith(triggerValue: 10).livePausedAt, s.livePausedAt);
      expect(s.settingsJson().containsKey('live_paused_at'), isFalse);
    });

    testWidgets('says so on its card, beside the follow; gone once the server clears it', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add(paused());
      final state = await pumpApp(tester, api: api);
      expect(tester.widget<Text>(note).data, en);
      expect(_summary(tester), 'Morning route A · Every day · 5 min before');

      api.subscriptions.single['live_paused_at'] = null;
      await tester.runAsync(state.refresh);
      await tester.pumpAndSettle();
      expect(note, findsNothing);
    });

    testWidgets('in Japanese', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add(paused());
      await pumpApp(tester, api: api, language: 'ja');
      expect(tester.widget<Text>(note).data, startsWith('バスの現在地と到着のお知らせは、いまお休みしています。'));
    });

    testWidgets('also in the evening, beside the last bus that is over', (tester) async {
      final api = FakeApi(joined: true, instances: [
        instance(id: 'i1', tripId: trip0810, serviceDate: '2026-11-23', status: 'completed', events: [
          event(4, 'departed', arrived: kobe(8, 25), departed: kobe(8, 26)),
        ]),
      ]);
      api.subscriptions.add(paused());
      await pumpApp(tester, api: api, now: kobe(17, 5));
      expect(note, findsOneWidget);
    });

    testWidgets('and in its alert settings', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add(paused());
      final state = await pumpApp(tester, api: api);
      await tester.tap(find.byTooltip('Alert settings'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertSettingsScreen), findsOneWidget);
      expect(tester.widget<Text>(note).data, en);

      api.subscriptions.single['live_paused_at'] = null;
      await tester.runAsync(state.refresh);
      await tester.pumpAndSettle();
      expect(find.byType(AlertSettingsScreen), findsOneWidget);
      expect(note, findsNothing);
    });
  });

  group('the follow screen', () {
    testWidgets('one tap: this route, every day it runs, 5 min before; details stay folded', (tester) async {
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api);
      await _openStop(tester, 4);
      // Folded, with what is set in one line.
      expect(find.text('More options'), findsOneWidget);
      expect(find.text('Morning route A · Every day'), findsOneWidget);
      expect(find.text('Which buses'), findsNothing);
      await _save(tester);

      final saved = api.subscriptions.single;
      expect(saved['scope'], 'routes');
      expect(saved['stop_id'], 's4');
      expect(saved['subscription_route'], [
        {'route_id': routeId},
      ]);
      expect(saved['schedule'], 'service_days');
      expect(saved['trigger_value'], 5);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_summary(tester), 'Morning route A · Every day · 5 min before');
    });

    testWidgets('any bus at this stop', (tester) async {
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api);
      await _openStop(tester, 4);
      await _tap(tester, find.byKey(const Key('follow-more')));
      // One route here: no "some routes" choice.
      expect(find.byKey(const Key('buses-some')), findsNothing);
      await _tap(tester, find.byKey(const Key('buses-any')));
      await _save(tester);
      final saved = api.subscriptions.single;
      expect(saved['scope'], 'stop');
      expect(saved['subscription_route'], isEmpty);
    });

    testWidgets('only one bus: the next departure is chosen, the rider can change it', (tester) async {
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api);
      await _openStop(tester, 4);
      await _tap(tester, find.byKey(const Key('follow-more')));
      await _tap(tester, find.byKey(const Key('buses-one')));
      // 07:40 now: the 07:45 bus at Motomachi.
      final next = tester.widget<ChoiceChip>(find.byKey(const Key('departure-$trip0730')));
      expect(next.selected, isTrue);
      await _tap(tester, find.byKey(const Key('departure-$trip0810')));
      await _save(tester);
      final saved = api.subscriptions.single;
      expect(saved['scope'], 'trip');
      expect(saved['trip_id'], trip0810);
      expect(saved['subscription_route'], isEmpty);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_summary(tester), 'Bus at 08:25 · Every day · 5 min before');
      // The 07:45 bus is not this follow's: the card shows 08:25.
      expect(find.text('Arrives at Motomachi at 08:25'), findsOneWidget);
    });

    testWidgets('chosen days: weekdays by default, none chosen asks for one', (tester) async {
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api);
      await _openStop(tester, 4);
      await _tap(tester, find.byKey(const Key('follow-more')));
      await _tap(tester, find.byKey(const Key('days-weekdays')));
      for (var i = 0; i < 5; i++) {
        expect(tester.widget<FilterChip>(find.byKey(Key('weekday-$i'))).selected, isTrue);
      }
      // Monday and Wednesday only.
      for (final i in [1, 3, 4]) {
        await _tap(tester, find.byKey(Key('weekday-$i')));
      }
      await _save(tester);
      final saved = api.subscriptions.single;
      expect(saved['schedule'], 'weekdays');
      expect(saved['weekdays'], 1 | 4);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_summary(tester), 'Morning route A · Mon, Wed · 5 min before');
    });

    testWidgets('no day chosen: the save button waits and says why', (tester) async {
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api);
      await _openStop(tester, 4);
      await _tap(tester, find.byKey(const Key('follow-more')));
      await _tap(tester, find.byKey(const Key('days-weekdays')));
      for (var i = 0; i < 5; i++) {
        await _tap(tester, find.byKey(Key('weekday-$i')));
      }
      expect(find.text('Choose at least one day.'), findsOneWidget);
      final save = tester.widget<FilledButton>(find.byKey(const Key('save-alert')));
      expect(save.onPressed, isNull);
    });

    testWidgets('only once, on a date; not shown on home before or after its day', (tester) async {
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api);
      await _openStop(tester, 4);
      await _tap(tester, find.byKey(const Key('follow-more')));
      await _tap(tester, find.byKey(const Key('days-once')));
      // The date picker opens on tomorrow.
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Only on Nov 24'), findsOneWidget);
      // A one-time follow has no pause.
      expect(find.text('Pause alerts'), findsNothing);
      await _save(tester);
      final saved = api.subscriptions.single;
      expect(saved['schedule'], 'once');
      expect(saved['on_date'], '2026-11-24');

      await tester.pageBack();
      await tester.pumpAndSettle();
      // Today is not its day: no bus for this follow today.
      expect(_summary(tester), 'Morning route A · Nov 24 only · 5 min before');
      expect(find.text('No bus today'), findsOneWidget);
    });

    testWidgets('several routes at the stop: checkboxes, at least one', (tester) async {
      final api = FakeApi(joined: true)..withSecondRoute = true;
      // Before the 07:30 trip: the whole stop list (no compact list).
      await pumpApp(tester, api: api, now: DateTime.utc(2026, 11, 22, 22, 0));
      await _openStop(tester, 2);
      await _tap(tester, find.byKey(const Key('follow-more')));
      await _tap(tester, find.byKey(const Key('buses-some')));
      // This route is ticked; add the evening route.
      expect(tester.widget<CheckboxListTile>(find.byKey(const Key('route-$routeId'))).value, isTrue);
      await _tap(tester, find.byKey(const Key('route-$routeB')));
      await _save(tester);
      final saved = api.subscriptions.single;
      expect(saved['scope'], 'routes');
      expect(saved['subscription_route'], [
        {'route_id': routeId},
        {'route_id': routeB},
      ]);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_summary(tester), 'Morning route A, Evening route B · Every day · 5 min before');
    });

    testWidgets('changing what a follow covers makes a new follow, then removes the old one', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add(demoFollow(4, id: 'old'));
      await pumpApp(tester, api: api);
      await _openStop(tester, 4);
      await tester.scrollUntilVisible(find.text('Save'), 200);
      await _tap(tester, find.byKey(const Key('follow-more')));
      await _tap(tester, find.byKey(const Key('buses-any')));
      await _save(tester);
      final saved = api.subscriptions.single;
      expect(saved['id'], isNot('old'));
      expect(saved['scope'], 'stop');
      final save = api.calls.indexOf('saveSubscription:s4');
      expect(save, greaterThanOrEqualTo(0));
      // The old follow stays until the new one is there.
      expect(api.calls.sublist(save), contains('catalog'));
    });

    testWidgets('a second alert for the same stop', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add(demoFollow(4, id: 'first'));
      await pumpApp(tester, api: api);
      await _openStop(tester, 4);
      await _tap(tester, find.byKey(const Key('follow-another')));
      // A new follow, not the first one.
      await tester.scrollUntilVisible(find.text('Follow this stop'), 200);
      await _tap(tester, find.byKey(const Key('follow-more')));
      await _tap(tester, find.byKey(const Key('buses-one')));
      await _save(tester);
      expect(api.subscriptions, hasLength(2));
      expect(api.subscriptions.first['id'], 'first');
      expect(api.subscriptions.last['scope'], 'trip');
    });

    testWidgets('Japanese: the details and the one-line follow', (tester) async {
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api, language: 'ja');
      await _openStop(tester, 4, route: '朝便A');
      await _tap(tester, find.text('詳しく設定'));
      expect(find.text('朝便Aのバス'), findsOneWidget);
      expect(find.text('この停留所に来るすべてのバス'), findsOneWidget);
      expect(find.text('1本だけ'), findsOneWidget);
      expect(find.text('バスが走る日は毎日'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('days-weekdays')));
      await _save(tester);
      // Back from the route to home.
      Navigator.of(tester.element(find.text('ほかの便'))).pop();
      await tester.pumpAndSettle();
      expect(_summary(tester), '朝便A・平日・5分前');
    });
  });

  group('loops', () {
    testWidgets('a stop served twice by a trip: each pass counts, no extra question', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add(demoFollow(2));
      final state = await pumpApp(tester, api: api, now: kobe(6, 0));
      await tester.pumpAndSettle();
      final visits = followVisits(
        catalog: state.catalog,
        follow: state.catalog.subscriptions.single,
        instances: state.instances,
        now: kobe(6, 0),
      );
      // Two trips, two passes each: 07:35, 07:51, 08:15, 08:31.
      expect(visits.map((v) => v.position!.sequence), [2, 5, 2, 5]);
    });
  });

  group('when a follow ends or loses routes', () {
    Json notice(String id, String kind, String reason, {Json extra = const {}}) => {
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

    testWidgets('a calm note on home; OK marks it read', (tester) async {
      final api = FakeApi(joined: true);
      api.followNotices.add(notice('n1', 'ended', 'routes_gone'));
      await pumpApp(tester, api: api);
      expect(find.text('Morning route A no longer stops at Motomachi. Alerts for this stop have stopped.'), findsOneWidget);
      // No hint to follow a stop while the note is there.
      expect(find.text('Follow your stop'), findsNothing);
      await tester.tap(find.byKey(const Key('notice-close')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(api.calls, contains('dismissFollowNotice:n1'));
      expect(find.byKey(const Key('notice-close')), findsNothing);
    });

    testWidgets('each reason in plain words, en and ja', (tester) async {
      // A tall phone: all six notes on screen.
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final api = FakeApi(joined: true);
      api.followNotices.addAll([
        notice('a', 'ended', 'stop_removed'),
        notice('b', 'narrowed', 'route_removed', extra: {
          'route_names': [
            {'en': 'Evening route B', 'ja': '夕便B'},
          ],
        }),
        notice('c', 'ended', 'trip_removed', extra: {'scope': 'trip', 'trip_id': 'deleted', 'trip_start_time': 27000, 'trip_stop_time': 27900}),
        notice('d', 'ended', 'trip_skips_stop', extra: {'scope': 'trip', 'trip_id': trip0810}),
        notice('e', 'ended', 'no_access', extra: {'route_ids': <String>['unknown']}),
        notice('f', 'ended', 'routes_gone', extra: {'route_ids': <String>['unknown']}),
      ]);
      await pumpApp(tester, api: api);
      for (final text in [
        'Motomachi is no longer a bus stop. Alerts for this stop have stopped.',
        'Evening route B no longer stops at Motomachi. Alerts for your other routes go on.',
        'The 07:45 bus at Motomachi no longer runs. Alerts for this stop have stopped.',
        // The departure still exists: when it starts, from the timetable.
        'The bus leaving at 08:10 no longer stops at Motomachi. Alerts for this stop have stopped.',
        'The route at Motomachi is no longer shown on this phone. Alerts for this stop have stopped.',
        // A route the phone cannot name any more.
        'The routes you chose no longer stop at Motomachi. Alerts for this stop have stopped.',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }

      await pumpApp(tester, api: api, language: 'ja');
      for (final text in [
        '停留所「元町」はなくなりました。通知を止めました。',
        '夕便Bは「元町」に止まらなくなりました。ほかの路線の通知は続きます。',
        '「元町」の07:45の便はなくなりました。通知を止めました。',
        '08:10発の便は「元町」に止まらなくなりました。通知を止めました。',
        '「元町」の路線は、この端末では表示できなくなりました。通知を止めました。',
        '選んだ路線は「元町」に止まらなくなりました。通知を止めました。',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    });

    testWidgets('a nearby stop the phone knows: offered, and following it closes the note', (tester) async {
      final api = FakeApi(joined: true);
      api.followNotices.add(notice('n1', 'ended', 'stop_removed', extra: {
        'nearby_stop_id': 's3',
        'nearby_stop_name': {'en': 'Sannomiya', 'ja': '三宮'},
      }));
      await pumpApp(tester, api: api);
      await tester.tap(find.text('Follow Sannomiya nearby'));
      await tester.pumpAndSettle();
      await _save(tester);
      expect(api.subscriptions.single['stop_id'], 's3');
      expect(api.calls, contains('dismissFollowNotice:n1'));
    });

    testWidgets('a nearby stop the phone does not know: not offered', (tester) async {
      final api = FakeApi(joined: true);
      api.followNotices.add(notice('n1', 'ended', 'stop_removed', extra: {'nearby_stop_id': 'elsewhere'}));
      await pumpApp(tester, api: api);
      expect(find.byKey(const Key('notice-nearby')), findsNothing);
    });

    test('a pushed note is read as one', () {
      final a = PushAlert.fromData({'v': '1', 'type': 'follow_notice', 'notice_id': 'n1'}, title: 't', body: 'b');
      expect(a?.kind, AlertKind.followNotice);
      // Paused live times (server#260) come the same way, without a notice.
      final p = PushAlert.fromData({'v': '1', 'type': 'follow_notice', 'kind': 'paused'}, title: 't', body: 'b');
      expect(p?.kind, AlertKind.followNotice);
    });
  });

  group('schedule', () {
    test('every day, chosen weekdays, once', () {
      final monday = DateTime.utc(2026, 11, 23);
      final saturday = DateTime.utc(2026, 11, 28);
      const daily = FollowSchedule.serviceDays();
      expect(daily.covers(saturday), isTrue);
      const weekdays = FollowSchedule.weekdays(mondayToFriday);
      expect(weekdays.covers(monday), isTrue);
      expect(weekdays.covers(saturday), isFalse);
      final once = FollowSchedule.once(saturday);
      expect(once.covers(monday), isFalse);
      expect(once.covers(saturday), isTrue);
      expect(once.isOver(saturday), isFalse);
      expect(once.isOver(saturday.add(const Duration(days: 1))), isTrue);
    });

    testWidgets('a one-time follow after its day is not on home', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add(demoFollow(4, extra: {'schedule': 'once', 'on_date': '2026-11-20'}));
      await pumpApp(tester, api: api);
      expect(find.byKey(const ValueKey('follow-summary')), findsNothing);
      expect(find.text('Follow your stop'), findsOneWidget);
    });

    testWidgets('a one-time follow after its day: the stop starts afresh', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add(demoFollow(4, extra: {'schedule': 'once', 'on_date': '2026-11-20'}));
      await pumpApp(tester, api: api);
      await _openStop(tester, 4);
      await tester.scrollUntilVisible(find.text('Follow this stop'), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text('Unfollow'), findsNothing);
    });

    testWidgets('a followed departure taken off the timetable: said on the follow screen', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add({
        ...demoFollow(4),
        'scope': 'trip',
        'trip_id': 'gone',
        'subscription_route': <Json>[],
      });
      final state = await pumpApp(tester, api: api);
      // Not on home (no bus of it any more): the server ends it with a note.
      expect(find.byKey(const ValueKey('follow-summary')), findsNothing);
      unawaited(
        Navigator.of(tester.element(find.byType(HomeScreen))).push(
          MaterialPageRoute<void>(
            builder: (_) => AlertSettingsScreen(subscription: state.catalog.subscriptions.single),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('This bus is no longer on the timetable. Choose another one.'), findsOneWidget);
    });

    testWidgets('weekend-only follow on a Monday: no bus today for it', (tester) async {
      final api = FakeApi(joined: true);
      api.subscriptions.add(demoFollow(4, extra: {'schedule': 'weekdays', 'weekdays': saturdayAndSunday}));
      await pumpApp(tester, api: api);
      expect(_summary(tester), 'Morning route A · Weekends · 5 min before');
      expect(find.text('No bus today'), findsOneWidget);
    });
  });
}
