import 'dart:async';

import 'package:buspilot_rider/src/config.dart';
import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/public_link.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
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

/// A build that cannot sign in any more (no captcha site key while Supabase
/// Auth wants a token) says to update the app (rider-app#97).
void main() {
  setUpAll(initTimeZones);

  late _FakeLauncher launcher;
  setUp(() => UrlLauncherPlatform.instance = launcher = _FakeLauncher());

  test('a refusal without a token source means "update the app"', () async {
    await expectLater(
      signInWithCaptcha<String>(null, (_) async => throw const CaptchaRejectedException('no token')),
      throwsA(isA<UpdateRequiredException>()),
    );
  });

  testWidgets('first start: the update screen, not the server error', (tester) async {
    final api = FakeApi(joined: true)..captchaRequired = true;
    final state = await pumpApp(tester, api: api);
    expect(api.calls, contains('signIn:rejected:none'));
    expect(state.startup, StartupState.updateRequired);
    expect(state.serverError, isFalse);
    expect(find.text('Please update Buspilot'), findsOneWidget);
    expect(find.text('No connection'), findsNothing);

    await tester.tap(find.byKey(const Key('update-app')));
    await tester.pumpAndSettle();
    expect(launcher.opened, [AppConfig.playStoreAppUrl]);
  });

  testWidgets('on iOS the button opens the website (no App Store listing yet)', (tester) async {
    final api = FakeApi(joined: true)..captchaRequired = true;
    await pumpApp(tester, api: api, platform: 'ios');
    await tester.tap(find.byKey(const Key('update-app')));
    await tester.pumpAndSettle();
    expect(launcher.opened, [AppConfig.websiteUrl]);
  });

  testWidgets('in Japanese', (tester) async {
    final api = FakeApi(joined: true)..captchaRequired = true;
    await pumpApp(tester, api: api, language: 'ja');
    expect(find.text('Buspilotを更新してください'), findsOneWidget);
    expect(find.text('アプリを更新する'), findsOneWidget);
  });

  testWidgets('with a cache but no session on the phone (deleted data): not the stale cache', (tester) async {
    final store = await freshStore();
    final first = FakeApi(joined: true);
    await pumpApp(tester, api: first, store: store);
    expect(store.readCache(), isNotNull);

    final api = FakeApi(joined: true)..captchaRequired = true;
    final state = await pumpApp(tester, api: api, store: store);
    expect(state.startup, StartupState.updateRequired);
    expect(find.text('Please update Buspilot'), findsOneWidget);
  });

  testWidgets('a public link that finds the session gone: the update screen, nothing on top', (tester) async {
    final api = FakeApi();
    final state = await pumpApp(tester, api: api);
    expect(state.startup, StartupState.ready);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('on top'))));
    await tester.pumpAndSettle();
    expect(find.text('on top'), findsOneWidget);

    api
      ..hasSession = false
      ..captchaRequired = true;
    await expectLater(state.openPublicLink(const PublicLink(PublicLinkKind.route, routeCode)), throwsA(isA<UpdateRequiredException>()));
    await tester.pumpAndSettle();
    expect(state.startup, StartupState.updateRequired);
    expect(find.text('on top'), findsNothing);
    expect(find.text('Please update Buspilot'), findsOneWidget);
  });

  testWidgets('an invite code that finds the session gone: the update screen, no join error', (tester) async {
    final api = FakeApi();
    final state = await pumpApp(tester, api: api);
    await tester.tap(find.text('Join a bus service'));
    await tester.pumpAndSettle();

    api
      ..hasSession = false
      ..captchaRequired = true;
    await tester.enterText(find.byKey(const Key('invite-code')), demoCode);
    await tester.tap(find.byKey(const Key('join-button')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    // While the join screen slides out: no "could not check" message.
    expect(find.textContaining('could not'), findsNothing);
    await tester.pumpAndSettle();
    expect(api.calls, contains('signIn:rejected:none'));
    expect(state.startup, StartupState.updateRequired);
    expect(find.byKey(const Key('invite-code')), findsNothing);
    expect(find.text('Please update Buspilot'), findsOneWidget);
  });

  testWidgets('a public link opened from outside: the update screen, no link error', (tester) async {
    final api = FakeApi();
    final links = StreamController<Uri>();
    addTearDown(links.close);
    final state = await pumpApp(tester, api: api, links: links.stream);

    api
      ..hasSession = false
      ..captchaRequired = true;
    links.add(const PublicLink(PublicLinkKind.route, routeCode).uri);
    // Frame by frame, while the link screen opens and slides out again:
    // never its "could not open" message.
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.textContaining('could not be opened', skipOffstage: false), findsNothing);
    }
    await tester.pumpAndSettle();
    expect(api.calls, contains('joinPublic:$routeId'));
    expect(state.startup, StartupState.updateRequired);
    expect(find.text('Please update Buspilot'), findsOneWidget);
  });
}
