import 'package:buspilot_rider/src/app.dart';
import 'package:buspilot_rider/src/area/area_nearby.dart';
import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/platform/install_referrer.dart';
import 'package:buspilot_rider/src/push/push_service.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:buspilot_rider/src/ui/captcha_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;

import 'fake_api.dart';

/// Monday 2026-11-23 07:40 in Kobe.
final mondayMorning = DateTime.utc(2026, 11, 22, 22, 40);

void initTimeZones() => tzdata.initializeTimeZones();

/// [timetableNoteSeen]: the one-time 時刻表 note was already shown, so it
/// does not open over the screens of tests that are not about it.
/// [betaNoteClosed]: the same for the public beta note on the home screen.
Future<LocalStore> freshStore({bool onboarded = true, String? language = 'en', bool timetableNoteSeen = true, bool betaNoteClosed = true}) async {
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final store = await LocalStore.open(cacheFile: MemoryCacheFile());
  if (onboarded) await store.setOnboarded();
  if (timetableNoteSeen) await store.setTimetableNoteSeen();
  if (betaNoteClosed) await store.setBetaNoteClosed();
  await store.setLanguage(language);
  return store;
}

/// Starts the app on [api] with a fixed clock and waits until it settles
/// (unless not [start] or not [settle]).
Future<AppState> pumpApp(
  WidgetTester tester, {
  required FakeApi api,
  DateTime? now,
  LocalStore? store,
  bool onboarded = true,
  String? language = 'en',
  Stream<Uri>? links,
  PushService? push,
  String mapStyleUrl = '',
  String mapStyleUrlDark = '',
  String phoneLanguage = 'en',
  EngineLive? engine,
  String platform = 'android',
  InstallReferrer installReferrer = const NoInstallReferrer(),
  bool splash = false,
  Areas? areas,
  PositionSource position = const NoPositionSource(),
  bool start = true,
  bool settle = true,
  String captchaSiteKey = '',
  CaptchaViewBuilder captchaView = fakeCaptchaView,
  Future<int?> Function()? buildNumber,
  DateTime Function()? clockSource,
}) async {
  final s = store ?? await freshStore(onboarded: onboarded, language: language);
  var clock = now ?? mondayMorning;
  final state = AppState(
    api: api,
    store: s,
    clock: clockSource ?? () => clock,
    phoneLanguage: () => phoneLanguage,
    push: push ?? const NoPushService(),
    mapStyleUrl: mapStyleUrl,
    mapStyleUrlDark: mapStyleUrlDark,
    engine: engine,
    platform: platform,
    installReferrer: installReferrer,
    areas: areas,
    position: position,
    captchaSiteKey: captchaSiteKey,
    buildNumber: buildNumber,
  );
  await tester.pumpWidget(RiderApp(state: state, links: links, splash: splash, captchaView: captchaView));
  if (start) await tester.runAsync(state.start);
  if (settle) await tester.pumpAndSettle();
  return state;
}

/// On the route screen: opens today's trips and picks the one at [time],
/// unfolding the trips that are over when it is one of them.
Future<void> pickTrip(WidgetTester tester, String time) async {
  await tester.tap(find.byKey(const Key('other-trips')));
  await tester.pumpAndSettle();
  final row = find.descendant(of: find.byKey(const Key('trips-sheet')), matching: find.text(time));
  if (row.evaluate().isEmpty) {
    await tester.tap(find.byKey(const Key('trips-over')));
    await tester.pumpAndSettle();
  }
  await tester.tap(row);
  await tester.pumpAndSettle();
}

/// Stands in for the Turnstile web view in tests (the test reports the
/// token or failure through the state).
Widget fakeCaptchaView(
  BuildContext context, {
  required String siteKey,
  required String language,
  required bool dark,
  required void Function(String token) onToken,
  required VoidCallback onFailed,
}) => const SizedBox(
  key: Key('captcha'),
  width: 40,
  height: 40,
  child: ColoredBox(color: Color(0xFF000000)),
);
