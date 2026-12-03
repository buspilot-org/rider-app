// Trips after midnight (rider-app#82): GTFS times past 24:00 belong to the
// service day before, so at 00:10 a trip at 24:30 of the day before is a
// bus still to come.

import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/home_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// [h]:[m] on 2026-11-[day] in Japan, as an instant.
DateTime jst(int day, int h, int m) => DateTime.utc(2026, 11, day, h - 9, m);

const late2430 = 'trip-2430';
const fri2510 = 'trip-fri-2510';
const fridays = 'cal-fridays';

/// The demo pattern (stops at +0, +5, +9, +15, +21, +25 min) with a trip
/// at 24:30 on school days and one at 25:10 on Fridays only. The operator
/// in [timezone].
Catalog lateCatalog({String timezone = 'Asia/Tokyo', List<Json> subscriptions = const []}) {
  final json = demoCatalog(subscriptions: subscriptions);
  (json['operators'] as List).cast<Json>().single['timezone'] = timezone;
  final pattern = ((json['routes'] as List).first['trip_pattern'] as List).first as Json;
  pattern['trip'] = <dynamic>[
    ...(pattern['trip'] as List),
    {'id': late2430, 'start_time': 24 * 3600 + 30 * 60, 'service_calendar_id': calendarId},
    {'id': fri2510, 'start_time': 25 * 3600 + 10 * 60, 'service_calendar_id': fridays},
  ];
  json['calendars'] = <dynamic>[
    ...(json['calendars'] as List),
    {
      'id': fridays,
      'operator_id': opId,
      'name': 'Fridays',
      'weekdays': 1 << 4,
      'start_date': '2026-04-01',
      'end_date': '2027-03-31',
      'skip_national_holidays': false,
      'calendar_exception': <Json>[],
    },
  ];
  return Catalog(json);
}

List<Visit> visits(Catalog catalog, int sequence, DateTime now, {List<TripInstance> instances = const []}) {
  final route = catalog.routes.single;
  return visitsAt(
    catalog: catalog,
    route: route,
    pattern: route.patterns.single,
    sequence: sequence,
    instances: instances,
    now: now,
  );
}

String _id(Visit v) => '${v.trip?.id ?? v.instance?.id}@${v.serviceDay == null ? '-' : formatDate(v.serviceDay!)}';

