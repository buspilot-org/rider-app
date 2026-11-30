import 'package:buspilot_rider/src/push/push_alert.dart';
import 'package:buspilot_rider/src/ui/home_screen.dart';
import 'package:buspilot_rider/src/ui/join_screen.dart';
import 'package:buspilot_rider/src/ui/settings_screen.dart';
import 'package:buspilot_rider/src/ui/splash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_push.dart';
import 'fakes/harness.dart';

final _splash = find.byKey(const Key('splash'));

/// The symbol the splash draws now.
SplashSymbol _symbol(WidgetTester tester) => tester.widget(find.descendant(of: _splash, matching: find.byType(SplashSymbol)));

/// Pumps frames as a phone would (every 16 ms) for [ms] milliseconds.
Future<void> _frames(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  setUpAll(initTimeZones);
  setUp(() {
    final shown = SplashOverlay.firstFrameShown;
    SplashOverlay.firstFrameShown = () async {};
    addTearDown(() => SplashOverlay.firstFrameShown = shown);
  });

  testWidgets('cold start: the arc draws in, a tap anywhere ends it at once', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true), splash: true, settle: false);
    await tester.pump();
    expect(_splash, findsOneWidget);

    await _frames(tester, 400);
    final drawing = _symbol(tester);
    expect(drawing.arc, inExclusiveRange(0, 1));
    expect(drawing.dotScale, greaterThan(0));

    // A tap in a corner, far from the symbol: gone in the next frame, no fade.
    await tester.tapAt(const Offset(20, 580));
    await tester.pump();
    expect(_splash, findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('nothing moves before the system splash has faded (rider-app#50)', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true), splash: true, settle: false);
    await tester.pump();
    // The system splash fades over about the first 250 ms (measured): the
    // empty ring on every frame until then.
    for (var t = 16; t <= 256; t += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      expect((_symbol(tester).arc, _symbol(tester).dotScale), (0, 0), reason: 'still at $t ms, under the fading system splash');
    }
    await _frames(tester, 64);
    expect(_symbol(tester).arc, greaterThan(0));
  });

  test('delay, animation and fade fit in the cap with frames to spare', () {
    // Four frames: the ticker starts on the vsync after the timer, and the end
    // is seen on a frame, so about one is used up by that.
    expect(splashStartDelay + splashAnimation + splashFade + const Duration(milliseconds: 64), lessThanOrEqualTo(splashMax));
  });

  testWidgets('the tap goes no further, and screen readers see only the splash', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, api: FakeApi(joined: true), splash: true, settle: false);
    await tester.pump();
    expect(find.bySemanticsLabel('Buspilot'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget, reason: 'home is built underneath');
    expect(find.semantics.byPredicate((n) => n.tooltip == 'Settings'), findsNothing, reason: 'but not reachable by a screen reader');

    // A tap on the settings button under the splash only ends the splash.
    await tester.tapAt(tester.getCenter(find.byTooltip('Settings')));
    await tester.pumpAndSettle();
    expect(_splash, findsNothing);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.semantics.byPredicate((n) => n.tooltip == 'Settings'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('loaded just after the animation: fades out, still within 1.2 s', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
    await tester.pump();
    await _frames(tester, 1030);
    expect(_splash, findsOneWidget, reason: 'animation done, still loading');
    await tester.runAsync(state.start);
    await _frames(tester, 170);
    expect(_splash, findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('ends on its own after the animation, within 1.2 s', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true), splash: true, settle: false);
    await tester.pump();

    await _frames(tester, 950);
    expect(_splash, findsOneWidget, reason: 'a short wait, then the animation (about 0.8 s)');
    await _frames(tester, 80);
    expect(_symbol(tester).arc, 1);
    expect(_symbol(tester).dotScale, closeTo(1, 0.001), reason: 'the dot has settled');

    // Then the short fade into the app, done within 1.2 s.
    await _frames(tester, 170);
    expect(_splash, findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('holds no longer than 1.2 s while loading takes longer', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
    await tester.pump();

    await _frames(tester, 1000);
    expect(_splash, findsOneWidget);
    await _frames(tester, 210);
    expect(_splash, findsNothing, reason: 'gone after 1.2 s, fade included');
    // The loading screen underneath: the same still symbol.
    final still = tester.widget<SplashSymbol>(find.byType(SplashSymbol));
    expect((still.arc, still.dotScale), (1, 1));
  });

  test('a link or a notification at start: no splash, straight to it', () {
    expect(splashOnStart(), isTrue);
    expect(splashOnStart(initialLink: Uri.parse('https://buspilot.org/s/5f11dww')), isFalse);
    expect(splashOnStart(initialAlert: const PushAlert(kind: AlertKind.approaching)), isFalse);
  });

  testWidgets('a link that arrives during the splash ends it at once', (tester) async {
    await pumpApp(
      tester,
      api: FakeApi(joined: true),
      splash: true,
      settle: false,
      links: Stream.value(Uri.parse('https://buspilot.org/join/ABCD2345')),
    );
    await tester.pump();
    expect(_splash, findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(JoinScreen), findsOneWidget);
  });

  testWidgets('a notification that started the app ends the splash at once', (tester) async {
    final push = FakePush()..initial = const PushAlert(kind: AlertKind.approaching);
    await pumpApp(tester, api: FakeApi(joined: true), splash: true, settle: false, push: push);
    await tester.pump();
    expect(_splash, findsNothing);
  });

  for (final (name, features) in [
    ('Android animator scale off', const FakeAccessibilityFeatures(disableAnimations: true)),
    ('iOS Reduce Motion', const FakeAccessibilityFeatures(reduceMotion: true)),
  ]) {
    testWidgets('$name: the still logo, no animation, gone once loaded', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

      final state = await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
      await tester.pump();
      expect((_symbol(tester).arc, _symbol(tester).dotScale), (1, 1), reason: 'complete from the first frame');
      await tester.pump(const Duration(milliseconds: 300));
      expect((_symbol(tester).arc, _symbol(tester).dotScale), (1, 1));

      // Loaded: gone at once, no fade.
      await tester.runAsync(state.start);
      await tester.pump();
      await tester.pump();
      expect(_splash, findsNothing);
    });
  }
}
