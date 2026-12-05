// The bell on a stop's timetable and the bus detail button show a reminder
// that is already set for that bus on its day, and open it (rider-app#75).
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// 2026-11-[day] hh:mm in Toyama (the 23rd is a Monday).
DateTime toyama(int day, int h, int m) => DateTime.utc(2026, 11, day, h - 9, m);

const _set = 'Reminder set for this bus (change or remove)';
const _paused = 'Reminder for this bus is paused (change or remove)';
const _add = 'Remind me before this bus';

Future<AppState> _start(WidgetTester tester, FakeApi api, DateTime now, List<Subscription> follows) async {
  final state = await pumpApp(tester, api: api, now: now, areas: fakeAreas(FakeAreaSource()));
  for (final f in follows) {
    await tester.runAsync(() => state.saveSubscription(f));
  }
  await tester.pumpAndSettle();
  return state;
}

Future<void> _openTimetable(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('find-field')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('find-query')), 'nishi');
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Timetable'));
  await tester.pumpAndSettle();
}

/// The bell of [trip] on service day [date] at 西町 (position 1).
Finder _bell(String trip, String date) => find.byKey(ValueKey('dep-follow-${toyamaRef(trip)}@$date-1'));

Future<String?> _tip(WidgetTester tester, String trip, String date) async {
  await tester.scrollUntilVisible(_bell(trip, date), 200);
  return tester.widget<IconButton>(_bell(trip, date)).tooltip;
}

Future<void> _tapBell(WidgetTester tester, String trip, String date) async {
  await tester.scrollUntilVisible(_bell(trip, date), 200);
  await tester.tap(_bell(trip, date));
  await tester.pumpAndSettle();
}

Subscription _tripFollow(String trip, FollowSchedule schedule, {DateTime? mutedUntil}) => Subscription(
  operatorId: toyamaOp,
  stopId: toyamaRef('stop-nishicho'),
  tripId: toyamaRef(trip),
  schedule: schedule,
  mutedUntil: mutedUntil,
);

void main() {
  setUpAll(initTimeZones);

  testWidgets('a one-date reminder: the bell is set on that date only and opens it', (tester) async {
    final api = FakeApi();
    await _start(tester, api, toyama(23, 10, 0), [
      _tripFollow('trip-west-1', FollowSchedule.once(DateTime.utc(2026, 11, 24))),
    ]);
    await _openTimetable(tester);
    expect(await _tip(tester, 'trip-west-1', '2026-11-23'), _add);
    expect(await _tip(tester, 'trip-west-1', '2026-11-24'), _set);
    // A plain button, not a toggle.
    expect(tester.widget<IconButton>(_bell('trip-west-1', '2026-11-24')).isSelected, isNull);

    await _tapBell(tester, 'trip-west-1', '2026-11-24');
    await tester.scrollUntilVisible(find.text('You already get alerts for this bus here.'), 200);
    expect(find.byKey(const ValueKey('find-follow-save')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('find-follow-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('save-alert')), 200);
    await tester.tap(find.byKey(const Key('save-alert')));
    await tester.pumpAndSettle();
    expect(api.subscriptions, hasLength(1));
    expect(api.subscriptions.single['schedule'], 'once');
  });

  testWidgets('a Monday to Friday reminder: Saturday\'s bus is not set, and can be added', (tester) async {
    final api = FakeApi();
    await _start(tester, api, toyama(27, 10, 0), [
      _tripFollow('trip-west-1', const FollowSchedule.weekdays(mondayToFriday)),
    ]);
    await _openTimetable(tester);
    expect(await _tip(tester, 'trip-west-1', '2026-11-27'), _set);
    expect(await _tip(tester, 'trip-west-1', '2026-11-28'), _add);

    await _tapBell(tester, 'trip-west-1', '2026-11-28');
    expect(find.text('You already get alerts for this bus here.'), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('find-follow-save')), 200);
    expect(find.byKey(const ValueKey('find-follow-save')), findsOneWidget);
  });

  testWidgets('a paused reminder shows as paused while paused, then as set', (tester) async {
    final api = FakeApi();
    // Paused through Monday (until midnight in Toyama).
    await _start(tester, api, toyama(23, 10, 0), [
      for (final trip in ['trip-west-0', 'trip-west-4'])
        _tripFollow(trip, const FollowSchedule.serviceDays(), mutedUntil: toyama(24, 0, 0)),
    ]);
    await _openTimetable(tester);
    // Monday's 24:15 leaves after the pause ends.
    expect(await _tip(tester, 'trip-west-4', '2026-11-23'), _set);
    await tester.scrollUntilVisible(_bell('trip-west-0', '2026-11-23'), -200);
    expect(await _tip(tester, 'trip-west-0', '2026-11-23'), _paused);
    expect(
      find.descendant(
        of: _bell('trip-west-0', '2026-11-23'),
        matching: find.byIcon(Icons.notifications_paused_outlined),
      ),
      findsOneWidget,
    );

    await _tapBell(tester, 'trip-west-0', '2026-11-23');
    await tester.scrollUntilVisible(find.text('You already get alerts for this bus here.'), 200);
    expect(find.text('Paused through Nov 23, 2026'), findsOneWidget);
    expect(find.byKey(const ValueKey('find-follow-save')), findsNothing);
  });

  testWidgets('a bus after midnight counts for the service day before', (tester) async {
    final api = FakeApi();
    await _start(tester, api, toyama(23, 10, 0), [
      _tripFollow('trip-west-4', FollowSchedule.once(DateTime.utc(2026, 11, 23))),
    ]);
    await _openTimetable(tester);
    // Leaves at 00:15 on the 24th, on the 23rd's service.
    expect(await _tip(tester, 'trip-west-4', '2026-11-23'), _set);

    await _tapBell(tester, 'trip-west-4', '2026-11-23');
    await tester.scrollUntilVisible(find.text('You already get alerts for this bus here.'), 200);
    expect(find.byKey(const ValueKey('find-follow-save')), findsNothing);
  });

  testWidgets('a reminder for the calendar day after midnight is not this bus\'s', (tester) async {
    final api = FakeApi();
    await _start(tester, api, toyama(23, 10, 0), [
      _tripFollow('trip-west-4', FollowSchedule.once(DateTime.utc(2026, 11, 24))),
    ]);
    await _openTimetable(tester);
    // Monday's 24:15 leaves on the 24th, but is Monday's bus.
    expect(await _tip(tester, 'trip-west-4', '2026-11-23'), _add);
  });

  testWidgets('the bus detail screen shows the reminder as set and opens it', (tester) async {
    final api = FakeApi();
    await _start(tester, api, toyama(23, 10, 6), [_tripFollow('trip-west-1', const FollowSchedule.serviceDays())]);
    Future<void> openRide(String time) async {
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      for (final (query, name) in [('sogawa', 'Sogawa'), ('nishicho', 'Nishicho')]) {
        await tester.enterText(find.byKey(const ValueKey('find-query')), query);
        await tester.pumpAndSettle();
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(time));
      await tester.pumpAndSettle();
    }

    await openRide('10:35 dep.');
    final button = find.byKey(const ValueKey('ride-follow'));
    expect(find.descendant(of: button, matching: find.text(_set)), findsOneWidget);
    expect(find.descendant(of: button, matching: find.byIcon(Icons.notifications_active)), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('You already get alerts for this bus here.'), 200);
    expect(find.byKey(const ValueKey('find-follow-save')), findsNothing);
  });
}
