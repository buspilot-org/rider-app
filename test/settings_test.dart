// Settings in groups, with privacy and each bus service on their own page
// (rider-app#103).
import 'package:buspilot_rider/src/platform/app_info.dart';
import 'package:buspilot_rider/src/ui/join_screen.dart';
import 'package:buspilot_rider/src/ui/operator_screen.dart';
import 'package:buspilot_rider/src/ui/privacy_screen.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// Records the URLs the app opens instead of opening them.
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

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  await tester.pumpAndSettle();
}

Future<void> _tapRow(WidgetTester tester, String key) async {
  await tester.scrollUntilVisible(find.byKey(ValueKey(key)), 100, scrollable: find.byType(Scrollable).last);
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initTimeZones);

  late _FakeLauncher launcher;
  setUp(() {
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    AppInfo.debugReset();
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
    expect(info[2], startsWith('Phone system: '));
    // Spaces as %20, not "+" (mail apps would show the plus signs).
    expect(launcher.opened.last, isNot(contains('+')));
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
