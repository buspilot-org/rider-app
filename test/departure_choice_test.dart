// "Only one bus" when several buses have the same time (rider-app#246):
// imported calendars have no name, so the app says the days itself.
import 'dart:convert';
import 'dart:typed_data';

import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:buspilot_rider/src/ui/departure_choice.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

typedef _Bus = ({String id, num hour, int calendar, String? to});

_Bus _bus(String id, num hour, int calendar, {String? to}) => (id: id, hour: hour, calendar: calendar, to: to);

const _weekdays = {'op': 0, 'weekdays': 31, 'start': '2026-10-01', 'end': '2027-03-31'};
const _weekends = {'op': 0, 'weekdays': 96, 'start': '2026-10-01', 'end': '2027-03-31'};
const _weekdaysJan = {'op': 0, 'weekdays': 31, 'start': '2027-01-04', 'end': '2027-03-31'};
const _over = {'op': 0, 'weekdays': 31, 'start': '2026-04-01', 'end': '2026-09-30'};
const _newYear = {
  'op': 0, 'weekdays': 0, 'start': null, 'end': null,
  'added': [['2026-12-31', '2027-01-03']],
};

class _Source extends FakeAreaSource {
  _Source(this.calendars, this.buses);
  final List<Map<String, Object?>> calendars;
  final List<_Bus> buses;

  @override
  Future<Uint8List> fetchAreaFile(String url) async => utf8.encode(
    jsonEncode({
      ...areaFile(),
      'routes': [
        {'id': 'L1', 'ref': toyamaRef('L1'), 'op': 0, 'gtfsId': 'L1', 'name': {'ja': 'C9-5'}, 'type': 3},
      ],
      'patterns': [
        {'route': 0, 'stops': [1, 5, 6], 'times': [0, 0, 300, 300, 600, 600]},
      ],
      'calendars': calendars,
      'trips': [
        for (final b in buses)
          {
            'id': b.id, 'ref': toyamaRef(b.id), 'gtfsId': b.id, 'pattern': 0, 'calendar': b.calendar,
            'start': (b.hour * 3600).round(),
            if (b.to case final to?) 'headsign': {'ja': to, 'en': to},
          },
      ],
    }),
  );
}

