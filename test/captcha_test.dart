import 'dart:async';

import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/captcha_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// Captcha before the first anonymous sign-in (server#10).
void main() {
  setUpAll(initTimeZones);

  Future<AppState> startWithCaptcha(WidgetTester tester, FakeApi api, {String siteKey = 'site'}) async {
    final state = await pumpApp(tester, api: api, captchaSiteKey: siteKey, start: false, settle: false);
    unawaited(state.start());
    await tester.pump();
    await tester.pump();
    return state;
  }

  /// Lets the start go on after the captcha reported; the loading screen
  /// animates meanwhile, so this pumps frames instead of settling.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('without a site key the app signs in without a captcha', (tester) async {
    final api = FakeApi(joined: true);
    final state = await pumpApp(tester, api: api);
    expect(api.calls, contains('signIn'));
    expect(state.startup, StartupState.ready);
    expect(find.byKey(const Key('captcha')), findsNothing);
  });

  testWidgets('with a site key the first sign-in waits for the captcha token', (tester) async {
    final api = FakeApi(joined: true);
    final state = await startWithCaptcha(tester, api);
    expect(state.captcha.pending, isTrue);
    expect(find.byKey(const Key('captcha')), findsOneWidget);
    expect(api.calls.where((c) => c.startsWith('signIn')), isEmpty);

    state.captcha.solved('token-site');
    await settle(tester);
    expect(api.calls, contains('signIn:token-site'));
    expect(state.startup, StartupState.ready);
    expect(state.captcha.pending, isFalse);
    expect(find.byKey(const Key('captcha')), findsNothing);
  });

  testWidgets('a device that is signed in already needs no captcha', (tester) async {
    final api = FakeApi(joined: true)..hasSession = true;
    final state = await pumpApp(tester, api: api, captchaSiteKey: 'site');
    expect(state.startup, StartupState.ready);
    expect(api.calls, contains('signIn'));
    expect(api.calls.where((c) => c.startsWith('signIn:')), isEmpty);
  });

  testWidgets('no token (offline, blocked): the start screen offers to try again', (tester) async {
    final api = FakeApi(joined: true);
    final state = await startWithCaptcha(tester, api);
    state.captcha.failed();
    await settle(tester);
    expect(state.startup, StartupState.offlineNoData);
    expect(api.calls.where((c) => c.startsWith('signIn')), isEmpty);

    unawaited(state.retry());
    await tester.pump();
    await tester.pump();
    expect(state.captcha.pending, isTrue);
    state.captcha.solved('token-site');
    await settle(tester);
    expect(state.startup, StartupState.ready);
  });

  testWidgets('a token Supabase refuses is replaced once', (tester) async {
    final api = FakeApi(joined: true)..rejectedCaptchaTokens.add('token-site');
    final state = await startWithCaptcha(tester, api);
    state.captcha.solved('token-site');
    await settle(tester);
    // Asked again: the second token is refused too, so the start fails as a
    // server error (not offline), with the retry screen.
    expect(api.calls, contains('signIn:rejected:token-site'));
    expect(state.captcha.pending, isTrue);
    state.captcha.solved('token-site');
    await settle(tester);
    expect(api.calls.where((c) => c == 'signIn:rejected:token-site'), hasLength(2));
    expect(state.startup, StartupState.offlineNoData);
    expect(state.serverError, isTrue);
  });

  testWidgets('after a refused token a fresh one signs in', (tester) async {
    final api = FakeApi(joined: true)..rejectedCaptchaTokens.add('expired');
    final state = await startWithCaptcha(tester, api);
    state.captcha.solved('expired');
    await settle(tester);
    expect(state.captcha.pending, isTrue);
    state.captcha.solved('fresh');
    await settle(tester);
    expect(api.calls, containsAllInOrder(['signIn:rejected:expired', 'signIn:fresh']));
    expect(state.startup, StartupState.ready);
  });
  testWidgets('each request gets a new captcha page', (tester) async {
    final api = FakeApi(joined: true)..rejectedCaptchaTokens.add('expired');
    final state = await startWithCaptcha(tester, api);
    final attempt = state.captcha.attempt;
    state.captcha.solved('expired');
    await settle(tester);
    expect(state.captcha.attempt, attempt + 1);
    expect(find.byKey(ValueKey(state.captcha.attempt)), findsOneWidget);
    expect(find.byKey(ValueKey(attempt)), findsNothing);
    state.captcha.solved('fresh');
    await settle(tester);
    expect(state.startup, StartupState.ready);
  });

  testWidgets('the captcha shows over the splash', (tester) async {
    final api = FakeApi(joined: true);
    final state = await pumpApp(tester, api: api, captchaSiteKey: 'site', start: false, settle: false, splash: true);
    unawaited(state.start());
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('captcha')).hitTestable(), findsOneWidget);
    state.captcha.solved('token');
    await settle(tester);
    expect(api.calls, contains('signIn:token'));
    // The splash plays out (its timers end with it).
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 5));
  });

  group('signInWithCaptcha', () {
    test('without a source signs in without a token', () async {
      expect(await signInWithCaptcha(null, (t) async => t), isNull);
    });

    test('no token is offline', () async {
      expect(
        () => signInWithCaptcha(() async => null, (t) async => t),
        throwsA(isA<OfflineException>()),
      );
    });

    test('a refused token is replaced once, then the refusal stands', () async {
      final tokens = ['a', 'b', 'c'];
      final tried = <String?>[];
      await expectLater(
        signInWithCaptcha(() async => tokens.removeAt(0), (t) async {
          tried.add(t);
          throw CaptchaRejectedException(t!);
        }),
        throwsA(isA<CaptchaRejectedException>()),
      );
      expect(tried, ['a', 'b']);
    });
  });

  test('the Turnstile page reports through the channel and never retries unseen', () {
    final html = turnstileHtml(siteKey: 'key-1', language: 'ja', dark: true);
    expect(html, contains('"sitekey":"key-1"'));
    expect(html, contains('"appearance":"interaction-only"'));
    expect(html, contains('"language":"ja"'));
    expect(html, contains('"theme":"dark"'));
    expect(html, contains('"retry":"never"'));
    expect(html, contains("Captcha.postMessage"));
    expect(html, contains('render=explicit'));
  });
}