void main() {
  setUpAll(initTimeZones);

  group('trips after midnight (#82)', () {
    // 2026-11-24 is a Tuesday, 11-25 a Wednesday: school days.
    test('a 24:30 trip of the day before is shown at 00:10, by time, once', () {
      final catalog = lateCatalog();
      final at0010 = visits(catalog, 1, jst(25, 0, 10));
      expect(at0010.map(_id), [
        '$late2430@2026-11-24', // tonight, 00:30
        '$trip0730@2026-11-25',
        '$trip0810@2026-11-25',
        '$late2430@2026-11-25', // tomorrow night, 00:30
      ]);
      final first = at0010.first;
      expect(first.kind, VisitKind.scheduled);
      expect(first.time!.isAtSameMomentAs(jst(25, 0, 30)), isTrue);

      final next = nextArrival(
        catalog: catalog,
        route: catalog.routes.single,
        pattern: catalog.routes.single.patterns.single,
        sequence: 1,
        instances: const [],
        now: jst(25, 0, 10),
      );
      expect(_id(next.next!), '$late2430@2026-11-24');
      expect(next.noBusToday, isFalse);
    });

    test('gone after it: passed at its stop, then off the list once the trip is over', () {
      final catalog = lateCatalog();
      // Shin-Kobe at 00:30: gone 2 min after; the bus is still on its way
      // (School at 00:55), so the trip stays, passed.
      final at0033 = visits(catalog, 1, jst(25, 0, 33));
      expect(_id(at0033.first), '$late2430@2026-11-24');
      expect(at0033.first.kind, VisitKind.passed);
      // School (last stop) at 00:55: still to come at 00:50.
      expect(visits(catalog, 6, jst(25, 0, 50)).map(_id).first, '$late2430@2026-11-24');
      expect(visits(catalog, 6, jst(25, 0, 50)).first.kind, VisitKind.scheduled);
      // After 00:57 the trip is over: not on any stop's list.
      for (final seq in [1, 3, 6]) {
        expect(visits(catalog, seq, jst(25, 0, 58)).map(_id), isNot(contains('$late2430@2026-11-24')));
      }
      // The home card goes on to the next bus.
      final next = nextArrival(
        catalog: catalog,
        route: catalog.routes.single,
        pattern: catalog.routes.single.patterns.single,
        sequence: 3,
        instances: const [],
        now: jst(25, 0, 58),
      );
      expect(_id(next.next!), '$trip0730@2026-11-25');
    });

    test("the day before's calendar decides: a Friday-only trip at 25:10 shows on Saturday 01:00", () {
      final catalog = lateCatalog();
      // Saturday 2026-11-28, 01:00: Friday's 25:10 trip.
      final sat = visits(catalog, 1, jst(28, 1, 0));
      expect(sat.map(_id), ['$fri2510@2026-11-27']);
      expect(sat.single.time!.isAtSameMomentAs(jst(28, 1, 10)), isTrue);
      // Friday 01:00 (Thursday night): Thursday does not run it; Friday's
      // own run is tonight (Saturday 01:10).
      final fri = visits(catalog, 1, jst(27, 1, 0));
      expect(fri.map(_id).where((id) => id.startsWith(fri2510)), ['$fri2510@2026-11-27']);
      expect(fri.last.time!.isAtSameMomentAs(jst(28, 1, 10)), isTrue);
      // Sunday 01:00: Saturday does not run it.
      expect(visits(catalog, 1, jst(29, 1, 0)).map(_id), isEmpty);
    });

    test('live trips keep their own service date', () {
      final catalog = lateCatalog();
      final instances = [
        // Last night's 24:30 run, on its way and late.
        TripInstance(
          instance(
            id: 'ti-late',
            tripId: late2430,
            serviceDate: '2026-11-24',
            status: 'active',
            events: [
              event(1, 'departed', departed: jst(25, 0, 36)),
              event(3, 'upcoming', eta: jst(25, 0, 46)),
            ],
          ),
        ),
        // Yesterday's morning run, done.
        TripInstance(instance(id: 'ti-0730-y', tripId: trip0730, serviceDate: '2026-11-24', status: 'completed')),
        // Today's morning run, planned.
        TripInstance(instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-25', status: 'planned')),
      ];
      final list = visits(catalog, 3, jst(25, 0, 40), instances: instances);
      expect(list.map(_id), [
        '$late2430@2026-11-24',
        '$trip0730@2026-11-25',
        '$trip0810@2026-11-25',
        '$late2430@2026-11-25',
      ]);
      expect(list[0].instance!.id, 'ti-late');
      expect(list[0].kind, VisitKind.delayed);
      expect(list[0].time!.isAtSameMomentAs(jst(25, 0, 46)), isTrue);
      expect(list[1].instance!.id, 'ti-0730');
      // Today's runs never pick up yesterday's instance.
      expect(list.where((v) => v.instance?.id == 'ti-0730-y'), isEmpty);
      // The active trip stays while the bus is late, past its timetable.
      final late = visits(catalog, 3, jst(25, 1, 0), instances: [instances[0]]);
      expect(_id(late.first), '$late2430@2026-11-24');
      expect(late.first.kind, VisitKind.delayed);
    });

    test("a run of the day before that was never ended does not stay on today's lists", () {
      final catalog = lateCatalog();
      // The driver never ended last night's 24:30 run, nor yesterday's
      // 07:30; and a live trip on the pattern without times.
      final stale = [
        TripInstance(instance(id: 'ti-late', tripId: late2430, serviceDate: '2026-11-24', status: 'active')),
        TripInstance(instance(id: 'ti-0730-y', tripId: trip0730, serviceDate: '2026-11-24', status: 'active')),
        TripInstance({
          ...instance(id: 'ti-live', tripId: 'x', serviceDate: '2026-11-24', status: 'active'),
          'trip_id': null,
        }),
      ];
      // At 01:00 the late run is still within its hour after the last stop.
      expect(visits(catalog, 3, jst(25, 1, 0), instances: stale).map((v) => v.instance?.id), contains('ti-late'));
      final morning = visits(catalog, 3, jst(25, 7, 0), instances: stale);
      expect(morning.map(_id), ['$trip0730@2026-11-25', '$trip0810@2026-11-25', '$late2430@2026-11-25']);
    });

    test('a card on a day without service still says no bus today', () {
      final catalog = lateCatalog();
      // Saturday 01:12: Friday's 25:10 bus left Shin-Kobe at 01:10 and is
      // still on its way (School at 01:35). Saturday has no service.
      final route = catalog.routes.single;
      final next = nextArrival(
        catalog: catalog,
        route: route,
        pattern: route.patterns.single,
        sequence: 1,
        instances: const [],
        now: jst(28, 1, 13),
      );
      expect(next.noBusToday, isTrue);
      // The route screen still has the running trip.
      expect(visits(catalog, 1, jst(28, 1, 13)).map(_id), ['$fri2510@2026-11-27']);
    });

    test("the operator's time zone decides the service day", () {
      // 00:10 in Berlin on 2026-11-25 is 08:10 in Japan.
      final catalog = lateCatalog(timezone: 'Europe/Berlin');
      final now = DateTime.utc(2026, 11, 24, 23, 10);
      final list = visits(catalog, 1, now);
      expect(_id(list.first), '$late2430@2026-11-24');
      expect(list.first.time!.isAtSameMomentAs(DateTime.utc(2026, 11, 24, 23, 30)), isTrue);
      // A minute before midnight in Berlin, the 24:30 trip is today's.
      final before = visits(catalog, 1, DateTime.utc(2026, 11, 24, 22, 59));
      expect(before.map(_id).where((id) => id.startsWith(late2430)), ['$late2430@2026-11-24']);
      expect(before.map(_id), isNot(contains('$late2430@2026-11-23')));
    });

    test('a follow counts a bus after midnight on its service day', () {
      // Tuesdays only; and once, on Tuesday 2026-11-24.
      Subscription follow(Json extra) => Subscription.fromJson(followRow(demoFollow(1, extra: extra)));
      final tuesdays = follow({'schedule': 'weekdays', 'weekdays': 1 << 1});
      final once = follow({'schedule': 'once', 'on_date': '2026-11-24'});
      final catalog = lateCatalog();
      for (final f in [tuesdays, once]) {
        // Wednesday 00:10: Tuesday's 24:30 bus, not Wednesday's.
        final list = followVisits(catalog: catalog, follow: f, instances: const [], now: jst(25, 0, 10));
        expect(list.map(_id), ['$late2430@2026-11-24']);
      }
      // The one-time follow of Tuesday stays while that bus is still on.
      expect(followIsOver(catalog, once, jst(25, 0, 10)), isFalse);
      expect(followIsOver(catalog, once, jst(25, 0, 58)), isTrue);
      expect(followIsOver(catalog, once, jst(26, 0, 10)), isTrue);
      // A Wednesday-only follow does not get Tuesday's bus at 00:10.
      final wednesdays = follow({'schedule': 'weekdays', 'weekdays': 1 << 2});
      expect(
        followVisits(catalog: catalog, follow: wednesdays, instances: const [], now: jst(25, 0, 10)).map(_id),
        isNot(contains('$late2430@2026-11-24')),
      );
    });
  });

  testWidgets("route screen at 00:10: last night's 24:30 bus is running, tonight's run apart", (tester) async {
    final api =
        FakeApi(
            joined: true,
            instances: [
              instance(
                id: 'ti-late',
                tripId: late2430,
                serviceDate: '2026-11-24',
                status: 'active',
                events: [
                  event(1, 'departed', departed: jst(25, 0, 31)),
                  event(2, 'upcoming', eta: jst(25, 0, 36)),
                ],
              ),
            ],
          )
          ..extraTrips = [
            {'id': late2430, 'start_time': 24 * 3600 + 30 * 60, 'service_calendar_id': calendarId},
          ];
    // Yesterday's live trip with its own stops, on the route: not from
    // this fetch (it comes with its visibility from the live trips).
    api.instances.add({...liveTrip(), 'route_id': routeId, 'service_date': '2026-11-24', 'id': 'live-y'});
    await pumpApp(tester, api: api, now: jst(25, 0, 33));
    // The refresh loads yesterday's trips too.
    final state = AppScope.read(tester.element(find.byType(HomeScreen)));
    expect(state.instances.map((i) => i.id), contains('ti-late'));
    expect(state.instances.map((i) => i.id), isNot(contains('live-y')));

    await tester.tap(find.text('Morning route A'));
    await tester.pumpAndSettle();
    expect(find.text('Running · 00:30 trip'), findsOneWidget);
    await tester.tap(find.byKey(const Key('other-trips')));
    await tester.pumpAndSettle();
    // Last night's run and tonight's run of the same trip, each once.
    expect(find.byKey(const ValueKey('trip-$late2430@2026-11-24')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-$late2430@2026-11-25')), findsOneWidget);
    expect(find.byKey(const ValueKey('trip-$trip0730@2026-11-25')), findsOneWidget);
  });
}
