import 'dart:async';

import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// A start with the answers of the last time on the phone shows them at
/// once; signing in and reading the server go on behind them
/// (rider-app#183).
void main() {
  setUpAll(initTimeZones);

  /// Starts [state] with sign-in held by [gate]; [whileHeld] runs once the
  /// start has gone as far as it can, then [beforeRelease], then the gate
  /// opens and the start finishes.
  Future<void> startHeld(
    WidgetTester tester,
    AppState state,
    Completer<void> gate, {
    required FutureOr<void> Function() whileHeld,
    void Function()? beforeRelease,
  }) async {
    var done = false;
    await tester.runAsync(() async {
      final started = state.start();
      unawaited(started.whenComplete(() => done = true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await whileHeld();
      beforeRelease?.call();
      gate.complete();
    });
    // Home is up meanwhile: frames go on while the start finishes.
    for (var i = 0; i < 100 && !done; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(done, isTrue, reason: 'the start finished');
    await tester.pumpAndSettle();
  }

  /// A phone that started once before: the cache is on it.
  Future<(AppState, FakeApi, Completer<void>)> cachedPhone(WidgetTester tester) async {
    final store = await freshStore();
    await pumpApp(tester, api: FakeApi(joined: true), store: store);
    final gate = Completer<void>();
    final api = FakeApi(joined: true)..signInGate = gate;
    final state = await pumpApp(tester, api: api, store: store, start: false, settle: false);
    return (state, api, gate);
  }

  testWidgets('a link that hangs: home from the cache while the start goes on', (tester) async {
    final (state, api, gate) = await cachedPhone(tester);
    await startHeld(
      tester,
      state,
      gate,
      whileHeld: () {
        expect(state.startup, StartupState.ready);
        expect(state.catalog.routes, isNotEmpty);
        expect(api.calls.where((c) => c.startsWith('signIn')), isEmpty, reason: 'still signing in');
      },
    );
    expect(api.calls, contains('signIn'));
    expect(state.startup, StartupState.ready);
    expect(state.offline, isFalse);
    expect(state.liveFresh, isTrue);
  });

  testWidgets('while the start reads behind the cache: times are not live', (tester) async {
    final (state, _, gate) = await cachedPhone(tester);
    await startHeld(
      tester,
      state,
      gate,
      whileHeld: () {
        expect(state.connecting, isTrue);
        expect(state.liveFresh, isFalse);
      },
    );
    expect(state.connecting, isFalse);
  });

  testWidgets('the hanging start fails at last: still home, marked offline', (tester) async {
    final (state, api, gate) = await cachedPhone(tester);
    await startHeld(
      tester,
      state,
      gate,
      whileHeld: () => expect(state.startup, StartupState.ready),
      beforeRelease: () => api.offline = true,
    );
    expect(state.startup, StartupState.ready);
    expect(state.offline, isTrue);
    expect(state.liveFresh, isFalse);
  });

  testWidgets('the build turns out to need an update meanwhile: the update screen', (tester) async {
    final (state, api, gate) = await cachedPhone(tester);
    await startHeld(
      tester,
      state,
      gate,
      whileHeld: () => expect(state.startup, StartupState.ready),
      beforeRelease: () => api.captchaRequired = true,
    );
    expect(state.startup, StartupState.updateRequired);
  });

  testWidgets('"delete my data" while the start still waits: the start does nothing more', (tester) async {
    final (state, api, gate) = await cachedPhone(tester);
    await startHeld(
      tester,
      state,
      gate,
      whileHeld: () async {
        expect(state.startup, StartupState.ready);
        await state.eraseMyData();
        state.showLanguageScreenAfterDelete();
      },
    );
    expect(state.startup, StartupState.chooseLanguage);
    expect(state.connecting, isFalse);
    // The sign-in already under way may finish; nothing after it runs.
    expect(api.calls, isNot(contains('touchDevice')));
    expect(state.store.readCache(), isNull);
  });

  testWidgets('no cache: the start waits for the first load', (tester) async {
    final gate = Completer<void>();
    final api = FakeApi(joined: true)..signInGate = gate;
    final state = await pumpApp(tester, api: api, start: false, settle: false);
    await startHeld(tester, state, gate, whileHeld: () => expect(state.startup, StartupState.loading));
    expect(state.startup, StartupState.ready);
  });
}
