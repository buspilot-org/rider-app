// An operator's old and new timetable side by side (rider-app#249): the old
// one runs until Tuesday 2026-11-24, the new one from Wednesday the 25th.
import 'dart:async';

import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/pattern_dates.dart';
import 'package:buspilot_rider/src/data/public_link.dart';
import 'package:buspilot_rider/src/state/public_links.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:buspilot_rider/src/ui/calendar_screen.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:buspilot_rider/src/ui/stop_timeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// 2026-11-[day] hh:mm in Kobe.
DateTime _kobe(int day, int h, int m) => DateTime.utc(2026, 11, day, h - 9, m);

DateTime _day(int day) => DateTime.utc(2026, 11, day);

const _newPattern = 'pattern-new', _newTrip = 'trip-new-0735', _nightTrip = 'trip-old-2430';

/// Stops of the new one: s1, s2, the new s6, s5; no Sannomiya (s3) any more.
void _nextTimetable(Json json, {bool only = false}) {
  final route = (json['routes'] as List).first as Json;
  final old = (route['trip_pattern'] as List).first as Json;
  final calendar = (json['calendars'] as List).first as Json;
  Json stop(int seq, String id, int at, String en, String ja) => {
    'stop_sequence': seq,
    'stop_id': id,
    'arrival_offset': at,
    'stop': {
      'name': {'en': en, 'ja': ja},
    },
  };
  route['trip_pattern'] = <dynamic>[
    if (!only)
      {
        ...old,
        'valid_until': '2026-11-25',
        'trip': <dynamic>[
          ...old['trip'] as List,
          {'id': _nightTrip, 'start_time': 24 * 3600 + 30 * 60, 'service_calendar_id': calendarId},
        ],
      },
    {
      'id': _newPattern,
      'name': 'Morning loop',
      'shape_id': null,
      'valid_from': '2026-11-25',
      'pattern_stop': [
        stop(1, 's1', 0, 'Shin-Kobe Station', '新神戸駅'),
        stop(2, 's2', 300, 'Kitano-zaka', '北野坂'),
        stop(3, 's6', 600, 'Harbour', '港'),
        stop(4, 's5', 900, 'School', '学校'),
      ],
      'trip': [
        {'id': _newTrip, 'start_time': 27300, 'service_calendar_id': 'cal-new'},
      ],
    },
  ];
  json['calendars'] = <dynamic>[
    {...calendar, 'end_date': only ? calendar['end_date'] : '2026-11-24', 'skip_national_holidays': false},
    {...calendar, 'id': 'cal-new', 'start_date': '2026-11-25', 'skip_national_holidays': false},
  ];
}

Catalog _catalog() {
  final json = demoCatalog();
  _nextTimetable(json);
  return Catalog(json);
}

FakeApi _api({bool only = false}) =>
    FakeApi(joined: true)..editCatalog = (json) => _nextTimetable(json, only: only);

Future<void> _push(WidgetTester tester, Widget screen) async {
  unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.pumpAndSettle();
}

String _line(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('trip-shown'))).data!;

List<String> _ids(Iterable<TripPattern> patterns) => [for (final p in patterns) p.id];

