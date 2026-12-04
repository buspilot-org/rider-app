// "Delete my data" goes back to the language screen (#57, #59).
import 'dart:async';

import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/privacy_screen.dart';
import 'package:buspilot_rider/src/ui/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// Pumps frame by frame until the [screen]'s page has finished sliding in
/// and takes taps (the navigator ignores taps until the frame after).
Future<void> _untilTakesTaps(WidgetTester tester, Type screen) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    final found = find.byType(screen).evaluate();
    if (found.isEmpty) continue;
    if (ModalRoute.of(found.first)?.animation?.status == AnimationStatus.completed) break;
  }
  await tester.pump();
}

void main() {
  setUpAll(initTimeZones);

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('delete as soon as the privacy page takes taps, with a snack bar up (${platform.name})', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final api = FakeApi(joined: true);
      await pumpApp(tester, api: api);
      // As right after following a stop: "Stop followed" is still up while
      // settings and the privacy page slide in.
      ScaffoldMessenger.of(tester.element(find.byTooltip('Settings')))
          .showSnackBar(const SnackBar(content: Text('Stop followed')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byTooltip('Settings'));
      // A page takes no taps while it slides in: tap on the first frame it
      // does (#57), first settings, then the privacy page (#103).
      await _untilTakesTaps(tester, SettingsScreen);
      await tester.tap(find.byKey(const ValueKey('privacy')));
      await _untilTakesTaps(tester, PrivacyScreen);
      // The row is below the text: to the end of the page at once.
      final list = tester.state<ScrollableState>(
        find.descendant(of: find.byType(PrivacyScreen), matching: find.byType(Scrollable)).first,
      );
      // A lazy list knows its full length only once the end is built: jump again.
      for (var i = 0; i < 3; i++) {
        list.position.jumpTo(list.position.maxScrollExtent);
        await tester.pump();
      }
      // The snack bar may cover the row's lower half: tap its upper part.
      final row = find.ancestor(of: find.text('Delete my data'), matching: find.byType(ListTile));
      await tester.tapAt(tester.getTopLeft(row) + const Offset(60, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Stop followed'), findsOneWidget, reason: 'still up when Delete is pressed');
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

    // Back pressed while the server deletes: the privacy page is gone
    // before the delete ends, and it still ends on the language screen.
    testWidgets('back pressed while deleting still ends on the language screen (${platform.name})', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final api = FakeApi(joined: true)..deleteGate = Completer<void>();
      await pumpApp(tester, api: api);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('privacy')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Delete my data'),
        200,
        scrollable: find.descendant(of: find.byType(PrivacyScreen), matching: find.byType(Scrollable)).first,
      );
      // Fully on screen: a scroll that only builds it can leave it under the edge.
      await tester.ensureVisible(find.text('Delete my data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete my data'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pump();
      // The server is still deleting: back, and back again.
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PrivacyScreen), findsNothing);
      expect(api.calls, isNot(contains('deleteMyDevice')));

      api.deleteGate!.complete();
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(api.calls, contains('deleteMyDevice'));
      expect(find.byKey(const Key('lang-en')), findsOneWidget);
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
      // Fully on screen: a scroll that only builds it can leave it under the edge.
      await tester.ensureVisible(find.text('Delete my data'));
      await tester.pumpAndSettle();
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
