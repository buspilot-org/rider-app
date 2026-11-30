// Screen colours: Auto / Light / Dark (rider-app#37).
import 'dart:math' as math;

import 'package:buspilot_rider/src/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

Color _background(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).first)).scaffoldBackgroundColor;

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Settings'));
  await tester.pumpAndSettle();
}

double _luminance(Color c) {
  double channel(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  setUpAll(initTimeZones);

  testWidgets('Auto by default: follows the phone', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final state = await pumpApp(tester, api: FakeApi(joined: true));

    expect(state.themeMode, ThemeMode.system);
    expect(_background(tester), BuspilotColors.dark.background);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(_background(tester), BuspilotColors.light.background);
  });

  testWidgets('settings: choose Dark, Light, then Auto again', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final state = await pumpApp(tester, api: FakeApi(joined: true));
    await _openSettings(tester);

    expect(find.text('Screen colours'), findsOneWidget);
    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);

    await tester.tap(find.byKey(const Key('theme-dark')));
    await tester.pumpAndSettle();
    expect(state.store.theme, 'dark');
    expect(_background(tester), BuspilotColors.dark.background);

    await tester.tap(find.byKey(const Key('theme-light')));
    await tester.pumpAndSettle();
    expect(state.store.theme, 'light');
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(_background(tester), BuspilotColors.light.background, reason: 'Light stays light on a dark phone');

    await tester.tap(find.byKey(const Key('theme-system')));
    await tester.pumpAndSettle();
    expect(state.store.theme, isNull, reason: 'Auto stores nothing');
    expect(_background(tester), BuspilotColors.dark.background);
  });

  testWidgets('the choice is remembered on this phone', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final store = await freshStore();
    await store.setTheme('dark');
    final api = FakeApi(joined: true);
    final state = await pumpApp(tester, api: api, store: store);

    expect(state.themeMode, ThemeMode.dark);
    expect(_background(tester), BuspilotColors.dark.background);
    // Nothing about the theme goes to the server.
    expect(api.calls.where((c) => c.toLowerCase().contains('theme')), isEmpty);
  });

  testWidgets('Japanese labels', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true), language: 'ja', phoneLanguage: 'ja');
    await tester.tap(find.byTooltip('設定'));
    await tester.pumpAndSettle();
    for (final label in ['画面の色', '自動', 'ライト', 'ダーク']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('an unknown stored value counts as Auto', (tester) async {
    final store = await freshStore();
    await store.setTheme('sepia');
    final state = await pumpApp(tester, api: FakeApi(joined: true), store: store);
    expect(state.themeMode, ThemeMode.system);
  });

  group('status colours are readable in both themes (WCAG AA, 4.5:1)', () {
    for (final (name, c) in [('light', BuspilotColors.light), ('dark', BuspilotColors.dark)]) {
      test(name, () {
        final pairs = {
          'text on background': (c.text, c.background),
          'muted text on background': (c.textMuted, c.background),
          'primary on surface': (c.primary, c.surface),
          'on primary': (c.onPrimary, c.primary),
          'on accent (arriving fill)': (c.onAccent, c.accent),
          for (final (s, text, tint, fill) in [
            ('on time', c.onTimeText, c.onTimeTint, c.onTime),
            ('delayed', c.delayedText, c.delayedTint, c.delayed),
            ('arriving', c.arrivingText, c.arrivingTint, c.arriving),
            ('unknown', c.unknownText, c.unknownTint, c.unknown),
            ('error', c.errorText, c.errorTint, c.error),
          ]) ...{
            '$s text on its tint': (text, tint),
            '$s text on surface': (text, c.surface),
            // Yamabuki takes dark text (onAccent), not onStatus.
            if (s != 'arriving' || name == 'dark') 'on status on $s': (c.onStatus, fill),
          },
        };
        for (final MapEntry(key: what, value: (fg, bg)) in pairs.entries) {
          expect(_contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '$name: $what');
        }
      });
    }
  });
}
