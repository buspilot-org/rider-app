// A follow that moved to the new timetable (rider-app#250, server#487): the
// server made another follow for the bus that comes in its place.
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/push/push_alert.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_push.dart';
import 'fakes/harness.dart';

Subscription _follow(String id, String tripId) =>
    Subscription(id: id, operatorId: opId, stopId: 's4', tripId: tripId, triggerValue: 5);

Json _notice({int? from = 27120, int? to = 27300, String id = 'n1', String old = 'old', String now = 'new'}) => {
  'id': id,
  'subscription_id': old,
  'kind': 'moved',
  'reason': 'trip_removed',
  'scope': 'trip',
  'stop_id': 's4',
  'stop_name': {'en': 'Motomachi', 'ja': '元町'},
  'trip_id': trip0730,
  'trip_stop_time': from,
  'new_subscription_id': now,
  'new_trip_id': trip0810,
  'new_trip_stop_time': to,
  'route_ids': [routeId],
  'created_at': '2026-11-23T00:00:00Z',
};

/// As the server's job does it.
void _move(FakeApi api, {String old = 'old', String now = 'new', bool notice = true}) {
  final row = api.subscriptions.where((s) => s['id'] == old).firstOrNull;
  api.subscriptions.removeWhere((s) => s['id'] == old);
  if (row != null && !api.subscriptions.any((s) => s['id'] == now)) {
    api.subscriptions.add({...row, 'id': now, 'trip_id': trip0810});
  }
  if (notice) api.followNotices.add(_notice(old: old, now: now, id: 'n-$old'));
}

Future<void> _settle(WidgetTester tester, AppState state) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => state.refresh());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
  }
  expect(state.follows.queue.hasWaiting, isFalse);
}

