import 'package:buspilot_rider/src/state/app_version.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

class _FakeLauncher extends UrlLauncherPlatform {
  final opened = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

/// "What's new" in settings (rider-app#121): the rider app's release notes
/// on the website in the app's language, with a dot on the entry and on the
/// settings button while a newer build is in the store.
void main() {
  setUpAll(initTimeZones);

  late _FakeLauncher launcher;
  setUp(() => UrlLauncherPlatform.instance = launcher = _FakeLauncher());

  Future<int?> build12() async => 12;
  final entry = find.byKey(const ValueKey('whats-new'));
  final dot = find.byKey(const Key('newer-build-dot'));

  Future<void> openSettings(WidgetTester tester, String tooltip) async {
    await tester.tap(find.byTooltip(tooltip));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(entry, 100, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
  }

  testWidgets('in English: the entry opens the English release notes', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true)..latestBuild = 12, buildNumber: build12);
    await openSettings(tester, 'Settings');
    expect(find.text("What's new in the app"), findsOneWidget);
    expect(find.text('Changes in each version (website)'), findsOneWidget);

    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(launcher.opened, ['https://buspilot.org/en/updates/rider']);
  });

  testWidgets('in Japanese: the entry opens the Japanese release notes', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true)..latestBuild = 12, buildNumber: build12, language: 'ja');
    await openSettings(tester, '設定');
    expect(find.text('アプリの更新情報'), findsOneWidget);
    expect(find.text('バージョンごとの変更点（ウェブサイト）'), findsOneWidget);

    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(launcher.opened, ['https://buspilot.org/updates/rider']);
  });

  testWidgets('at the newest build: no dot', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true)..latestBuild = 12, buildNumber: build12);
    expect(state.version.newerBuildInStore, isFalse);
    expect(dot, findsNothing);
    await openSettings(tester, 'Settings');
    expect(dot, findsNothing);
  });

  testWidgets('no newest build in the row: no dot', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true)..minBuild = 0, buildNumber: build12);
    expect(dot, findsNothing);
    await openSettings(tester, 'Settings');
    expect(dot, findsNothing);
  });

  testWidgets('below the newest build: a dot on the settings button and on the entry', (tester) async {
    final semantics = tester.ensureSemantics();
    final state = await pumpApp(tester, api: FakeApi(joined: true)..latestBuild = 13, buildNumber: build12);
    expect(state.version.newerBuildInStore, isTrue);
    final button = find.byTooltip('Settings');
    expect(find.descendant(of: button, matching: dot), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('A new version is available')), findsOneWidget);

    await openSettings(tester, 'Settings');
    expect(find.descendant(of: entry, matching: dot), findsOneWidget);
    // Read after the title, with the subtitle.
    expect(
      find.bySemanticsLabel(
        RegExp("What's new in the app\n.*Changes in each version \\(website\\)\nA new version is available"),
      ),
      findsOneWidget,
    );
    // Not in a tear-down: the test checks for open handles before those run.
    semantics.dispose();
  });

  testWidgets('the dot stays when the update notice is closed', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true)..latestBuild = 13, buildNumber: build12);
    await tester.tap(find.byKey(const Key('update-notice-close')));
    await tester.pumpAndSettle();
    expect(state.version.updateAvailable, isFalse);
    expect(state.version.newerBuildInStore, isTrue);
    expect(find.descendant(of: find.byTooltip('Settings'), matching: dot), findsOneWidget);
  });

  testWidgets('notice closed earlier: the dot at once, no card', (tester) async {
    final store = await freshStore();
    await store.setUpdateNoticeClosed(mondayMorning, 13);
    final state = await pumpApp(
      tester,
      api: FakeApi(joined: true)..latestBuild = 13,
      buildNumber: build12,
      store: store,
      now: mondayMorning.add(const Duration(days: 1)),
    );
    expect(find.byKey(const Key('update-notice')), findsNothing);
    expect(state.version.updateAvailable, isFalse);
    expect(find.descendant(of: find.byTooltip('Settings'), matching: dot), findsOneWidget);
  });

  testWidgets('notice closed for the newest build: a later read shows only the dot', (tester) async {
    var now = mondayMorning;
    final store = await freshStore();
    await store.setUpdateNoticeClosed(mondayMorning, 13);
    final api = FakeApi(joined: true)..latestBuild = 12;
    final state = await pumpApp(tester, api: api, buildNumber: build12, store: store, clockSource: () => now);
    expect(dot, findsNothing);

    // Only the dot changes (the card stays closed for build 13).
    api.latestBuild = 13;
    now = now.add(AppVersion.recheckEvery);
    await tester.runAsync(state.resumed);
    await tester.pumpAndSettle();
    expect(state.version.updateAvailable, isFalse);
    expect(find.byKey(const Key('update-notice')), findsNothing);
    expect(find.descendant(of: find.byTooltip('Settings'), matching: dot), findsOneWidget);
  });

  testWidgets('notice closed, then the newest build is this one: the dot goes', (tester) async {
    var now = mondayMorning;
    final api = FakeApi(joined: true)..latestBuild = 13;
    final state = await pumpApp(tester, api: api, buildNumber: build12, clockSource: () => now);
    await tester.tap(find.byKey(const Key('update-notice-close')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byTooltip('Settings'), matching: dot), findsOneWidget);

    api.latestBuild = 12;
    now = now.add(AppVersion.recheckEvery);
    await tester.runAsync(state.resumed);
    await tester.pumpAndSettle();
    expect(state.version.newerBuildInStore, isFalse);
    expect(dot, findsNothing);
  });

  testWidgets('the read fails: no dot', (tester) async {
    final api = FakeApi(joined: true)
      ..latestBuild = 13
      ..minBuildError = Exception('server error');
    await pumpApp(tester, api: api, buildNumber: build12);
    expect(dot, findsNothing);
  });
}
