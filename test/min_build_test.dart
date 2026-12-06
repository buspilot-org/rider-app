import 'dart:async';

import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/app_version.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// The server's minimum build (server#149): an older build says to update
/// before it signs in; a failed read never blocks (rider-app#97).
void main() {
  setUpAll(initTimeZones);

  Future<int?> build12() async => 12;

  testWidgets('below the minimum: the update screen, no sign-in', (tester) async {
    final api = FakeApi(joined: true)..minBuild = 13;
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(api.calls, contains('minBuild:android'));
    expect(api.calls.where((c) => c.startsWith('signIn')), isEmpty);
    expect(state.startup, StartupState.updateRequired);
    expect(find.text('Please update Buspilot'), findsOneWidget);
  });

  testWidgets('reads the row of the phone\'s platform', (tester) async {
    final api = FakeApi(joined: true)..minBuild = 13;
    final state = await pumpApp(tester, api: api, buildNumber: build12, platform: 'ios');
    expect(api.calls, contains('minBuild:ios'));
    expect(state.startup, StartupState.updateRequired);
  });

  testWidgets('at the minimum: starts as usual', (tester) async {
    final api = FakeApi(joined: true)..minBuild = 12;
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(api.calls.indexOf('minBuild:android'), lessThan(api.calls.indexOf('signIn')));
    expect(state.startup, StartupState.ready);
  });

  testWidgets('above the minimum: starts as usual', (tester) async {
    final api = FakeApi(joined: true)..minBuild = 0;
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(state.startup, StartupState.ready);
  });

  testWidgets('no row: starts as usual', (tester) async {
    final api = FakeApi(joined: true);
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(api.calls, contains('minBuild:android'));
    expect(state.startup, StartupState.ready);
  });

  testWidgets('the read fails (no table yet): starts as usual', (tester) async {
    final api = FakeApi(joined: true)..minBuildError = Exception('relation "app_version_policy" does not exist');
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(state.startup, StartupState.ready);
    expect(state.serverError, isFalse);
  });

  testWidgets('offline: the cache, not the update screen', (tester) async {
    final store = await freshStore();
    await pumpApp(tester, api: FakeApi(joined: true), store: store);
    final api = FakeApi(joined: true)
      ..minBuild = 13
      ..offline = true;
    final state = await pumpApp(tester, api: api, store: store, buildNumber: build12);
    expect(state.startup, StartupState.ready);
    expect(state.offline, isTrue);
  });

  testWidgets('no build number: no check', (tester) async {
    final api = FakeApi(joined: true)..minBuild = 13;
    final state = await pumpApp(tester, api: api, buildNumber: () async => null);
    expect(api.calls, isNot(contains('minBuild:android')));
    expect(state.startup, StartupState.ready);
  });

  testWidgets('a slow read does not hold up the start; its late answer still counts', (tester) async {
    final api = FakeApi(joined: true)
      ..minBuild = 13
      ..minBuildGate = Completer<void>();
    final state = await pumpApp(tester, api: api, buildNumber: build12, start: false, settle: false);
    // Fake time: the start waits [AppVersion.wait] at most.
    unawaited(state.start());
    await tester.pump();
    expect(api.calls, isNot(contains('signIn')));
    await tester.pump(AppVersion.wait);
    await tester.pumpAndSettle();
    expect(api.calls, contains('signIn'));
    expect(state.startup, StartupState.ready);

    api.minBuildGate!.complete();
    await tester.pumpAndSettle();
    expect(state.startup, StartupState.updateRequired);
    expect(find.text('Please update Buspilot'), findsOneWidget);
  });

  testWidgets('a late answer while the captcha shows: the update screen, no captcha', (tester) async {
    final api = FakeApi(joined: true)
      ..captchaRequired = true
      ..minBuild = 13
      ..minBuildGate = Completer<void>();
    final state = await pumpApp(tester, api: api, buildNumber: build12, captchaSiteKey: 'site-key', start: false, settle: false);
    // Fake time: the start gives up waiting for the answer and signs in.
    unawaited(state.start());
    await tester.pump();
    await tester.pump(AppVersion.wait + const Duration(milliseconds: 100));
    await tester.pump();
    expect(state.captcha.pending, isTrue);
    expect(find.byKey(const Key('captcha')), findsOneWidget);

    api.minBuildGate!.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(state.captcha.pending, isFalse);
    expect(state.startup, StartupState.updateRequired);
    expect(find.byKey(const Key('captcha')), findsNothing);
    expect(find.text('Please update Buspilot'), findsOneWidget);
  });

  testWidgets('offline at the first start, then Retry: reads again before signing in', (tester) async {
    final api = FakeApi(joined: true)
      ..minBuild = 13
      ..offline = true;
    final state = await pumpApp(tester, api: api, buildNumber: build12);
    expect(state.startup, StartupState.offlineNoData);

    api.offline = false;
    await tester.runAsync(state.retry);
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('minBuild')).length, 2);
    expect(api.calls.where((c) => c.startsWith('signIn')), isEmpty);
    expect(state.startup, StartupState.updateRequired);
  });

  testWidgets('first start: checked before the language screen', (tester) async {
    final api = FakeApi()..minBuild = 13;
    final state = await pumpApp(tester, api: api, buildNumber: build12, onboarded: false);
    expect(state.startup, StartupState.updateRequired);
    expect(api.calls.where((c) => c.startsWith('signIn')), isEmpty);
  });

  group('back in the foreground', () {
    testWidgets('checks again after a few hours, and shows the update screen', (tester) async {
      var now = mondayMorning;
      final api = FakeApi(joined: true)..minBuild = 12;
      final state = await pumpApp(tester, api: api, buildNumber: build12, clockSource: () => now);
      expect(state.startup, StartupState.ready);
      int reads() => api.calls.where((c) => c.startsWith('minBuild')).length;
      expect(reads(), 1);

      // Soon after: not again.
      api.minBuild = 13;
      now = now.add(const Duration(hours: 1));
      await tester.runAsync(state.resumed);
      await tester.pumpAndSettle();
      expect(reads(), 1);
      expect(state.startup, StartupState.ready);

      now = now.add(AppVersion.recheckEvery);
      await tester.runAsync(() async {
        await state.resumed();
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(reads(), 2);
      expect(state.startup, StartupState.updateRequired);
      expect(find.text('Please update Buspilot'), findsOneWidget);
    });

    testWidgets('a failed check changes nothing', (tester) async {
      var now = mondayMorning;
      final api = FakeApi(joined: true);
      final state = await pumpApp(tester, api: api, buildNumber: build12, clockSource: () => now);
      api.minBuildError = const OfflineException('fake offline');
      now = now.add(AppVersion.recheckEvery);
      await tester.runAsync(() async {
        await state.resumed();
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(state.startup, StartupState.ready);
      expect(find.byKey(const Key('update-app')), findsNothing);
    });
  });
}
