// Settings in groups, with privacy and each bus service on their own page
// (rider-app#103).
import 'package:buspilot_rider/src/platform/app_info.dart';
import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:buspilot_rider/src/ui/join_screen.dart';
import 'package:buspilot_rider/src/ui/operator_screen.dart';
import 'package:buspilot_rider/src/ui/privacy_screen.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// Records the URLs the app opens instead of opening them.
class _FakeLauncher extends UrlLauncherPlatform {
  final opened = <String>[];

  /// Schemes with no app on this phone.
  final missing = <String>{};

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return !missing.contains(Uri.parse(url).scheme);
  }
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  await tester.pumpAndSettle();
}

Future<void> _tapRow(WidgetTester tester, String key) async {
  await tester.scrollUntilVisible(find.byKey(ValueKey(key)), 100, scrollable: find.byType(Scrollable).last);
  // Wholly on screen, not just its top edge.
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  // Platform answers (package info, the OS channel) come outside fake time.
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initTimeZones);

  late _FakeLauncher launcher;
  setUp(() {
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    AppInfo.debugReset();
    // MainActivity's answer (tests run as Android).
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('org.buspilot.rider/system'),
      (call) async => '15',
    );
    PackageInfo.setMockInitialValues(
      appName: 'Buspilot',
      packageName: 'org.buspilot.rider',
      version: '1.2.3',
      buildNumber: '45',
      buildSignature: '',
    );
  });

  testWidgets('four groups; joined services are rows without Leave', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true));
    await _openSettings(tester);

    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Screen colours'), findsOneWidget);
    expect(find.text('Your buses'), findsOneWidget);
    expect(find.byKey(const ValueKey('operator-$opId')), findsOneWidget);
    expect(find.text('Leave'), findsNothing);
    // The privacy text is no longer on the main screen.
    expect(find.textContaining('Buspilot needs no account'), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('app-version')), 100);
    expect(find.text('Privacy and data'), findsOneWidget);
    expect(find.text('About Buspilot'), findsOneWidget);
    expect(find.text('1.2.3 (45)'), findsOneWidget);
  });

  testWidgets('nothing joined: "No bus services yet" and the join action', (tester) async {
    await pumpApp(tester, api: FakeApi());
    await _openSettings(tester);
    expect(find.byKey(const ValueKey('no-buses')), findsOneWidget);
    expect(find.text('No bus services yet'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byKey(const ValueKey('no-buses')), matching: find.text('Join a bus service')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(JoinScreen), findsOneWidget);
  });

  testWidgets('a bus service page: routes, news, links, and Leave at the bottom', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true));
    await _openSettings(tester);
    await _tapRow(tester, 'operator-$opId');

    expect(find.byType(OperatorScreen), findsOneWidget);
    expect(find.text('Kitano Demo International School'), findsWidgets);
    expect(find.byKey(const ValueKey('operator-route-$routeId')), findsOneWidget);
    expect(find.text('Welcome to Buspilot'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('operator-leave')), 100);
    expect(find.text('School office'), findsOneWidget);

    // A link opens in the phone's mail app.
    await tester.tap(find.text('School office'));
    await tester.pumpAndSettle();
    expect(launcher.opened, ['mailto:office@example.org']);

    // A route opens the route screen.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('operator-route-$routeId')), -100);
    await tester.tap(find.byKey(const ValueKey('operator-route-$routeId')));
    await tester.pumpAndSettle();
    expect(find.byType(RouteScreen), findsOneWidget);
  });

  testWidgets('leaving asks first; Cancel keeps the service', (tester) async {
    final api = FakeApi(joined: true);
    await pumpApp(tester, api: api);
    await _openSettings(tester);
    await _tapRow(tester, 'operator-$opId');
    await _tapRow(tester, 'operator-leave');
    expect(find.text('Leave Kitano Demo International School?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(api.calls, isNot(contains('leave:$opId')));
    expect(find.byType(OperatorScreen), findsOneWidget);
  });

  testWidgets('privacy page: short paragraphs, the policy link and Delete my data', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true));
    await _openSettings(tester);
    await _tapRow(tester, 'privacy');

    expect(find.byType(PrivacyScreen), findsOneWidget);
    expect(find.textContaining('Buspilot needs no account.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('If you don\'t use Buspilot for 90 days'),
      200,
      scrollable: find.descendant(of: find.byType(PrivacyScreen), matching: find.byType(Scrollable)).first,
    );
    expect(find.textContaining('If you don\'t use Buspilot for 90 days'), findsOneWidget);
    // Each paragraph on its own.
    expect(find.textContaining(RegExp('needs no account.*90 days', dotAll: true)), findsNothing);
    await _tapRow(tester, 'privacy-policy');
    expect(launcher.opened, ['https://buspilot.org/en/privacy/']);
    expect(find.text('Delete my data'), findsOneWidget);
  });

  testWidgets('in Japanese, the website and the policy open in Japanese', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true), language: 'ja');
    await tester.tap(find.byTooltip('設定'));
    await tester.pumpAndSettle();
    expect(find.text('利用中のバス'), findsOneWidget);
    await _tapRow(tester, 'website');
    expect(launcher.opened, ['https://buspilot.org/']);
    await _tapRow(tester, 'privacy');
    await _tapRow(tester, 'privacy-policy');
    expect(launcher.opened.last, 'https://buspilot.org/privacy/');
  });

  testWidgets('Send feedback: an email with only the app version and system', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true));
    await _openSettings(tester);
    await _tapRow(tester, 'website');
    expect(launcher.opened, ['https://buspilot.org/en/']);
    await _tapRow(tester, 'feedback');

    final mail = Uri.parse(launcher.opened.last);
    expect(mail.scheme, 'mailto');
    expect(mail.path, 'hello@buspilot.org');
    final query = Uri.splitQueryString(mail.query);
    expect(query.keys, unorderedEquals(['subject', 'body']));
    expect(query['subject'], 'Feedback on Buspilot');
    final info = query['body']!.trim().split('\n').where((line) => line.trim().isNotEmpty).toList();
    expect(info, hasLength(3));
    expect(info[0], '---');
    expect(info[1], 'App version: 1.2.3 (45)');
    expect(info[2], 'Phone OS and version: Android 15');
    // Spaces as %20, not "+" (mail apps would show the plus signs).
    expect(launcher.opened.last, isNot(contains('+')));
  });

  testWidgets('Send feedback with no mail app: says where to write', (tester) async {
    launcher.missing.add('mailto');
    await pumpApp(tester, api: FakeApi(joined: true));
    await _openSettings(tester);
    await _tapRow(tester, 'feedback');
    expect(find.text('No email app found. Please write to hello@buspilot.org.'), findsOneWidget);
  });

  testWidgets('public beta note on the home screen: feedback, and closed for good (#254)', (tester) async {
    final store = await freshStore(betaNoteClosed: false);
    await pumpApp(tester, api: FakeApi(), store: store);
    expect(find.text('Public beta'), findsOneWidget);
    // No timetables to search here: the note does not promise them.
    expect(find.textContaining('timetables'), findsNothing);

    await tester.tap(find.byKey(const Key('beta-note-feedback')));
    await tester.pumpAndSettle();
    expect(Uri.parse(launcher.opened.last).path, 'hello@buspilot.org');
    // Still there: sending feedback does not close it.
    expect(find.byKey(const Key('beta-note')), findsOneWidget);

    await tester.tap(find.byKey(const Key('beta-note-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('beta-note')), findsNothing);
    expect(find.text('No bus services yet'), findsOneWidget);

    // The next start reads it from the phone.
    await tester.pumpWidget(const SizedBox());
    await pumpApp(tester, api: FakeApi(), store: await LocalStore.open(cacheFile: MemoryCacheFile()));
    expect(find.text('No bus services yet'), findsOneWidget);
    expect(find.byKey(const Key('beta-note')), findsNothing);
  });

  testWidgets('public beta note names the timetables once they can be searched (#254)', (tester) async {
    await pumpApp(tester, api: FakeApi(), store: await freshStore(betaNoteClosed: false), areas: fakeAreas(FakeAreaSource()));
    expect(find.byKey(const Key('beta-note')), findsOneWidget);
    expect(find.textContaining('look up timetables of public bus lines'), findsOneWidget);
  });

  testWidgets('public beta note fits a small phone with large text, in Japanese (#254)', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, api: FakeApi(), store: await freshStore(betaNoteClosed: false, language: 'ja'));
    expect(find.text('ベータ版（テスト公開中）'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('after leaving, the page slides out still showing the service', (tester) async {
    final api = FakeApi(joined: true);
    await pumpApp(tester, api: api);
    await _openSettings(tester);
    await _tapRow(tester, 'operator-$opId');
    await _tapRow(tester, 'operator-leave');
    await tester.tap(find.widgetWithText(FilledButton, 'Leave'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    // Frame by frame while the page goes: never blank.
    var frames = 0;
    while (find.byType(OperatorScreen).evaluate().isNotEmpty && frames < 60) {
      expect(
        find.descendant(of: find.byType(OperatorScreen), matching: find.text('Kitano Demo International School')),
        findsWidgets,
      );
      await tester.pump(const Duration(milliseconds: 16));
      frames++;
    }
    expect(find.byType(OperatorScreen), findsNothing);
    expect(api.calls, contains('leave:$opId'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('operator-$opId')), findsNothing);
  });

  testWidgets('the page closes when the service goes away while it is open', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true));
    await _openSettings(tester);
    await _tapRow(tester, 'operator-$opId');
    // Left elsewhere (or removed on the server) while the page is open.
    await tester.runAsync(() => state.follows.leaveOperator(opId));
    await tester.pump();
    expect(find.text('Kitano Demo International School'), findsWidgets, reason: 'not blank while it goes');
    await tester.pumpAndSettle();
    expect(find.byType(OperatorScreen), findsNothing);
    expect(find.text('No bus services yet'), findsOneWidget);
  });

  testWidgets('the page under a route screen is taken out when the service goes away', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true));
    await _openSettings(tester);
    await _tapRow(tester, 'operator-$opId');
    await tester.tap(find.byKey(const ValueKey('operator-route-$routeId')));
    await tester.pumpAndSettle();
    await tester.runAsync(() => state.follows.leaveOperator(opId));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(OperatorScreen, skipOffstage: false), findsNothing);
  });

  testWidgets('a route from a QR code opens its route screen', (tester) async {
    await pumpApp(tester, api: FakeApi()..publicJoined = true);
    await _openSettings(tester);
    expect(find.byKey(const ValueKey('no-buses')), findsNothing);
    await tester.tap(
      find.descendant(of: find.byKey(const ValueKey('public-route-$routeId')), matching: find.text('Morning route A')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(RouteScreen), findsOneWidget);
  });
}
