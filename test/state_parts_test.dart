// The parts AppState is made of (rider-app#130), on their own. The app's
// behaviour with them is covered by the screen and state tests.
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/app_version.dart';
import 'package:buspilot_rider/src/state/captcha_gate.dart';
import 'package:buspilot_rider/src/state/device_registration.dart';
import 'package:buspilot_rider/src/state/live_streams.dart';
import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:buspilot_rider/src/state/service_days.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_push.dart';
import 'fakes/harness.dart';

void main() {
  setUpAll(initTimeZones);

  group('CaptchaGate', () {
    test('a sign-in waits for the token; a new request ends the one before', () async {
      var changes = 0;
      final gate = CaptchaGate(() => changes++);
      expect(gate.pending, isFalse);

      final first = gate.token();
      expect(gate.pending, isTrue);
      expect(gate.attempt, 1);
      final second = gate.token();
      expect(await first, isNull);
      expect(gate.attempt, 2);

      gate.solved('tok');
      expect(await second, 'tok');
      expect(gate.pending, isFalse);
      // Each request, and the end of the last one; the first was replaced,
      // so its end changes nothing.
      expect(changes, 3);
    });

    test('failed gives the sign-in no token', () async {
      final gate = CaptchaGate(() {});
      final t = gate.token();
      gate.failed();
      expect(await t, isNull);
      // Nothing waiting: no error.
      gate.failed();
      gate.solved('late');
    });
  });

  group('AppVersion', () {
    AppVersion version(
      FakeApi api,
      LocalStore store, {
      required int build,
      required List<String> tooOld,
      DateTime Function()? clock,
      void Function()? onChanged,
    }) =>
        AppVersion(
          api: api,
          store: store,
          platform: 'android',
          clock: clock ?? DateTime.now,
          buildNumber: () async => build,
          onTooOld: tooOld.add,
          onChanged: onChanged ?? () {},
        );

    test('below the minimum: too old once, no notice', () async {
      final api = FakeApi()
        ..minBuild = 10
        ..latestBuild = 12;
      final tooOld = <String>[];
      final v = version(api, await freshStore(), build: 9, tooOld: tooOld);
      await v.check();
      expect(v.tooOld, isTrue);
      expect(v.answered, isTrue);
      expect(tooOld, ['build 9 is below the minimum 10']);
      expect(v.newerBuildInStore, isFalse);
      // Too old stays: no more reads.
      await v.check();
      expect(api.calls.where((c) => c.startsWith('minBuild')), hasLength(1));
    });

    test('a newer build in the store; reads again only after the recheck interval', () async {
      final api = FakeApi()..latestBuild = 12;
      var now = DateTime.utc(2026, 12, 6, 3);
      var changes = 0;
      final v = version(api, await freshStore(), build: 11, tooOld: [], clock: () => now, onChanged: () => changes++);
      await v.check();
      expect(v.newerBuildInStore, isTrue);
      expect(v.updateAvailable, isTrue);

      v.recheck();
      expect(api.calls.where((c) => c.startsWith('minBuild')), hasLength(1));
      now = now.add(AppVersion.recheckEvery);
      v.recheck();
      await v.pending;
      expect(api.calls.where((c) => c.startsWith('minBuild')), hasLength(2));

      final before = changes;
      await v.closeNotice();
      expect(changes, before + 1);
      expect(v.updateAvailable, isFalse);
      expect(v.newerBuildInStore, isTrue);
    });

    test('closing the notice before any answer changes nothing', () async {
      var changes = 0;
      final v = version(FakeApi(), await freshStore(), build: 11, tooOld: [], onChanged: () => changes++);
      await v.closeNotice();
      expect(changes, 0);
    });
  });

  group('DeviceRegistration', () {
    test('nothing before the rider opted in; stop is safe when not listening', () async {
      final api = FakeApi();
      final push = FakePush();
      final store = await freshStore();
      final reg = DeviceRegistration(push: push, api: api, store: store);
      reg.listen();
      expect(reg.listening, isFalse);
      await reg.stop();

      await store.setPushOptedIn();
      reg.listen();
      expect(reg.listening, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(api.pushToken, 'fid-123');
      await reg.stop();
      expect(reg.listening, isFalse);
    });
  });

  group('DeviceRegistration.touch', () {
    test('at most every 12 hours unless forced; a lost token registers again', () async {
      final api = FakeApi();
      final push = FakePush();
      final store = await freshStore();
      final reg = DeviceRegistration(push: push, api: api, store: store);
      final t0 = DateTime.utc(2026, 12, 6, 3);
      int touches() => api.calls.where((c) => c == 'touchDevice').length;

      await reg.touch(platform: 'android', language: 'ja', now: t0);
      expect(touches(), 1);
      expect(api.deviceLanguage, 'ja');
      await reg.touch(platform: 'android', language: 'ja', now: t0.add(const Duration(hours: 11)));
      expect(touches(), 1);
      await reg.touch(platform: 'android', language: 'en', now: t0.add(const Duration(hours: 1)), force: true);
      expect(touches(), 2);
      expect(api.deviceLanguage, 'en');

      // Listening, and the server has no token (FCM rejected it): again.
      await store.setPushOptedIn();
      reg.listen();
      await Future<void>.delayed(Duration.zero);
      final tokenCalls = push.tokenCalls;
      api.pushToken = null;
      await reg.touch(platform: 'android', language: 'en', now: t0, force: true);
      await Future<void>.delayed(Duration.zero);
      expect(push.tokenCalls, tokenCalls + 1);
      await reg.stop();
    });
  });

  group('LiveStreams.apply', () {
    test('lays views over known trips; an unknown trip asks for a refresh once', () {
      final streams = LiveStreams(engine: null, clock: DateTime.now, onData: (_) {}, onGone: (_) {});
      final now = DateTime.utc(2026, 12, 6, 3);
      final trips = [
        TripInstance({'id': 't1', 'service_date': '2026-12-06', 'status': 'active'}),
      ];
      final views = [
        {'id': 't1', 'status': 'active', 'tracked': true},
        {'id': 't2', 'status': 'active'},
      ];
      final (next, unknown) = streams.apply(views, trips, now);
      expect(unknown, isTrue);
      expect(next.single.id, 't1');
      expect(next.single.live?.tracked, isTrue);
      expect(streams.apply(views, trips, now).$2, isFalse, reason: 'asked once already');
      streams.clear();
      expect(streams.apply(views, trips, now).$2, isTrue, reason: 'forgotten after clear');
    });
  });

  group('LiveStreams', () {
    test('without an engine: no streams, every route and live trip is left to Supabase', () async {
      final streams = LiveStreams(engine: null, clock: DateTime.now, onData: (_) {}, onGone: (_) {});
      streams.watch(const LiveTarget.route('r1')).cancel();
      final rows = [
        {'id': 't1', 'status': 'active', 'kind': 'live', 'pattern_id': null},
        {'id': 't2', 'status': 'completed', 'kind': 'live', 'pattern_id': null},
      ];
      final round = await streams.ask(Catalog.empty(), rows);
      expect(round.views, isEmpty);
      expect(round.failedTrips, {'t1'});
      expect(streams.overlay(rows.first, round), same(rows.first));
    });
  });

  group('service days', () {
    test('the cache key hash is stable and tells texts apart', () {
      // FNV-1a's bits as a signed 64-bit hex string (the VM has no larger
      // int); only used as a key, so the sign does not matter.
      expect(fnv1a(''), '-340d631b7bdddcdb');
      expect(fnv1a('a'), fnv1a('a'));
      expect(fnv1a('a'), isNot(fnv1a('b')));
    });

    test('the range starts on the first of the month in Japan, 400 days long', () {
      // 2026-11-30 20:00 UTC is 1 December in Japan.
      final (from, to) = serviceDaysRange(DateTime.utc(2026, 11, 30, 20));
      expect(from, DateTime.utc(2026, 12));
      expect(to.difference(from).inDays, 399);
    });
  });
}
