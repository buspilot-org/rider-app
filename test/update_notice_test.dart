import 'package:buspilot_rider/src/config.dart';
import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/app_version.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

class _FakeLauncher extends UrlLauncherPlatform {
  _FakeLauncher({this.storeApp = true});

  /// The phone has an app for market:// links (the Play Store).
  final bool storeApp;
  final opened = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    if (url.startsWith('market:') && !storeApp) {
      throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
    }
    return true;
  }
}

/// The newest build in the store (server#151): an older build offers the
/// update on the home screen; the rider can close it for a few days
/// (rider-app#120).
void main() {
  setUpAll(initTimeZones);

  late _FakeLauncher launcher;
  setUp(() => UrlLauncherPlatform.instance = launcher = _FakeLauncher());

  Future<int?> build12() async => 12;
  final notice = find.byKey(const Key('update-notice'));

  testWidgets('below the newest build: the notice, the Play Store app on Update', (tester) async {
    final api = FakeApi(joined: true)
      ..minBuild = 10
      ..latestBuild = 13;
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(state.startup, StartupState.ready);
    expect(notice, findsOneWidget);
    expect(find.text('A new version of Buspilot is available.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('update-notice-open')));
    await tester.pumpAndSettle();
    expect(launcher.opened, [AppConfig.playStoreAppUrl]);
    expect(notice, findsOneWidget);
  });

  testWidgets('no Play Store app: the https listing', (tester) async {
    UrlLauncherPlatform.instance = launcher = _FakeLauncher(storeApp: false);
    final api = FakeApi(joined: true)..latestBuild = 13;
    await pumpApp(tester, api: api, buildNumber: build12);
    await tester.tap(find.byKey(const Key('update-notice-open')));
    await tester.pumpAndSettle();
    expect(launcher.opened, [AppConfig.playStoreAppUrl, AppConfig.playStoreUrl]);
  });

  testWidgets('on iOS Update opens the website', (tester) async {
    final api = FakeApi(joined: true)..latestBuild = 13;
    await pumpApp(tester, api: api, buildNumber: build12, platform: 'ios');
    await tester.tap(find.byKey(const Key('update-notice-open')));
    await tester.pumpAndSettle();
    expect(launcher.opened, [AppConfig.websiteUrl]);
  });

  testWidgets('in Japanese', (tester) async {
    final api = FakeApi(joined: true)..latestBuild = 13;
    await pumpApp(tester, api: api, buildNumber: build12, language: 'ja');
    expect(find.text('Buspilotの新しいバージョンがあります。'), findsOneWidget);
    expect(find.text('更新する'), findsOneWidget);
  });

  testWidgets('at the newest build: no notice', (tester) async {
    final api = FakeApi(joined: true)..latestBuild = 12;
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(api.calls, contains('minBuild:android'));
    expect(state.version.updateAvailable, isFalse);
    expect(notice, findsNothing);
  });

  testWidgets('above the newest build: no notice', (tester) async {
    final api = FakeApi(joined: true)..latestBuild = 11;
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(api.calls, contains('minBuild:android'));
    expect(state.version.updateAvailable, isFalse);
    expect(notice, findsNothing);
  });

  testWidgets('no newest build in the row: no notice', (tester) async {
    final api = FakeApi(joined: true)..minBuild = 0;
    await pumpApp(tester, api: api, buildNumber: build12);
    expect(notice, findsNothing);
  });

  testWidgets('below the minimum: the update screen only', (tester) async {
    final api = FakeApi(joined: true)
      ..minBuild = 13
      ..latestBuild = 14;
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(state.startup, StartupState.updateRequired);
    expect(state.version.updateAvailable, isFalse);
    expect(find.text('Please update Buspilot'), findsOneWidget);
    expect(notice, findsNothing);
  });

  testWidgets('the read fails: no notice, starts as usual', (tester) async {
    final api = FakeApi(joined: true)
      ..latestBuild = 13
      ..minBuildError = Exception('column app_version_policy.latest_build does not exist');
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(state.startup, StartupState.ready);
    expect(notice, findsNothing);
  });

  testWidgets('offline: no notice', (tester) async {
    final api = FakeApi(joined: true)
      ..latestBuild = 13
      ..minBuildError = const OfflineException('fake offline');
    await pumpApp(tester, api: api, buildNumber: build12);
    expect(notice, findsNothing);
  });

  testWidgets('closed: away for a few days, back after them', (tester) async {
    var now = mondayMorning;
    final api = FakeApi(joined: true)..latestBuild = 13;
    final store = await freshStore();
    final state = await pumpApp(tester, api: api, buildNumber: build12, store: store, clockSource: () => now);
    expect(notice, findsOneWidget);

    await tester.tap(find.byKey(const Key('update-notice-close')));
    await tester.pumpAndSettle();
    expect(notice, findsNothing);

    // Still closed after a restart and two days later.
    now = now.add(const Duration(days: 2));
    final restarted = await pumpApp(
      tester,
      api: FakeApi(joined: true)..latestBuild = 13,
      buildNumber: build12,
      store: store,
      clockSource: () => now,
    );
    expect(restarted.version.updateAvailable, isFalse);
    expect(notice, findsNothing);

    now = mondayMorning.add(AppVersion.noticePause);
    expect(state.version.updateAvailable, isTrue);
    await tester.runAsync(restarted.refresh);
    await tester.pumpAndSettle();
    expect(notice, findsOneWidget);
  });

  testWidgets('closed while the clock was ahead: back once it is right', (tester) async {
    var now = mondayMorning.add(const Duration(days: 30));
    final api = FakeApi(joined: true)..latestBuild = 13;
    final state = await pumpApp(tester, api: api, buildNumber: build12, clockSource: () => now);
    await tester.tap(find.byKey(const Key('update-notice-close')));
    await tester.pumpAndSettle();
    expect(state.version.updateAvailable, isFalse);

    now = mondayMorning;
    expect(state.version.updateAvailable, isTrue);
  });

  testWidgets('a failed later read keeps the notice', (tester) async {
    var now = mondayMorning;
    final api = FakeApi(joined: true)..latestBuild = 13;
    final state = await pumpApp(tester, api: api, buildNumber: build12, clockSource: () => now);
    expect(notice, findsOneWidget);

    api.minBuildError = Exception('server error');
    now = now.add(AppVersion.recheckEvery);
    await tester.runAsync(state.resumed);
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('minBuild')).length, 2);
    expect(notice, findsOneWidget);
  });

  testWidgets('closed, then an even newer build: the notice again', (tester) async {
    final api = FakeApi(joined: true)..latestBuild = 13;
    final store = await freshStore();
    await pumpApp(tester, api: api, buildNumber: build12, store: store, now: mondayMorning);
    await tester.tap(find.byKey(const Key('update-notice-close')));
    await tester.pumpAndSettle();
    expect(notice, findsNothing);

    final newer = FakeApi(joined: true)..latestBuild = 14;
    await pumpApp(tester, api: newer, buildNumber: build12, store: store, now: mondayMorning);
    expect(notice, findsOneWidget);
  });

  testWidgets('back in the foreground: a newer build found later shows the notice', (tester) async {
    var now = mondayMorning;
    final api = FakeApi(joined: true)..latestBuild = 12;
    final state = await pumpApp(tester, api: api, buildNumber: build12, clockSource: () => now);
    expect(notice, findsNothing);

    api.latestBuild = 13;
    now = now.add(AppVersion.recheckEvery);
    await tester.runAsync(state.resumed);
    await tester.pumpAndSettle();
    expect(notice, findsOneWidget);
  });
}
