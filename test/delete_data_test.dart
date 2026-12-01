// "Delete my data" goes back to the language screen (#57).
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
      await tester.scrollUntilVisible(find.text('Delete my data'), 200, scrollable: find.byType(Scrollable).last);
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
  }
}