void main() {
  setUpAll(initTimeZones);

  testWidgets('says calmly what changed, en and ja', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final api = FakeApi(joined: true)
      ..subscriptions.add(_follow('new', trip0810).toJson())
      ..followNotices.addAll([_notice(), _notice(id: 'n2', to: 27120), _notice(id: 'n3', to: null)]);
    await pumpApp(tester, api: api);
    for (final text in [
      'There is a new timetable. Your 07:32 bus at Motomachi now comes at 07:35. Your alerts continue for the 07:35 bus.',
      'There is a new timetable. Your alerts for the 07:32 bus at Motomachi continue as before.',
      'There is a new timetable. Your alerts for Motomachi continue with the bus at the new time.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byIcon(Icons.notifications_off_outlined), findsNothing, reason: 'nothing ended');
    await pumpApp(tester, api: api, language: 'ja');
    for (final text in [
      '時刻表が新しくなりました。「元町」の07:32のバスは07:35になりました。お知らせは07:35のバスで続きます。',
      '時刻表が新しくなりました。「元町」の07:32のバスのお知らせは、これまでどおり届きます。',
      '時刻表が新しくなりました。「元町」のお知らせは、新しい時刻のバスで続きます。',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('a tap on the note opens the follow that goes on', (tester) async {
    final api = FakeApi(joined: true)
      ..subscriptions.add(_follow('new', trip0810).toJson())
      ..followNotices.add(_notice());
    await pumpApp(tester, api: api);
    await tester.tap(find.textContaining('There is a new timetable'));
    await tester.pumpAndSettle();
    expect(tester.widget<AlertSettingsScreen>(find.byType(AlertSettingsScreen)).subscription?.id, 'new');
  });

  testWidgets('a tap on the push opens it too, also when the phone does not know it yet', (tester) async {
    final api = FakeApi(joined: true)..subscriptions.add(_follow('old', trip0730).toJson());
    final push = FakePush();
    await pumpApp(tester, api: api, push: push);
    _move(api);
    push.opened.add(PushAlert.fromData({'v': '1', 'type': 'follow_notice', 'kind': 'moved', 'new_subscription_id': 'new'})!);
    await tester.pumpAndSettle();
    expect(tester.widget<AlertSettingsScreen>(find.byType(AlertSettingsScreen)).subscription?.id, 'new');
  });

  test('other pushes have no follow to open', () {
    final a = PushAlert.fromData({'v': '1', 'type': 'follow_notice', 'kind': 'ended', 'new_subscription_id': ''});
    expect(a?.newSubscriptionId, isNull);
  });

  group('a change made without signal', () {
    /// Changes the old follow offline; the server moves it before that
    /// arrives. The follows on the server afterwards.
    Future<List<Json>> after(
      WidgetTester tester,
      Future<void> Function(AppState state, Subscription old) change, {
      bool ownNew = false,
      bool notice = true,
    }) async {
      final api = FakeApi(joined: true)..subscriptions.add(_follow('old', trip0730).toJson());
      if (ownNew) api.subscriptions.add(_follow('new', trip0810).toJson());
      await pumpApp(tester, api: api);
      final state = AppScope.read(tester.element(find.byType(Scaffold).first));
      api.offline = true;
      await tester.runAsync(() => change(state, state.catalog.subscriptions.firstWhere((s) => s.id == 'old')));
      _move(api, notice: notice);
      api.offline = false;
      await _settle(tester, state);
      expect([for (final s in state.catalog.subscriptions) s.id], [for (final s in api.subscriptions) s['id']]);
      return api.subscriptions;
    }

    testWidgets('other minutes: for the bus that comes in its place', (tester) async {
      final left = await after(tester, (s, old) => s.follows.save(old.copyWith(triggerValue: 10), previous: old));
      expect([for (final f in left) (f['id'], f['trigger_value'])], [('new', 10)]);
    });

    testWidgets('stopped: that one stops', (tester) async {
      expect(await after(tester, (s, old) => s.follows.unfollow(old)), isEmpty);
    });

    testWidgets("stopped, but the other bus was the rider's own follow: it stays", (tester) async {
      final left = await after(tester, (s, old) => s.follows.unfollow(old), ownNew: true);
      expect([for (final f in left) f['id']], ['new']);
    });

    testWidgets('changed to all buses: that one follow, not both', (tester) async {
      final left = await after(
        tester,
        (s, old) => s.follows.save(old.copyWith(clearTrip: true, routeIds: [routeId]), previous: old),
      );
      expect(left, hasLength(1));
      expect(left.single['trip_id'], isNull);
    });

    testWidgets('two buses became one: stopping one keeps the alert of the other', (tester) async {
      for (final both in [false, true]) {
        final api = FakeApi(joined: true)
          ..subscriptions.addAll([_follow('old', trip0730).toJson(), _follow('old2', 'trip-x').toJson()]);
        final state = await pumpApp(tester, api: api);
        api.offline = true;
        for (final s in [...state.catalog.subscriptions]) {
          if (both || s.id == 'old') await tester.runAsync(() => state.follows.unfollow(s));
        }
        _move(api);
        _move(api, old: 'old2');
        api.offline = false;
        await _settle(tester, state);
        expect([for (final f in api.subscriptions) f['id']], both ? isEmpty : ['new'], reason: 'both: $both');
      }
    });

    testWidgets('two buses became one, both changed to something else: no third follow', (tester) async {
      final api = FakeApi(joined: true)
        ..subscriptions.addAll([_follow('old', trip0730).toJson(), _follow('old2', 'trip-x').toJson()]);
      final state = await pumpApp(tester, api: api);
      final (a, b) = (state.catalog.subscriptions[0], state.catalog.subscriptions[1]);
      api.offline = true;
      await tester.runAsync(() async {
        await state.follows.save(a.copyWith(clearTrip: true, routeIds: [routeId]), previous: a);
        await state.follows.save(b.copyWith(tripId: trip0730), previous: b);
      });
      _move(api);
      _move(api, old: 'old2');
      api.offline = false;
      await _settle(tester, state);
      expect([for (final f in api.subscriptions) f['trip_id']], unorderedEquals([null, trip0730]));
    });

    testWidgets('notes that come one after the other: a change still arrives', (tester) async {
      final api = FakeApi(joined: true)
        ..subscriptions.addAll([_follow('old', trip0730).toJson(), _follow('old2', 'trip-x').toJson()]);
      final state = await pumpApp(tester, api: api);
      final second = state.catalog.subscriptions[1];
      _move(api);
      _move(api, old: 'old2', notice: false);
      await _settle(tester, state);
      api.followNotices.add(_notice(id: 'later', old: 'old2'));
      await _settle(tester, state);
      await tester.runAsync(() => state.follows.save(second.copyWith(triggerValue: 10), previous: second));
      await _settle(tester, state);
      expect(api.subscriptions.single['trigger_value'], 10);
    });

    testWidgets('the answer to a change got lost: still one follow', (tester) async {
      final api = FakeApi(joined: true)..subscriptions.add(_follow('old', trip0730).toJson());
      final state = await pumpApp(tester, api: api);
      final old = state.catalog.subscriptions.single;
      _move(api);
      api.loseAnswer = true;
      await tester.runAsync(
        () => state.follows.save(old.copyWith(clearTrip: true, routeIds: [routeId]), previous: old),
      );
      await _settle(tester, state);
      expect(api.subscriptions, hasLength(1));
      expect(api.subscriptions.single['trip_id'], isNull);
    });

    testWidgets('from a page opened before the phone knew of the new timetable', (tester) async {
      final api = FakeApi(joined: true)..subscriptions.add(_follow('old', trip0730).toJson());
      final state = await pumpApp(tester, api: api);
      final old = state.catalog.subscriptions.single;
      _move(api);
      await _settle(tester, state);
      expect(state.catalog.subscriptions.single.id, 'new');
      await tester.runAsync(() => state.follows.save(old.copyWith(triggerValue: 10), previous: old));
      await _settle(tester, state);
      expect(api.subscriptions.single['trigger_value'], 10);
      await tester.runAsync(() => state.follows.unfollow(old));
      await _settle(tester, state);
      expect(api.subscriptions, isEmpty);
      expect(find.textContaining('There is a new timetable'), findsNothing, reason: 'nothing continues');
    });

    testWidgets('no note yet: let go quietly', (tester) async {
      final left = await after(tester, (s, old) => s.follows.unfollow(old), notice: false);
      expect([for (final f in left) f['id']], ['new']);
    });
  });
}
