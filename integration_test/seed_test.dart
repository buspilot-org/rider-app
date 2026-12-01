// End-to-end test against the local Supabase stack with the seed of
// buspilot-org/server: join with DEMO-KOBE-2026 (routes from rpc/my_routes,
// service days from rpc/service_days), follow a stop, see it on home, delete
// my data (rpc/delete_my_device). Run on a device or emulator (see README):
//
//   adb reverse tcp:55321 tcp:55321
//   flutter test integration_test -d <device> --dart-define-from-file=config/local.json
import 'package:buspilot_rider/src/app.dart';
import 'package:buspilot_rider/src/config.dart';
import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/supabase_api.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:buspilot_rider/src/ui/stop_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;

/// Pumps until [finder] matches (network calls take real time).
Future<void> pumpUntil(WidgetTester tester, Finder finder, {int seconds = 30}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) return;
  }
  final texts = [
    for (final e in find.byType(Text).evaluate()) (e.widget as Text).data,
  ];
  throw TestFailure('Timed out waiting for $finder; on screen: $texts');
}

/// Waits until the route's stop list shows stop 2 for a moment. With a bus
/// on its way (tool/fake_live_trips.sh) the list may switch to the stops
/// near the bus once live data arrives: then open all stops.
Future<void> showAllStops(WidgetTester tester, {int seconds = 30}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  var steady = 0;
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (find.text('All stops').evaluate().isNotEmpty) {
      await tester.tap(find.text('All stops'));
      steady = 0;
    } else if (find.byKey(const ValueKey('stop-2')).evaluate().isNotEmpty) {
      if (++steady >= 10) return;
    } else {
      steady = 0;
    }
  }
  throw TestFailure('Timed out waiting for all stops of the route');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('join, follow a stop, see it on home, delete my data', (tester) async {
    expect(AppConfig.isConfigured, isTrue, reason: 'build with --dart-define-from-file');
    tzdata.initializeTimeZones();
    await Supabase.initialize(url: AppConfig.supabaseUrl, publishableKey: AppConfig.supabaseKey);
    // A fresh anonymous device every run. The client restores a stored
    // session (from an earlier run of the app with the same package id) in
    // the background; let that finish before signing out.
    final auth = Supabase.instance.client.auth;
    await auth.onAuthStateChange.first.timeout(const Duration(seconds: 5), onTimeout: () => AuthState(AuthChangeEvent.initialSession, null));
    await auth.signOut();
    expect(auth.currentUser, isNull);
    final store = await LocalStore.open();
    await store.clear();

    final api = SupabaseApi(Supabase.instance.client);
    final state = AppState(api: api, store: store);
    await tester.pumpWidget(RiderApp(state: state));
    await state.start();
    await pumpUntil(tester, find.byKey(const Key('lang-en')));

    await tester.tap(find.byKey(const Key('lang-en')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('language-continue')));
    await pumpUntil(tester, find.text('No bus services yet'));
    final userId = Supabase.instance.client.auth.currentUser!.id;

    await tester.tap(find.text('Join a bus service'));
    await pumpUntil(tester, find.byKey(const Key('invite-code')));
    await tester.enterText(find.byKey(const Key('invite-code')), 'DEMO-KOBE-2026');
    await tester.tap(find.byKey(const Key('join-button')));
    await pumpUntil(tester, find.text('Morning route A'));
    // rpc/my_routes: the operator's route only; service days and holidays
    // for about 13 months from this month.
    expect(state.catalog.routes.map((r) => r.id), ['d0000000-0000-4000-8000-000000000101']);
    expect(state.catalog.serviceDaysFrom, isNotNull);
    expect(state.catalog.serviceDays.values.expand((d) => d), isNotEmpty);
    expect(state.catalog.holidays, isNotEmpty);

    // Let the join screen close before tapping home.
    await pumpUntil(tester, find.text('Routes').hitTestable());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Morning route A').hitTestable());
    // With a bus on its way (tool/fake_live_trips.sh) the list shows only
    // the stops near it: open all stops first.
    await showAllStops(tester);
    await tester.tap(find.byKey(const ValueKey('stop-2')));
    // The save button is pinned at the bottom: one tap.
    await pumpUntil(tester, find.byKey(const Key('save-alert')));
    await tester.tap(find.byKey(const Key('save-alert')));
    await pumpUntil(tester, find.text('Stop followed'));

    // Back once the follow screen has closed.
    await tester.pumpAndSettle();
    await tester.pageBack();
    await pumpUntil(tester, find.byType(StopCard));
    expect(
      find.descendant(of: find.byType(StopCard), matching: find.textContaining('Kitano-zaka')),
      findsOneWidget,
    );

    // The server has the subscription, for this device only.
    final rows = await Supabase.instance.client.from('subscription').select();
    expect(rows, hasLength(1));
    // Anchored on the stop, on the route it was followed on (server#73).
    expect(rows.single['scope'], 'routes');
    expect(rows.single['stop_id'], isNotNull);
    expect(rows.single['stop_sequence'], isNull);
    expect(rows.single['device_id'], userId);

    // Live trips with planned stops (tool/fake_live_trips.sh adds the
    // "Museum tour" for the demo audience): the real query, then follow a
    // stop of it, save its settings again and read it back.
    const tourId = 'd0000000-0000-4000-8000-0000000009d1';
    final today = formatDate(serviceDay(locationOf(null), DateTime.now()));
    final live = await api.fetchLiveTrips(
      operatorIds: ['d0000000-0000-4000-8000-000000000001'],
      serviceDates: [today],
    );
    if (live.isEmpty) {
      // ignore: avoid_print
      print('No live trip in the database: run tool/fake_live_trips.sh to test live trips.');
    } else {
      final tour = TripInstance(live.singleWhere((t) => t['id'] == tourId));
      expect(tour.isStandaloneLive, isTrue);
      expect(tour.plannedStops.map((s) => s.stopName.resolve('en')), ['Shin-Kobe Station', 'Sannomiya', 'School']);
      expect(tour.events, hasLength(3));

      await tester.tap(find.text('Museum tour'));
      await pumpUntil(tester, find.byKey(const ValueKey('live-stop-2')));
      await tester.tap(find.byKey(const ValueKey('live-stop-2')));
      await pumpUntil(tester, find.byKey(const Key('save-alert')));
      await tester.tap(find.byKey(const Key('save-alert')));
      // Back on the trip once the settings screen has closed: the stop's
      // bell now opens its settings.
      await pumpUntil(tester, find.byTooltip('Alert settings'));
      for (var i = 0; i < 50 && find.byKey(const Key('save-alert')).evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      await tester.pageBack();
      await pumpUntil(tester, find.byKey(const ValueKey('$tourId:2')));

      final followed = state.catalog.liveSubscriptionFor(tourId, 2)!;
      await api.saveSubscription(followed.copyWith(triggerValue: 10));
      final liveRows = await Supabase.instance.client
          .from('subscription')
          .select()
          .not('trip_instance_id', 'is', null);
      expect(liveRows, hasLength(1));
      expect(liveRows.single['trip_instance_id'], tourId);
      expect(liveRows.single['scope'], 'live_trip');
      expect(liveRows.single['stop_sequence'], 2);
      expect(liveRows.single['trigger_value'], 10);
    }

    // Delete my data from settings: rpc/delete_my_device, then sign out.
    // After the way back from the route has finished.
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await pumpUntil(tester, find.text('Delete my data'));
    await tester.scrollUntilVisible(
      find.text('Delete my data'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Delete my data'));
    await pumpUntil(tester, find.widgetWithText(FilledButton, 'Delete'));
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await pumpUntil(tester, find.byKey(const Key('lang-en')));
    expect(Supabase.instance.client.auth.currentUser, isNull);

    // The anonymous user is gone: a new device does not see the old
    // subscription, and the old one cannot sign back in with its session.
    await Supabase.instance.client.auth.signInAnonymously();
    expect(Supabase.instance.client.auth.currentUser!.id, isNot(userId));
    final after = await Supabase.instance.client.from('subscription').select();
    expect(after, isEmpty);
    await Supabase.instance.client.rpc('delete_my_device');
    await Supabase.instance.client.auth.signOut();
  });
}