void main() {
  setUpAll(initTimeZones);

  Finder chip(String id) => find.byKey(Key('departure-${toyamaRef(id)}'));

  /// The text on the chip of bus [id].
  String label(WidgetTester tester, String id) =>
      (tester.widget<ChoiceChip>(chip(id)).label as Text).data!;

  bool selected(WidgetTester tester, String id) => tester.widget<ChoiceChip>(chip(id)).selected;

  /// Scrolls [target] to the middle, clear of the bar with "Save", and taps it.
  Future<void> tapOn(WidgetTester tester, Finder target) async {
    await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// The alert settings with "only one bus" chosen, noon on [day] in Japan.
  Future<void> open(
    WidgetTester tester,
    List<Map<String, Object?>> calendars,
    List<_Bus> buses, {
    String day = '2026-12-25', // a Friday
    String time = '03:00:00Z',
    Subscription? follow,
  }) async {
    final api = FakeApi()..publicRefs.add(toyamaRef('L1'));
    if (follow != null) await api.createSubscription(follow);
    final state = await pumpApp(
      tester,
      api: api,
      now: DateTime.parse('${day}T$time'),
      areas: fakeAreas(_Source(calendars, buses)),
    );
    final screen = follow == null
        ? AlertSettingsScreen(stopId: toyamaRef('stop-kencho'), routeId: toyamaRef('L1'))
        : AlertSettingsScreen(subscription: state.catalog.subscriptions.single);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => screen));
    await tester.pumpAndSettle();
    final one = find.byKey(const Key('buses-one'));
    if (one.evaluate().isEmpty) {
      await tapOn(tester, find.byKey(const Key('follow-more')));
    }
    if (follow == null) {
      await tapOn(tester, one);
    }
  }

  testWidgets('the same time on weekdays and weekends: the days beside it', (tester) async {
    await open(tester, [_weekdays, _weekends], [_bus('wd9', 9, 0), _bus('we9', 9, 1), _bus('wd10', 10, 0)]);
    expect(label(tester, 'wd9'), '09:05 Weekdays');
    expect(label(tester, 'we9'), '09:05 Weekends');
    // A time of its own needs nothing.
    expect(label(tester, 'wd10'), '10:05');
  });

  testWidgets('the same days: the destination, else the next date', (tester) async {
    await open(tester, [_weekdays, _weekends, _weekdaysJan], [
      _bus('port', 9, 0, to: 'Port'),
      _bus('station', 9, 0, to: 'Station'),
      _bus('weekend', 9, 1, to: 'Port'),
      _bus('now', 10, 0),
      _bus('jan', 10, 2),
    ]);
    expect(label(tester, 'port'), '09:05 Weekdays Port');
    expect(label(tester, 'station'), '09:05 Weekdays Station');
    expect(label(tester, 'weekend'), '09:05 Weekends');
    expect(label(tester, 'now'), '10:05 next: Dec 25');
    expect(label(tester, 'jan'), '10:05 from Jan 4');
  });

  testWidgets('a timetable that is over is not offered, single dates to come are', (tester) async {
    final buses = [_bus('old', 9, 0), _bus('wd', 9, 1), _bus('newyear', 9, 2)];
    await open(tester, [_over, _weekdays, _newYear], buses);
    expect(chip('old'), findsNothing);
    expect(label(tester, 'wd'), '09:05 Weekdays');
    expect(label(tester, 'newyear'), '09:05 Some days only');
    await tester.pumpWidget(const SizedBox());

    await open(tester, [_over, _weekdays, _newYear], buses, day: '2027-01-04');
    expect(chip('newyear'), findsNothing);
    expect(label(tester, 'wd'), '09:05');
  });

  testWidgets('the bus chosen first is the next one that runs today', (tester) async {
    // Friday 08:00: the weekend bus at 9:00 does not come today.
    await open(tester, [_weekends, _weekdays], [_bus('we9', 9, 0), _bus('wd10', 10, 1)],
        day: '2026-12-24', time: '23:00:00Z');
    expect(selected(tester, 'we9'), isFalse);
    expect(selected(tester, 'wd10'), isTrue);
  });

  testWidgets('one date: only its buses, and the chosen one becomes the one of that day', (tester) async {
    await open(tester, [_weekdays, _weekends], [_bus('wd9', 9, 0), _bus('we9', 9, 1), _bus('wd10', 10, 0)]);
    await tapOn(tester, chip('wd9'));
    await tapOn(tester, find.byKey(const Key('days-once')));
    await tester.tap(find.text('26').last); // a Saturday
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(chip('wd9'), findsNothing);
    expect(chip('wd10'), findsNothing);
    expect(label(tester, 'we9'), '09:05');
    expect(selected(tester, 'we9'), isTrue);
  });

  testWidgets('a saved alert for a day its bus does not run: asks for another bus', (tester) async {
    await open(
      tester,
      [_weekdays, _weekends],
      [_bus('wd9', 9, 0), _bus('we9', 9, 1)],
      follow: Subscription(
        id: 'follow-1',
        operatorId: toyamaOp,
        stopId: toyamaRef('stop-kencho'),
        tripId: toyamaRef('wd9'),
        schedule: FollowSchedule.once(DateTime.utc(2026, 12, 26)),
      ),
    );
    expect(chip('wd9'), findsNothing);
    expect(selected(tester, 'we9'), isFalse);
    expect(find.text('Choose the bus.'), findsWidgets);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed, isNull);
  });

  Future<void> pickDate(WidgetTester tester, String day) async {
    await tapOn(tester, find.byKey(const Key('days-once')));
    await tester.tap(find.text(day).last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  Future<void> everyDay(WidgetTester tester) async {
    await tapOn(tester, find.byKey(const Key('days-service')));
  }

  bool canSave(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed != null;

  testWidgets('looking at one date and going back keeps the chosen bus', (tester) async {
    for (final buses in [
      [_bus('wd9', 9, 0), _bus('we9', 9, 1)],
      // No bus at that time on Saturday.
      [_bus('wd9', 9, 0), _bus('we10', 10, 1)],
    ]) {
      await open(tester, [_weekdays, _weekends], buses, follow: _saved('wd9'));
      expect(selected(tester, 'wd9'), isTrue);
      await pickDate(tester, '26'); // a Saturday
      expect(chip('wd9'), findsNothing);
      await everyDay(tester);
      expect(selected(tester, 'wd9'), isTrue);
      expect(canSave(tester), isTrue);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('kept too when looking at other buses in between', (tester) async {
    await open(tester, [_weekdays, _weekends], [_bus('wd9', 9, 0), _bus('we10', 10, 1)], follow: _saved('wd9'));
    await pickDate(tester, '26');
    await tapOn(tester, find.byKey(const Key('buses-any')));
    await tapOn(tester, find.byKey(const Key('buses-one')));
    await everyDay(tester);
    expect(selected(tester, 'wd9'), isTrue);
  });

  testWidgets('a night bus on other days: said beside the days', (tester) async {
    await open(tester, [_weekdays, _weekends], [_bus('night', 24, 0), _bus('early', 0, 1)]);
    expect(label(tester, 'night'), '00:05 Weekdays night after');
    expect(label(tester, 'early'), '00:05 Weekends');
  });

  testWidgets('a bus tapped on the chosen date is the new choice', (tester) async {
    await open(tester, [_weekdays, _weekends], [_bus('wd9', 9, 0), _bus('we9', 9, 1), _bus('we10', 10, 1)],
        follow: _saved('wd9'));
    await pickDate(tester, '26');
    await tapOn(tester, chip('we10'));
    await everyDay(tester);
    expect(selected(tester, 'we10'), isTrue);
  });

  testWidgets('single dates: "next", not "from"', (tester) async {
    Map<String, Object?> dates(List<String> days) => {
      'op': 0, 'weekdays': 0, 'start': null, 'end': null,
      'added': [for (final d in days) [d, d]],
    };
    await open(tester, [
      dates(['2026-12-25', '2026-12-28']),
      dates(['2026-12-26', '2026-12-27']),
    ], [_bus('a', 9, 0), _bus('b', 9, 1)]);
    expect(label(tester, 'a'), '09:05 next: Dec 25');
    expect(label(tester, 'b'), '09:05 next: Dec 26');
  });

  testWidgets('the same time as read: seconds, and after midnight', (tester) async {
    await open(tester, [_weekdays, _weekends], [
      _bus('wd', 9, 0),
      _bus('we30s', 9 + 30 / 3600, 1),
      _bus('early', 0, 0),
      _bus('night', 24, 0),
    ]);
    expect(label(tester, 'wd'), '09:05 Weekdays');
    expect(label(tester, 'we30s'), '09:05 Weekends');
    expect(label(tester, 'early'), '00:05');
    expect(label(tester, 'night'), '00:05 night after');
  });

  testWidgets('a saved bus whose timetable is over: said, and not saved again', (tester) async {
    await open(tester, [_over, _weekdays], [_bus('old', 9, 0), _bus('wd10', 10, 1)], follow: _saved('old'));
    expect(chip('old'), findsNothing);
    expect(find.text('This bus is no longer on the timetable. Choose another one.'), findsOneWidget);
    expect(canSave(tester), isFalse);
    await tapOn(tester, chip('wd10'));
    expect(canSave(tester), isTrue);
  });

  testWidgets('no run left before the end, and a date after the end', (tester) async {
    const endsSaturday = {'op': 0, 'weekdays': 31, 'start': '2026-10-01', 'end': '2026-12-26'};
    await open(tester, [endsSaturday, _weekdaysJan], [_bus('old', 9, 0), _bus('jan', 9, 1)], day: '2026-12-26');
    expect(chip('old'), findsNothing);
    expect(label(tester, 'jan'), '09:05');
    await tester.pumpWidget(const SizedBox());

    await open(tester, [endsSaturday], [_bus('old', 9, 0)]);
    await pickDate(tester, '28');
    expect(find.text('There is no timetable for that day yet.'), findsOneWidget);
  });

  testWidgets('none left today: the first bus of the next day', (tester) async {
    // Friday 22:00: New Year's bus at 6:00 is a week away.
    await open(tester, [_newYear, {..._weekdays, 'weekdays': 127}], [_bus('newyear', 6, 0), _bus('daily', 7, 1)],
        time: '13:00:00Z');
    expect(selected(tester, 'daily'), isTrue);
  });

  test('many buses of a timetable that starts later: quick', () {
    final calendars = [
      for (final n in [0, 1])
        {
          'id': 'c$n', 'operator_id': 'o', 'name': '', 'weekdays': 31,
          'start_date': n == 0 ? '2026-10-01' : '2027-04-01', 'end_date': '2027-09-30',
          'calendar_exception': [
            for (var i = 1; i <= 60; i++)
              {'start_date': '2027-0${4 + i ~/ 28}-${(i % 28 + 1).toString().padLeft(2, '0')}',
               'end_date': '2027-0${4 + i ~/ 28}-${(i % 28 + 1).toString().padLeft(2, '0')}', 'type': 'removed'},
          ],
        },
    ];
    final catalog = _CountingCatalog({'calendars': calendars});
    final route = BusRoute({'id': 'r', 'operator_id': 'o'});
    final choice = DepartureChoice(catalog, [
      for (var i = 0; i < 400; i++)
        (
          trip: Trip({'id': 't$i', 'service_calendar_id': 'c${i % 2}', 'start_time': 0}),
          route: route,
          secondsAtStop: 18000 + (i ~/ 2) * 60,
          from: null,
        ),
    ], today: DateTime.utc(2026, 12, 25));
    expect(choice.offered, hasLength(400));
    for (final d in choice.offered) {
      choice.nextRun(d.trip.calendarId, choice.today);
    }
    // Per calendar, not per bus.
    expect(catalog.asked, lessThan(150));
  });
}

class _CountingCatalog extends Catalog {
  _CountingCatalog(super.json);
  int asked = 0;

  @override
  bool runsOn(ServiceCalendar calendar, DateTime day) {
    asked++;
    return super.runsOn(calendar, day);
  }
}

Subscription _saved(String trip) => Subscription(
  id: 'follow-1',
  operatorId: toyamaOp,
  stopId: toyamaRef('stop-kencho'),
  tripId: toyamaRef(trip),
);
