// "Notify me for this bus" and one change (rider-app#68, part 2).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// 2026-11-23 (Monday) hh:mm in Toyama.
DateTime toyama(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('find-query')), text);
  await tester.pumpAndSettle();
}

/// Search [to], then [from], from home.
Future<void> _search(WidgetTester tester, String to, String from) async {
  await tester.tap(find.byKey(const ValueKey('find-field')));
  await tester.pumpAndSettle();
  await _type(tester, to.toLowerCase());
  await tester.tap(find.text(to));
  await tester.pumpAndSettle();
  await _type(tester, from.toLowerCase());
  await tester.tap(find.text(from));
  await tester.pumpAndSettle();
}

Future<void> _home(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
  await tester.pumpAndSettle();
}

/// Saves the follow sheet, declining notifications if asked first.
Future<void> _save(WidgetTester tester) async {
  await tester.scrollUntilVisible(find.byKey(const ValueKey('find-follow-save')), 200);
  await tester.tap(find.byKey(const ValueKey('find-follow-save')));
  await tester.pumpAndSettle();
  for (final notNow in ['Not now', '後で']) {
    if (find.text(notNow).evaluate().isNotEmpty) {
      await tester.tap(find.text(notNow));
      await tester.pumpAndSettle();
    }
  }
}

void main() {
  setUpAll(initTimeZones);

  testWidgets('no direct bus: one change at a stop of the same name, with the wait and the other pole', (
    tester,
  ) async {
    await pumpApp(tester, api: FakeApi(), now: toyama(10, 0), areas: fakeAreas(FakeAreaSource()));
    // 総曲輪 → 西町: the loop does not go back that way; change at 富山駅前.
    await _search(tester, 'Nishicho', 'Sogawa');
    expect(find.text('No bus goes directly. With one change:'), findsOneWidget);
    expect(find.text('10:10 dep.  from Sogawa'), findsOneWidget);
    expect(find.text('10:19 arr. Toyama Station'), findsOneWidget);
    expect(find.text('Change at Toyama Station · wait 11 min'), findsWidgets);
    // The loop ends at pole 2 and starts again from pole 1.
    expect(find.text('The next bus leaves from another pole with the same name.'), findsWidgets);
    expect(find.text('10:30 dep.  from Toyama Station'), findsOneWidget);
    expect(find.text('10:35 arr. Nishicho'), findsOneWidget);
    expect(find.text('25 min in all'), findsWidgets);
    expect(find.text('Timetable'), findsWidgets);
    expect(find.textContaining('live', findRichText: true), findsNothing);

    // A leg opens as one bus, with its stops.
    await tester.tap(find.text('10:30 dep.  from Toyama Station'));
    await tester.pumpAndSettle();
    expect(find.text('This bus'), findsOneWidget);
    expect(find.text('Get on'), findsOneWidget);
  });

  testWidgets('no bus at all, not even with one change', (tester) async {
    await pumpApp(tester, api: FakeApi(), now: toyama(10, 0), areas: fakeAreas(FakeAreaSource()));
    // Nothing leaves 総合病院前 (the east route ends there).
    await _search(tester, 'Nishicho', 'Sogo Byoin-mae');
    expect(find.text('No bus goes between these two stops in the next day, not even with one change.'), findsOneWidget);
  });

  testWidgets('notify me for this bus: a follow of the trip at the stop, then a 時刻表 card on home', (tester) async {
    final api = FakeApi();
    await pumpApp(tester, api: api, now: toyama(10, 6), areas: fakeAreas(FakeAreaSource()));
    await _search(tester, 'Sogawa', 'Nishicho');
    await tester.tap(find.text('10:35 dep.'));
    await tester.pumpAndSettle();
    expect(find.text('Remind me before this bus'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ride-follow')));
    await tester.pumpAndSettle();

    expect(find.text('Bus alert'), findsOneWidget);
    expect(find.text('Only this bus (10:35 dep.)'), findsOneWidget);
    expect(find.text('Every bus of 西 at this stop'), findsOneWidget);
    expect(find.textContaining('delays are not known'), findsOneWidget);
    expect(find.text('Only on Nov 23, 2026'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('open-data-info')), 200);
    expect(find.byKey(const ValueKey('open-data-info')), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('find-follow-min-10')), -200);
    await tester.tap(find.byKey(const ValueKey('find-follow-min-10')));
    await tester.tap(find.byKey(const ValueKey('find-follow-days-weekdays')));
    await tester.pumpAndSettle();
    await _save(tester);

    // The stop where the rider gets on and the trip, by their refs
    // (follow_stop_ref, server#174); the server keeps the row ids next to
    // them until server#175.
    final follow = api.subscriptions.single;
    expect(api.calls, contains('saveSubscription:${toyamaRef('stop-nishicho')}'));
    expect(follow['feed_key'], toyamaOp);
    expect(follow['stop_ref'], toyamaRef('stop-nishicho'));
    expect(follow['trip_ref'], toyamaRef('trip-west-1'));
    expect(follow['operator_id'], toyamaOpRow);
    expect(follow['stop_id'], 'stop-nishicho');
    expect(follow['scope'], 'trip');
    expect(follow['trip_id'], 'trip-west-1');
    expect(follow['subscription_route'], isEmpty);
    expect(follow['schedule'], 'weekdays');
    expect(follow['weekdays'], 0x1f);
    expect(follow['trigger_value'], 10);
    expect(find.text('Added to home'), findsOneWidget);

    // Home: the imported route's card says 時刻表, never live.
    await _home(tester);
    expect(find.byKey(const ValueKey('card-timetable')), findsOneWidget);
    expect(find.text('10:35'), findsOneWidget);
    expect(find.byKey(const ValueKey('card-countdown')), findsOneWidget);
    expect(find.text('29 min by the timetable'), findsOneWidget);
    expect(find.text('On time'), findsNothing);
    expect(find.text('Not started'), findsNothing);
    // Where it comes from, on the card too: the ⓘ, no text line.
    expect(find.byKey(const ValueKey('open-data-info')), findsOneWidget);
    expect(find.textContaining('Timetable: 富山市'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('open-data-info')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('open-data-entry-$toyamaOp')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    // The card opens the stop's timetable, not a live route screen.
    await tester.tap(find.text('10:35'));
    await tester.pumpAndSettle();
    expect(find.text('Next buses'), findsOneWidget);
    expect(find.byKey(const ValueKey('find-from-here')), findsOneWidget);
    await _home(tester);

    // The stop's timetable marks that bus, on today's and tomorrow's run
    // (Monday to Friday), and no other bus.
    await tester.tap(find.byKey(const ValueKey('find-field')));
    await tester.pumpAndSettle();
    await _type(tester, 'nishi');
    await tester.tap(find.byTooltip('Timetable'));
    await tester.pumpAndSettle();
    String? tip(String key) => tester.widget<IconButton>(find.byKey(ValueKey(key))).tooltip;
    final west1 = toyamaRef('trip-west-1'), west2 = toyamaRef('trip-west-2');
    expect(tip('dep-follow-$west1@2026-11-23-1'), 'Reminder set for this bus (change or remove)');
    expect(tip('dep-follow-$west2@2026-11-23-1'), 'Remind me before this bus');
    await tester.scrollUntilVisible(find.byKey(ValueKey('dep-follow-$west1@2026-11-24-1')), 200);
    expect(tip('dep-follow-$west1@2026-11-24-1'), 'Reminder set for this bus (change or remove)');
    await _home(tester);

    // Back on the same bus: already followed, settings instead of a second follow.
    await _search(tester, 'Sogawa', 'Nishicho');
    await tester.tap(find.text('10:35 dep.'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ride-follow')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('You already get alerts for this bus here.'), 200);
    expect(find.byKey(const ValueKey('find-follow-save')), findsNothing);
  });

  testWidgets('from a stop\'s timetable: every bus of the route at that pole', (tester) async {
    final api = FakeApi();
    await pumpApp(tester, api: api, language: 'ja', now: toyama(8, 30), areas: fakeAreas(FakeAreaSource()));
    await tester.tap(find.byKey(const ValueKey('find-field')));
    await tester.pumpAndSettle();
    await _type(tester, '西町');
    await tester.tap(find.byTooltip('時刻表'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('このバスの時刻の前に知らせる').first);
    await tester.pumpAndSettle();
    expect(find.text('このバスだけ（10:05 発）'), findsOneWidget);
    expect(find.textContaining('遅れは分かりません'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('find-follow-route')));
    await tester.pumpAndSettle();
    await _save(tester);

    final follow = api.subscriptions.single;
    expect(follow['stop_id'], 'stop-nishicho');
    expect(follow['scope'], 'routes');
    expect(follow['trip_id'], isNull);
    expect(follow['subscription_route'], [
      {'route_id': 'route-west', 'route_ref': toyamaRef('route-west')},
    ]);
    expect(follow['schedule'], 'service_days');
    expect(follow['trigger_value'], 5);

    // Back on the stop's timetable: every bus of the route shows the reminder.
    expect(find.byTooltip('このバスの通知は設定してあります（変更・解除）'), findsWidgets);
    expect(find.byTooltip('このバスの時刻の前に知らせる'), findsNothing);

    await _home(tester);
    expect(find.byKey(const ValueKey('card-timetable')), findsOneWidget);
    expect(find.text('時刻表'), findsWidgets);
  });
}
