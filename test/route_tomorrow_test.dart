// The route page opened for a bus of a later day (rider-app#238): an Office
// operator's bus that is cancelled already, midnight, buses after 24:00.
import 'dart:async';

import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';

/// 2026-11-[day] hh:mm in Kobe.
DateTime _kobe(int day, int h, int m) => DateTime.utc(2026, 11, day, h - 9, m);

const _trip0030 = 'd0000000-0000-4000-8000-000000000499';

Json _tomorrow(String status) => {
  ...tripView('ti-tomorrow', status: status),
  'tripId': trip0730,
  'serviceDate': '2026-11-24',
  'tracked': false,
};

Future<void> _open(WidgetTester tester, {required DateTime now, required String tripKey, FakeEngine? engine, FakeApi? api}) async {
  await pumpApp(tester, api: api ?? FakeApi(joined: true), now: now, engine: engine);
  unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => RouteScreen(routeId: routeId, patternId: patternId, tripKey: tripKey))),
  );
  await tester.pumpAndSettle();
}

String _line(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('trip-shown'))).data!;

void main() {
  setUpAll(initTimeZones);

  testWidgets('a bus of tomorrow that is cancelled already says so', (tester) async {
    final engine = FakeEngine()..routes[routeId] = [_tomorrow('cancelled')];
    await _open(tester, now: _kobe(23, 21, 0), tripKey: '$trip0730@2026-11-24', engine: engine);
    expect(_line(tester), 'Cancelled · tomorrow 07:30 trip');
    expect(find.textContaining('Leaves at'), findsNothing);
  });

  testWidgets('a bus of tomorrow that runs: its time, no long countdown', (tester) async {
    for (final engine in [null, FakeEngine()..routes[routeId] = [_tomorrow('planned')]]) {
      await _open(tester, now: _kobe(23, 21, 0), tripKey: '$trip0730@2026-11-24', engine: engine);
      expect(_line(tester), 'Not started · tomorrow 07:30 trip');
      expect(find.textContaining(RegExp(r'\d min')), findsNothing);
      expect(find.text('07:30 by the timetable'), findsOneWidget);
    }
  });

  testWidgets('the engine is not asked for the day when the bus is one of today', (tester) async {
    final engine = FakeEngine()..routes[routeId] = [];
    await pumpApp(tester, api: FakeApi(joined: true), now: _kobe(23, 7, 0), engine: engine);
    int asked() => engine.calls.where((c) => c == 'route:$routeId').length;
    final before = asked();
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(MaterialPageRoute<void>(builder: (_) => const RouteScreen(routeId: routeId, tripKey: '$trip0730@2026-11-23'))),
    );
    await tester.pumpAndSettle();
    expect(_line(tester), 'Not started · 07:30 trip');
    expect(asked(), before);
  });

  testWidgets('after 24:00: tonight only the time, the next night with its day', (tester) async {
    FakeApi api() => FakeApi(joined: true)
      ..extraTrips.add({'id': _trip0030, 'start_time': 88200, 'service_calendar_id': calendarId});
    // Tuesday's 24:30 bus leaves on Wednesday at 00:30.
    for (final (now, line) in [
      (_kobe(23, 23, 50), 'Not started · Wed 00:30 trip'),
      (_kobe(24, 0, 10), 'Not started · tomorrow 00:30 trip'),
      (_kobe(24, 8, 0), 'Not started · 00:30 trip'),
      (_kobe(24, 21, 0), 'Not started · 00:30 trip'),
    ]) {
      await _open(tester, now: now, tripKey: '$_trip0030@2026-11-24', api: api());
      expect(_line(tester), line, reason: '$now');
    }
  });
}
