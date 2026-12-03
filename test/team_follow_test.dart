/// Team follows (rider-app#92, server#122): every live trip of the rider's
/// team (audience) at a stop, followed once.
library;


import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:buspilot_rider/src/ui/live_trip_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

void _phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

/// A team follow as the server returns it.
Json _teamFollow({String stopId = 's3', Object? stopName = const {'en': 'Sannomiya', 'ja': '三宮'}}) => {
  'id': 'sub-team',
  'operator_id': opId,
  'scope': 'audience',
  'stop_id': stopId,
  'audience_id': 'a1',
  'trip_id': null,
  'trip_instance_id': null,
  'stop_sequence': null,
  'schedule': 'service_days',
  'weekdays': null,
  'on_date': null,
  'trigger': 'minutes',
  'trigger_value': 5,
  'notify_passed': false,
  'muted_until': null,
  'stop': stopName == null ? null : {'name': stopName},
  'subscription_route': <Json>[],
};

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pumpAndSettle();
}

/// From home to the follow screen of the Museum tour's stop 2 (Sannomiya).
Future<void> _openStop(WidgetTester tester) async {
  await tester.tap(find.text('Museum tour'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('live-stop-2')));
  await tester.pumpAndSettle();
}

String? _chosenTrips(WidgetTester tester) =>
    tester.widget<RadioGroup<String>>(find.byType(RadioGroup<String>)).groupValue;

