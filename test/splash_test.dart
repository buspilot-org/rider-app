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

  testWidgets('a fast load: the first cycle, then the fade, gone within 1.2 s', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true), splash: true, settle: false);
    await tester.pump();

    await _frames(tester, 950);
    expect(_splash, findsOneWidget, reason: 'a short wait, then drawing in (about 1 s)');
    await _frames(tester, 48);
    expect(_symbol(tester).arc, 1);
    expect(_symbol(tester).dotScale, closeTo(1, 0.01), reason: 'the dot has settled');

    // Then the short fade into the app.
    await _frames(tester, 180);
    expect(_splash, findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('loops while loading, with the name under the symbol and no spinner', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
    await tester.pump();
    expect(find.descendant(of: _splash, matching: find.text('Buspilot')), findsOneWidget);
    expect(find.descendant(of: _splash, matching: find.text('バスパイロット')), findsOneWidget);
    final name = tester.element(find.descendant(of: _splash, matching: find.text('Buspilot')));
    expect(DefaultTextStyle.of(name).style.decoration, TextDecoration.none, reason: 'above the Material: no yellow underline');

    // Several cycles: the arc clears and draws in again, the splash stays.
    var cleared = false;
    var redrawn = false;
    for (var t = 0; t < 4000; t += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      final s = _symbol(tester);
      if (s.tail > 0.5) cleared = true;
      if (cleared && s.tail == 0 && s.arc > 0 && s.arc < 1) redrawn = true;
      expect(find.byType(CircularProgressIndicator), findsNothing);
    }
    expect((cleared, redrawn), (true, true));
    expect(_splash, findsOneWidget, reason: 'no cap: it stays until loaded');
    final note = find.descendant(of: _splash, matching: find.byKey(const Key('splash-loading')));
    expect(
      tester.widget<AnimatedOpacity>(find.ancestor(of: note, matching: find.byType(AnimatedOpacity)).first).opacity,
      0,
      reason: 'the moving symbol says it: no loading line',
    );

    await tester.runAsync(state.start);
    // At most one drawing-in, then the fade.
    await _frames(tester, splashDraw.inMilliseconds + splashFade.inMilliseconds + 64);
    expect(_splash, findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('loaded while the arc draws in: ends once the dot has settled', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
    await tester.pump();
    // Into the second cycle's drawing-in.
    await _frames(tester, splashStartDelay.inMilliseconds + splashCycle.inMilliseconds + 200);
    expect(_symbol(tester).arc, inExclusiveRange(0, 1));

    await tester.runAsync(state.start);
    await tester.pump();
    var settledBeforeFade = false;
    for (var frame = 0; _splash.evaluate().isNotEmpty; frame++) {
      expect(frame, lessThan(100), reason: 'gone within about 1.6 s of being ready');
      final s = _symbol(tester);
      final fading =
          tester.widget<AnimatedOpacity>(find.descendant(of: _splash, matching: find.byType(AnimatedOpacity)).first).opacity == 0;
      if (fading && s.arc == 1 && s.tail == 0) settledBeforeFade = true;
      expect(fading && s.arc < 1, isFalse, reason: 'no fade while the arc still draws in');
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(settledBeforeFade, isTrue);
  });

  testWidgets('loaded during the hold: fades out at once', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
    await tester.pump();
    await _frames(tester, splashStartDelay.inMilliseconds + splashDraw.inMilliseconds + 150);
    expect((_symbol(tester).arc, _symbol(tester).tail), (1, 0), reason: 'holding');

    await tester.runAsync(state.start);
    await _frames(tester, splashFade.inMilliseconds + 48);
    expect(_splash, findsNothing);
  });

  testWidgets('loaded while the arc clears: fades out at once', (tester) async {
    final state = await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
    await tester.pump();
    await _frames(tester, splashStartDelay.inMilliseconds + (splashDraw + splashHold).inMilliseconds + 150);
    expect(_symbol(tester).tail, greaterThan(0), reason: 'clearing');

    await tester.runAsync(state.start);
    await _frames(tester, splashFade.inMilliseconds + 48);
    expect(_splash, findsNothing);
  });

  testWidgets('a tap while loading: the loading screen goes on at the same point', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
    await tester.pump();
    await _frames(tester, 600);
    final before = _symbol(tester);

    await tester.tapAt(const Offset(20, 580));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_splash, findsNothing);
    final loading = find.byType(SplashLoading);
    expect(loading, findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.descendant(of: loading, matching: find.text('Buspilot')), findsOneWidget);
    final after = tester.widget<SplashSymbol>(find.descendant(of: loading, matching: find.byType(SplashSymbol)));
    expect(after.arc, closeTo(before.arc, 0.1), reason: 'no jump');
    expect(after.arc, greaterThan(before.arc), reason: 'still moving');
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
    testWidgets('$name: the still lockup, a calm line after a second, gone once loaded', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

      final state = await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
      await tester.pump();
      expect((_symbol(tester).arc, _symbol(tester).tail, _symbol(tester).dotScale), (1, 0, 1), reason: 'complete from the first frame');
      expect(find.descendant(of: _splash, matching: find.text('Buspilot')), findsOneWidget);
      final note = find.descendant(of: _splash, matching: find.byKey(const Key('splash-loading')));
      double noteOpacity() => tester.widget<AnimatedOpacity>(find.ancestor(of: note, matching: find.byType(AnimatedOpacity)).first).opacity;
      await tester.pump(const Duration(milliseconds: 900));
      expect((_symbol(tester).arc, _symbol(tester).tail, _symbol(tester).dotScale), (1, 0, 1));
      expect(noteOpacity(), 0, reason: 'no line in the first second');
      await tester.pump(const Duration(milliseconds: 200));
      expect(noteOpacity(), 1);
      expect(find.text('Loading…'), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.hasRunningAnimations, isTrue, reason: 'only the line fading in');
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.hasRunningAnimations, isFalse, reason: 'nothing moves');

      // Loaded: gone at once, no fade.
      await tester.runAsync(state.start);
      await tester.pump();
      await tester.pump();
      expect(_splash, findsNothing);
    });
  }

  testWidgets('reduce motion, a fast load: no loading line at any point', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(reduceMotion: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final state = await pumpApp(tester, api: FakeApi(joined: true), splash: true, start: false, settle: false);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(state.start);
    await tester.pump();
    await tester.pump();
    expect(_splash, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Loading…'), findsNothing);
  });

  testWidgets('the loading screen follows the motion setting switched while it shows', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester, api: FakeApi(joined: true), start: false, settle: false);
    await tester.pump();
    final loading = find.byType(SplashLoading);
    expect(loading, findsOneWidget, reason: 'no splash: the loading screen alone');
    SplashSymbol symbol() => tester.widget(find.descendant(of: loading, matching: find.byType(SplashSymbol)));
    final note = find.descendant(of: loading, matching: find.byKey(const Key('splash-loading')));
    double noteOpacity() => tester.widget<AnimatedOpacity>(find.ancestor(of: note, matching: find.byType(AnimatedOpacity)).first).opacity;
    expect((symbol().arc, symbol().tail, symbol().dotScale), (1, 0, 1));

    // Motion on within the first second: the loop, and no line later.
    await tester.pump(const Duration(milliseconds: 500));
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    await _frames(tester, 1500);
    expect(noteOpacity(), 0, reason: 'the moving symbol says it');
    expect(find.byType(SplashLoading), findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue);

    // Off again: still, and the line a second later.
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(reduceMotion: true);
    await tester.pump();
    expect((symbol().arc, symbol().tail, symbol().dotScale), (1, 0, 1));
    await tester.pump(const Duration(milliseconds: 900));
    expect(noteOpacity(), 0);
    await tester.pump(const Duration(milliseconds: 200));
    expect(noteOpacity(), 1);
  });

  test('a loop cycle: draws in, holds, clears from the tail, starts again', () {
    final cycle = splashCycle.inMicroseconds;
    double at(Duration d) => d.inMicroseconds / cycle;
    final start = SplashSymbol.loopAt(0);
    expect((start.arc, start.tail, start.dotScale), (0, 0, 0), reason: 'the empty ring, like the launch screen');
    final settled = SplashSymbol.loopAt(at(splashDraw));
    expect((settled.arc, settled.tail, settled.dotScale), (1, 0, 1));
    final clearing = SplashSymbol.loopAt(at(splashDraw + splashHold) + 0.5 * at(splashClear));
    expect(clearing.tail, inExclusiveRange(0, 1));
    final end = SplashSymbol.loopAt(0.9999);
    expect(end.tail, closeTo(1, 0.01));
    expect(end.dotScale, closeTo(0, 0.01), reason: 'the dot has left');
  });
}
