// "Only one bus" when several buses have the same time (rider-app#246):
// imported calendars have no name, so the app says the days itself.
import 'dart:convert';
import 'dart:typed_data';

import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

typedef _Bus = ({String id, int hour, int calendar, String? to});

_Bus _bus(String id, int hour, int calendar, {String? to}) => (id: id, hour: hour, calendar: calendar, to: to);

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
            'start': b.hour * 3600,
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
      await tester.ensureVisible(find.byKey(const Key('follow-more')));
      await tester.tap(find.byKey(const Key('follow-more')));
      await tester.pumpAndSettle();
    }
    if (follow == null) {
      await tester.ensureVisible(one);
      await tester.tap(one);
      await tester.pumpAndSettle();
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
    expect(label(tester, 'now'), '10:05 from Dec 25');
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
    await tester.ensureVisible(chip('wd9'));
    await tester.tap(chip('wd9'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('days-once')));
    await tester.tap(find.byKey(const Key('days-once')));
    await tester.pumpAndSettle();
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
}