void main() {
  setUpAll(initTimeZones);

  testWidgets('a trip of my team: the team by default, with days; saved as a team follow and shown on home', (
    tester,
  ) async {
    _phoneSize(tester);
    final api = FakeApi(joined: true)
      ..liveTrips = [
        liveTrip(audienceIds: ['a1']),
      ];
    final state = await pumpApp(tester, api: api);
    await _openStop(tester);
    expect(find.text('Which trips'), findsOneWidget);
    expect(find.text('Every trip of U-10 that stops here'), findsOneWidget);
    expect(_chosenTrips(tester), 'a1');
    expect(find.byKey(const Key('team-note')), findsOneWidget);
    expect(find.text('Which days'), findsOneWidget);
    expect(find.text('Minutes away'), findsOneWidget);

    await tester.tap(find.byKey(const Key('save-alert')));
    await _settle(tester);
    final sub = state.catalog.subscriptions.single;
    expect(sub.isTeam, isTrue);
    expect(sub.audienceId, 'a1');
    expect(sub.stopId, 's3');
    expect(sub.tripInstanceId, isNull);
    expect(api.subscriptions.single['scope'], 'audience');

    // Back on the trip: the stop shows as followed; opening it edits the
    // team follow.
    expect(find.byType(LiveTripScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('live-stop-2')));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
    expect(_chosenTrips(tester), 'a1');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Home: a card for the stop with the team's next trip.
    expect(find.byKey(ValueKey('team:${sub.id}')), findsOneWidget);
    expect(find.textContaining('Trips of U-10'), findsOneWidget);
  });

  testWidgets('only this trip: a follow of the trip, no days', (tester) async {
    _phoneSize(tester);
    final api = FakeApi(joined: true)
      ..liveTrips = [
        liveTrip(audienceIds: ['a1']),
      ];
    final state = await pumpApp(tester, api: api);
    await _openStop(tester);
    await tester.tap(find.byKey(const Key('trips-this')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('team-note')), findsNothing);
    expect(find.text('Which days'), findsNothing);
    await tester.tap(find.byKey(const Key('save-alert')));
    await _settle(tester);
    final sub = state.catalog.subscriptions.single;
    expect(sub.isTeam, isFalse);
    expect(sub.tripInstanceId, 'live-1');
    expect(sub.stopSequence, 2);
  });

  testWidgets('switching a team follow to this trip replaces it', (tester) async {
    _phoneSize(tester);
    final api = FakeApi(joined: true)
      ..liveTrips = [
        liveTrip(audienceIds: ['a1']),
      ];
    api.subscriptions.add(_teamFollow());
    await pumpApp(tester, api: api);
    await _openStop(tester);
    expect(_chosenTrips(tester), 'a1');
    await tester.tap(find.byKey(const Key('trips-this')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-alert')));
    await _settle(tester);
    final row = api.subscriptions.single;
    expect(row['id'], isNot('sub-team'));
    expect(row['trip_instance_id'], 'live-1');
    expect(row['audience_id'], isNull);
  });

  testWidgets('changing the alert of a followed trip stop keeps the follow', (tester) async {
    _phoneSize(tester);
    final api = FakeApi(joined: true)..liveTrips = [liveTrip()];
    await pumpApp(tester, api: api);
    await _openStop(tester);
    await tester.tap(find.byKey(const Key('save-alert')));
    await _settle(tester);
    final id = api.subscriptions.single['id'];
    // The server filled in the stop.
    expect(api.subscriptions.single['stop_id'], 's3');
    await tester.tap(find.byKey(const ValueKey('live-stop-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 min away'));
    await tester.tap(find.byKey(const Key('save-alert')));
    await _settle(tester);
    expect(api.subscriptions.single['id'], id);
    expect(api.subscriptions.single['trigger_value'], 3);
  });

  testWidgets('a team follow replaces follows of single trips of the team at that stop', (tester) async {
    _phoneSize(tester);
    final api = FakeApi(joined: true)
      ..liveTrips = [
        liveTrip(audienceIds: ['a1']),
        liveTrip(id: 'live-2', audienceIds: ['a1']),
      ];
    // The outbound and the return, each followed at Sannomiya.
    for (final t in ['live-1', 'live-2']) {
      api.subscriptions.add({
        'id': 'sub-$t',
        'operator_id': opId,
        'scope': 'live_trip',
        'stop_id': 's3',
        'trip_instance_id': t,
        'stop_sequence': 2,
        'trigger': 'minutes',
        'trigger_value': 5,
        'notify_passed': false,
        'muted_until': null,
      });
    }
    final state = await pumpApp(tester, api: api);
    await tester.tap(find.text('Museum tour').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('live-stop-2')));
    await tester.pumpAndSettle();
    expect(_chosenTrips(tester), '');
    await tester.tap(find.byKey(const Key('trips-team-a1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-alert')));
    await _settle(tester);
    final sub = state.catalog.subscriptions.single;
    expect(sub.isTeam, isTrue);
    expect(sub.stopId, 's3');
  });

  testWidgets('a trip of another team: no choice of trips', (tester) async {
    _phoneSize(tester);
    final api = FakeApi(joined: true)
      ..liveTrips = [
        liveTrip(audienceIds: ['a9']),
      ];
    await pumpApp(tester, api: api);
    await _openStop(tester);
    expect(find.text('Which trips'), findsNothing);
    expect(find.byKey(const Key('trips-this')), findsNothing);
  });

  testWidgets('between game days: the follow stays on home; its settings open from there', (tester) async {
    _phoneSize(tester);
    final api = FakeApi(joined: true);
    api.subscriptions.add(_teamFollow(stopId: 'away', stopName: {'en': 'Away ground', 'ja': 'アウェイ会場'}));
    await pumpApp(tester, api: api);
    expect(find.text('Away ground'), findsOneWidget);
    expect(find.textContaining('Trips of U-10'), findsOneWidget);
    await tester.tap(find.text('Away ground'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertSettingsScreen), findsOneWidget);
    expect(find.text('Trips of U-10'), findsOneWidget);
    expect(find.text('Which days'), findsOneWidget);
    expect(find.text('Which trips'), findsNothing);
    await tester.scrollUntilVisible(find.text('Stop following'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Stop following'));
    await _settle(tester);
    expect(api.subscriptions, isEmpty);
  });

  testWidgets('a stop the rider may not see now: named after the team', (tester) async {
    _phoneSize(tester);
    final api = FakeApi(joined: true);
    api.subscriptions.add(_teamFollow(stopId: 'away', stopName: null));
    await pumpApp(tester, api: api);
    expect(find.text('A stop of U-10'), findsOneWidget);
  });

  for (final ja in [false, true]) {
    testWidgets('a team follow that ended names the team (${ja ? 'ja' : 'en'})', (tester) async {
      _phoneSize(tester);
      final api = FakeApi(joined: true);
      api.followNotices.add({
        'id': 'n1',
        'subscription_id': 'gone',
        'kind': 'ended',
        'reason': 'no_access',
        'scope': 'audience',
        'stop_id': 'away',
        'stop_name': {'en': 'Away ground', 'ja': 'アウェイ会場'},
        'audience_id': 'a1',
        'audience_name': {'en': 'U-10', 'ja': 'U-10'},
        'route_ids': <String>[],
        'created_at': '2026-11-23T00:00:00Z',
      });
      await pumpApp(tester, api: api, language: ja ? 'ja' : 'en');
      expect(
        find.text(
          ja
              ? 'U-10のメンバーではなくなりました。「アウェイ会場」に止まるU-10の便の通知を止めました。'
              : 'You are no longer in U-10. Alerts for its trips at Away ground have stopped.',
        ),
        findsOneWidget,
      );
    });
  }
}
