// Fewer device writes on start, and a cheaper position for nearby stops
// (rider-app#146): the 12-hour gate also on start, the push token only
// when it changed, the last known position first.
import 'package:buspilot_rider/src/platform/device_position.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/device_registration.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_push.dart';
import 'fakes/harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTimeZones);

  int count(FakeApi api, String prefix) => api.calls.where((c) => c.startsWith(prefix)).length;

  test('a second start within 12 hours writes neither the device nor the same token', () async {
    final api = FakeApi(joined: true);
    final push = FakePush();
    var now = mondayMorning;
    final store = await freshStore();
    await store.setPushOptedIn();
    AppState make() => AppState(api: api, store: store, push: push, clock: () => now, phoneLanguage: () => 'en');

    final first = make();
    await first.start();
    await Future<void>.delayed(Duration.zero);
    expect(count(api, 'touchDevice'), 1);
    expect(count(api, 'pushToken'), 1);
    first.dispose();

    now = now.add(const Duration(hours: 3));
    final second = make();
    await second.start();
    await Future<void>.delayed(Duration.zero);
    expect(count(api, 'touchDevice'), 1, reason: 'within 12 hours');
    expect(count(api, 'pushToken'), 1, reason: 'the server has this token');
    second.dispose();

    now = now.add(const Duration(hours: 10));
    final third = make();
    await third.start();
    await Future<void>.delayed(Duration.zero);
    expect(count(api, 'touchDevice'), 2, reason: 'after 12 hours');
    expect(count(api, 'pushToken'), 1, reason: 'the row still has the token');
    third.dispose();
  });

  test('a new session at start updates the row before the 12 hours, and sends the token again', () async {
    final api = FakeApi(joined: true);
    var now = mondayMorning;
    final store = await freshStore();
    await store.setPushOptedIn();
    AppState make() => AppState(api: api, store: store, push: FakePush(), clock: () => now, phoneLanguage: () => 'en');
    final first = make();
    await first.start();
    await Future<void>.delayed(Duration.zero);
    first.dispose();

    // The session was lost: a new anonymous user, a new row without token.
    api.userId = 'user-2';
    api.pushToken = null;
    now = now.add(const Duration(hours: 1));
    final second = make();
    await second.start();
    await Future<void>.delayed(Duration.zero);
    expect(count(api, 'touchDevice'), 2);
    expect(count(api, 'pushToken'), 2);
    expect(api.pushToken, 'fid-123');
    second.dispose();
  });

  test('an install from before this change (no user or language stored) updates the row once', () async {
    final api = FakeApi();
    final store = await freshStore();
    final t0 = DateTime.utc(2026, 12, 16, 3);
    await store.setDeviceTouchedAt(t0);
    final reg = DeviceRegistration(push: FakePush(), api: api, store: store);
    await reg.touch(platform: 'android', language: 'en', now: t0.add(const Duration(hours: 1)), user: 'user-1');
    await reg.touch(platform: 'android', language: 'en', now: t0.add(const Duration(hours: 2)), user: 'user-1');
    expect(count(api, 'touchDevice'), 1);
  });

  group('DeviceRegistration', () {
    final t0 = DateTime.utc(2026, 12, 16, 3);

    test('a new session or another language updates the row before the 12 hours', () async {
      final api = FakeApi();
      final store = await freshStore();
      final reg = DeviceRegistration(push: FakePush(), api: api, store: store);
      await reg.touch(platform: 'android', language: 'en', now: t0, user: 'user-1');
      await reg.touch(platform: 'android', language: 'en', now: t0.add(const Duration(hours: 1)), user: 'user-1');
      expect(count(api, 'touchDevice'), 1);
      await reg.touch(platform: 'android', language: 'en', now: t0.add(const Duration(hours: 2)), user: 'user-2');
      expect(count(api, 'touchDevice'), 2);
      // The phone's language changed (the app follows it).
      await reg.touch(platform: 'android', language: 'ja', now: t0.add(const Duration(hours: 3)), user: 'user-2');
      expect(count(api, 'touchDevice'), 3);
      expect(api.deviceLanguage, 'ja');
      // A later touch without a user (on resume) keeps the session's.
      await reg.touch(platform: 'android', language: 'ja', now: t0.add(const Duration(hours: 4)));
      expect(count(api, 'touchDevice'), 3);
    });

    test('the same token is not sent again; a new one is; a row without a token gets it again', () async {
      final api = FakeApi();
      final push = FakePush();
      final store = await freshStore();
      await store.setPushOptedIn();
      final reg = DeviceRegistration(push: push, api: api, store: store);
      reg.listen();
      await Future<void>.delayed(Duration.zero);
      expect(api.calls.where((c) => c.startsWith('pushToken')), ['pushToken:fid-123']);
      await reg.register();
      expect(count(api, 'pushToken'), 1);

      push.refresh('fid-123');
      await Future<void>.delayed(Duration.zero);
      expect(count(api, 'pushToken'), 1, reason: 'FCM told the same token');
      push.refresh('fid-456');
      await Future<void>.delayed(Duration.zero);
      expect(api.pushToken, 'fid-456');
      expect(store.pushTokenSent, 'fid-456');

      // The engine cleared the token (FCM rejected it).
      api.pushToken = null;
      await reg.touch(platform: 'android', language: 'en', now: t0, force: true);
      await Future<void>.delayed(Duration.zero);
      expect(api.pushToken, 'fid-123');
      await reg.stop();
    });

    test('a token no row took is not recorded as sent', () async {
      final api = FakeApi()..deviceRow = false;
      final store = await freshStore();
      await store.setPushOptedIn();
      final reg = DeviceRegistration(push: FakePush(), api: api, store: store);
      await reg.register();
      expect(store.pushTokenSent, isNull);
      api.deviceRow = true;
      await reg.register();
      expect(api.pushToken, 'fid-123');
      expect(store.pushTokenSent, 'fid-123');
    });

    test('a token that failed to reach the server is sent again', () async {
      final api = FakeApi()..pushTokenError = Exception('offline');
      final store = await freshStore();
      await store.setPushOptedIn();
      final reg = DeviceRegistration(push: FakePush(), api: api, store: store);
      await reg.register();
      expect(store.pushTokenSent, isNull);
      api.pushTokenError = null;
      await reg.register();
      expect(api.pushToken, 'fid-123');
      expect(store.pushTokenSent, 'fid-123');
    });
  });

  group('nearby position', () {
    final now = DateTime.utc(2026, 12, 16, 3);
    test('the last known position is used when recent and close enough', () {
      expect(DevicePositionSource.usable(now.subtract(const Duration(seconds: 30)), 50, now), isTrue);
      expect(DevicePositionSource.usable(now.subtract(DevicePositionSource.maxAge), 200, now), isTrue);
      expect(DevicePositionSource.usable(now.subtract(const Duration(minutes: 3)), 50, now), isFalse, reason: 'too old');
      expect(DevicePositionSource.usable(now.subtract(const Duration(seconds: 30)), 500, now), isFalse, reason: 'too far off');
      expect(DevicePositionSource.usable(now.add(const Duration(minutes: 1)), 50, now), isFalse, reason: 'from the future');
      expect(DevicePositionSource.usable(now, 0, now), isFalse, reason: 'no accuracy known');
    });
  });
}
