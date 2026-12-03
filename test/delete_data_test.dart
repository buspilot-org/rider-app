// "Delete my data" goes back to the language screen (#57, #59).
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/privacy_screen.dart';
import 'package:buspilot_rider/src/ui/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

void main() {
  setUpAll(initTimeZones);

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('right after opening settings, with a snack bar up (${platform.name})', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api);
      // As right after following a stop: "Stop followed" is still up while
      // settings slides in.
      ScaffoldMessenger.of(tester.element(find.byTooltip('Settings')))
          .showSnackBar(const SnackBar(content: Text('Stop followed')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump(const Duration(milliseconds: 100));
      // "Delete my data" is on the privacy page (#103).
      // A page takes no taps while it slides in: wait for settings, and
      // then for the privacy page (the snack bar is still up).
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('privacy')), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.byKey(const ValueKey('privacy')));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Delete my data'),
        200,
        scrollable: find.descendant(of: find.byType(PrivacyScreen), matching: find.byType(Scrollable)).first,
      );
      await tester.tap(find.text('Delete my data'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      // Frame by frame, as on a phone. The snack bar was up on home and on
      // settings: home is replaced while settings goes back.
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(api.calls, contains('deleteMyDevice'));
      expect(find.byKey(const Key('lang-en')), findsOneWidget);
      // The old snack bar is not carried over to the language screen.
      expect(find.text('Stop followed'), findsNothing);
    });

    // Home is switched to the language screen only once settings has gone,
    // so no hero can be on both (#59). Here an alert that comes in while
    // settings goes back (a snack bar is a hero on both screens).
    testWidgets('the language screen comes only after settings has gone (${platform.name})', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final api = FakeApi(joined: true);
      final state = await pumpApp(tester, api: api);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final settings = ModalRoute.of(tester.element(find.byType(SettingsScreen)))!;
      final messenger = ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)));
      var shown = false;
      settings.animation!.addStatusListener((status) {
        if (status == AnimationStatus.reverse && !shown) {
          shown = true;
          messenger.showSnackBar(const SnackBar(content: Text('Bus is near')));
        }
      });
      AnimationStatus? atSwitch;
      void onState() {
        if (state.startup == StartupState.chooseLanguage) atSwitch ??= settings.animation!.status;
      }
      state.addListener(onState);
      addTearDown(() => state.removeListener(onState));

      // "Delete my data" is on the privacy page (#103), above settings.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('privacy')), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.byKey(const ValueKey('privacy')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Delete my data'),
        200,
        scrollable: find.descendant(of: find.byType(PrivacyScreen), matching: find.byType(Scrollable)).first,
      );
      await tester.tap(find.text('Delete my data'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(shown, isTrue);
      expect(atSwitch, AnimationStatus.dismissed);
      expect(find.byKey(const Key('lang-en')), findsOneWidget);
      // The alert from the way back is not carried over.
      expect(find.text('Bus is near'), findsNothing);
    });
  }
}