void main() {
  setUpAll(initTimeZones);

  test('the patterns of a day', () {
    final all = _catalog().routes.single.patterns;
    expect(_ids(patternsOn(all, _day(24))), [patternId]);
    expect(_ids(patternsOn(all, _day(25))), [_newPattern], reason: 'on its last day no trip of the old one starts any more');
    expect(_ids(patternsAfter(all, patternsOn(all, _day(24)), _day(24))), [_newPattern]);
    TripPattern p(String id, {String? from, String? until}) => TripPattern({'id': id, 'valid_from': from, 'valid_until': until});
    final gap = [p('a', until: '2026-11-10'), p('b', from: '2026-11-20', until: '2026-11-25'), p('c', from: '2026-11-25')];
    expect(_ids(patternsOn(gap, _day(12))), ['b'], reason: 'between two timetables the next one');
    expect(_ids(patternsOn([gap[0]], _day(12))), ['a'], reason: 'after the last one that one');
    expect(_ids(patternsOn([p('x'), p('y')], _day(12))), ['x', 'y'], reason: 'without dates always');
  });

  test('which routes stop at a stop, and from when', () {
    final c = _catalog();
    List<String> at(String stop, int day) => [for (final r in c.routesServing(stop, _kobe(day, 12, 0))) r.id];
    expect(at('s3', 24), [routeId]);
    expect(at('s3', 25), isEmpty, reason: 'only the old one stopped there');
    expect(at('s6', 24), [routeId], reason: 'can be followed already');
    expect(c.servedFrom('s6', _kobe(24, 12, 0)), {routeId: _day(25)});
    expect(c.servedFrom('s6', _kobe(25, 0, 1)), isEmpty, reason: 'now it does');
    expect(c.servedFrom('s2', _kobe(24, 12, 0)), isEmpty, reason: 'both do');
    expect(at('s3', 25), isEmpty);
    expect(c.routesServing('s3', _kobe(25, 0, 35)), hasLength(1), reason: "last night's bus still comes");
    expect(c.positionsServed('s5', _kobe(25, 0, 32)).first.pattern.id, patternId, reason: 'the bus on the road first');
    expect(c.positionsServed('s5', _kobe(25, 12, 0)).map((p) => p.pattern.id), [_newPattern]);
    expect(c.positionsNow('s5', _kobe(24, 12, 0)).first.pattern.id, patternId);
    expect(c.positionsNow('s5', _kobe(25, 12, 0)).first.pattern.id, _newPattern);
  });

  test('the next bus after the last old day is one of the new timetable', () {
    final c = _catalog();
    final r = c.routes.single;
    final shown = patternsOn(r.patterns, _day(24));
    expect(nextTripAfterToday(catalog: c, route: r, patterns: shown, now: _kobe(24, 20, 0)), isNull);
    expect(
      nextTripAfterToday(
        catalog: c,
        route: r,
        patterns: [...shown, ...patternsAfter(r.patterns, shown, _day(24))],
        now: _kobe(24, 20, 0),
      ),
      isA<DateTime>().having((t) => t.toUtc(), 'instant', _kobe(25, 7, 35)),
    );
  });

  testWidgets('the route page changes at midnight without new data', (tester) async {
    var now = _kobe(24, 6, 0);
    final api = _api();
    await pumpApp(tester, api: api, now: now, clockSource: () => now);
    await _push(tester, const RouteScreen(routeId: routeId));
    expect(_line(tester), 'Not started · 07:30 trip');
    expect(find.text('Sannomiya'), findsOneWidget);
    expect(find.text('Harbour'), findsNothing);
    api.offline = true;
    now = _kobe(25, 6, 0);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
    }
    expect(_line(tester), 'Not started · 07:35 trip');
    expect(find.text('Harbour'), findsOneWidget);
    expect(find.text('Sannomiya'), findsNothing);
  });

  testWidgets('the last night bus stays until it is through', (tester) async {
    for (final (now, night) in [(_kobe(25, 0, 40), true), (_kobe(25, 1, 30), false)]) {
      await pumpApp(tester, api: _api(), now: now);
      await _push(tester, const RouteScreen(routeId: routeId, patternId: patternId));
      expect(find.text('Sannomiya'), night ? findsOneWidget : findsNothing, reason: '$now');
      expect(find.text('Harbour'), night ? findsNothing : findsOneWidget, reason: '$now');
    }
  });

  testWidgets("a bus of tomorrow, the first new day: tomorrow's timetable", (tester) async {
    await pumpApp(tester, api: _api(), now: _kobe(24, 12, 0));
    await _push(tester, const RouteScreen(routeId: routeId, tripKey: '$_newTrip@2026-11-25'));
    expect(_line(tester), 'Not started · tomorrow 07:35 trip');
    expect(find.text('Harbour'), findsOneWidget);
    expect(find.text('Sannomiya'), findsNothing);
  });

  testWidgets('only an upcoming timetable: says from when', (tester) async {
    await pumpApp(tester, api: _api(only: true), now: _kobe(23, 12, 0));
    await _push(tester, const RouteScreen(routeId: routeId));
    expect(find.text('This timetable starts on Nov 25'), findsOneWidget);
    expect(find.text('Harbour'), findsOneWidget);
  });

  testWidgets('a stop of the next timetable can be followed and says from when', (tester) async {
    final api = _api();
    await pumpApp(tester, api: api, now: _kobe(23, 12, 0));
    await _push(tester, const AlertSettingsScreen(stopId: 's6', routeId: routeId));
    expect(find.text('Buses stop here from Nov 25'), findsOneWidget);
    await tester.tap(find.byKey(const Key('alert-route')));
    await tester.pumpAndSettle();
    expect(find.text('Harbour'), findsOneWidget, reason: 'the route opens at that stop');
    expect(find.text('This timetable starts on Nov 25'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-alert')));
    await tester.pumpAndSettle();
    expect(api.subscriptions.single['stop_id'], 's6');
    expect(find.textContaining('Buses stop here from Nov 25'), findsOneWidget, reason: 'also on its card');
  });

  testWidgets('opened at a stop before midnight: the same stop stays marked in the new timetable', (tester) async {
    var now = _kobe(24, 23, 0);
    await pumpApp(tester, api: _api(), now: now, clockSource: () => now);
    // School is stop 6 in the old timetable and stop 4 in the new one.
    await _push(tester, const RouteScreen(routeId: routeId, patternId: patternId, highlightSequence: 6));
    bool marked(String stop) =>
        tester.widget<StopTimelineRow>(find.ancestor(of: find.text(stop), matching: find.byType(StopTimelineRow))).highlighted;
    expect(marked('School'), isTrue);
    now = _kobe(25, 6, 0);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
    }
    expect(find.text('Harbour'), findsOneWidget);
    expect(marked('School'), isTrue);
    expect(marked('Harbour'), isFalse);
  });

  group('which pattern takes over, without directions', () {
    TripPattern way(String id, String stops, {String? from}) => TripPattern({
      'id': id,
      'valid_from': from,
      'pattern_stop': [
        for (final (i, s) in stops.split('').indexed) {'stop_sequence': i + 1, 'stop_id': s, 'arrival_offset': i * 60},
      ],
    });
    const day = '2026-11-25';
    final (out, back) = (way('out', 'abc'), way('back', 'cba'));
    final longer = [way('in2', 'dcba', from: day), way('out2', 'abcd', from: day)];

    test('a line made longer keeps its ways apart', () {
      expect(successorOf(out, longer)?.id, 'out2');
      expect(successorOf(back, longer)?.id, 'in2');
      expect(_ids(patternsAfter([out, back, ...longer], [out], _day(24))), ['out2']);
    });

    test('a loop keeps its direction, also when it starts at another stop', () {
      final loops = [way('left', 'adcba', from: day), way('right', 'abcda', from: day)];
      expect(successorOf(way('old', 'abcda'), loops)?.id, 'right');
      expect(successorOf(way('old', 'adcba'), loops)?.id, 'left');
      expect(successorOf(way('old', 'bcdab'), loops)?.id, 'right');
    });

    test('one way for all days becomes two: the next bus can be of either', () {
      final old = way('old', 'abc');
      final next = [way('weekdays', 'abxc', from: day), way('weekend', 'abc', from: day)];
      expect(_ids(patternsAfter([old, ...next], [old], _day(24))), ['weekdays', 'weekend']);
    });

    test('of several variants the one most like it, or past the stop asked for', () {
      final variants = [way('direct', 'ad', from: day), way('viaB', 'abd', from: day)];
      expect(successorOf(way('old', 'abd'), variants)?.id, 'viaB');
      expect(successorOf(way('old', 'ad'), variants)?.id, 'direct');
      expect(successorOf(way('old', 'ad'), variants, stopId: 'b')?.id, 'viaB');
      final old = [way('old', 'abd'), way('old direct', 'ad')];
      expect(_ids(patternsAfter([...old, ...variants], [old.first], _day(24))), ['viaB']);
    });
  });

  testWidgets('opened from home: the night bus stays shown past midnight', (tester) async {
    var now = _kobe(24, 23, 58);
    await pumpApp(tester, api: _api(), now: now, clockSource: () => now);
    await _push(tester, const RouteScreen(routeId: routeId));
    for (final (at, night) in [(_kobe(25, 0, 32), true), (_kobe(25, 6, 0), false)]) {
      now = at;
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 31));
        await tester.pumpAndSettle();
      }
      expect(find.text('Sannomiya'), night ? findsOneWidget : findsNothing, reason: '$at');
      expect(_line(tester), contains(night ? '00:30' : '07:35'));
    }
  });

  testWidgets('a follow of a stop the new timetable leaves out can still be changed', (tester) async {
    for (final now in [_kobe(25, 0, 32), _kobe(25, 12, 0)]) {
      final api = _api()..subscriptions.add(demoFollow(3, id: 'f3'));
      await pumpApp(tester, api: api, now: now);
      await _push(tester, AlertSettingsScreen(subscription: Catalog(demoCatalog(subscriptions: api.subscriptions)).subscriptions.single));
      expect(find.text('Sannomiya'), findsWidgets);
      expect(tester.widget<FilledButton>(find.byKey(const Key('save-alert'))).onPressed, isNotNull, reason: '$now');
    }
  });

  testWidgets('one bus only: those of the next timetable say from when', (tester) async {
    final api = _api()..subscriptions.add(demoFollow(6, id: 'f6', extra: {'scope': 'trip', 'trip_id': _newTrip}));
    await pumpApp(tester, api: api, now: _kobe(23, 12, 0));
    expect(find.textContaining('from Nov 25'), findsOneWidget, reason: 'on the card');
    expect(find.textContaining('Buses stop here from'), findsNothing, reason: 'others stop there already');
    await _push(tester, AlertSettingsScreen(subscription: Catalog(demoCatalog(subscriptions: api.subscriptions)).subscriptions.single));
    expect(find.text('07:50 from Nov 25', skipOffstage: false), findsOneWidget);
    expect(find.text('07:55', skipOffstage: false), findsOneWidget);
  });

  testWidgets('the code of a stop: today only while a timetable has it', (tester) async {
    for (final (day, status) in [(24, PublicOpenStatus.opened), (25, PublicOpenStatus.ended)]) {
      final state = await pumpApp(tester, api: _api()..routePublic = true, now: _kobe(day, 12, 0));
      final r = await tester.runAsync(() => state.links.open(const PublicLink(PublicLinkKind.stop, stopCode)));
      expect(r!.status, status, reason: '$day');
    }
  });

  testWidgets('the calendar: a day off of both timetables once', (tester) async {
    await pumpApp(tester, api: _api(), now: _kobe(24, 12, 0));
    await _push(tester, const CalendarScreen());
    await tester.scrollUntilVisible(find.textContaining('Winter break'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.textContaining('Winter break'), findsOneWidget);
  });
}
