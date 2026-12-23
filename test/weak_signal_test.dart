// Weak or no signal (rider-app#174): the phone's copy is written more often
// while a bus is on its way, alerts work again once the network is back, a
// tapped notification opens without waiting, and nothing that is only nice
// to have holds the start.
import 'dart:async';

import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/push/push_alert.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:buspilot_rider/src/state/state_cache.dart';
import 'package:buspilot_rider/src/ui/news_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_engine.dart';
import 'fakes/fake_push.dart';
import 'fakes/harness.dart';

/// The device update hangs (a weak link).
class _SlowTouchApi extends FakeApi {
  _SlowTouchApi() : super(joined: true);

  Completer<void>? touchGate;

  @override
  Future<bool> touchDevice({required String platform, required String language}) async {
    await touchGate?.future;
    return super.touchDevice(platform: platform, language: language);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTimeZones);

  int count(FakeApi api, String prefix) => api.calls.where((c) => c.startsWith(prefix)).length;
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  group('the copy on the phone', () {
    test('a bus on its way: a change is written after a minute, not five', () async {
      final file = MemoryCacheFile();
      await freshStore(); // The settings in memory.
      final s = await LocalStore.open(cacheFile: file);
      final t0 = mondayMorning;
      List<Json> trips(int v) => [
        {'id': 'ti-1', 'status': 'active', 'v': v},
      ];
      await s.writeCache(const {}, trips(1), t0, live: true);
      await s.writeCache(const {}, trips(2), t0.add(const Duration(seconds: 30)), live: true);
      expect(file.writes, 1);
      await s.writeCache(const {}, trips(3), t0.add(StateCache.liveWriteInterval), live: true);
      expect(file.writes, 2);
      // The same content is still not written again (rider-app#142).
      await s.writeCache(const {}, trips(3), t0.add(const Duration(minutes: 3)), live: true);
      expect(file.writes, 2);
      // No bus on its way: five minutes, as before.
      await s.writeCache(const {}, trips(4), t0.add(const Duration(minutes: 5)));
      expect(file.writes, 2);
    });

    test('what a stream told is in the copy too', () async {
      var now = mondayMorning;
      final trip = instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'planned');
      final api = FakeApi(joined: true, instances: [trip]);
      final store = await freshStore();
      final state = AppState(api: api, store: store, clock: () => now, phoneLanguage: () => 'en');
      await state.start();
      now = now.add(const Duration(minutes: 2));
      state.applyLive([tripView('ti-0730')]);
      await settle();
      final kept = store.readCache()!;
      expect(state.instances.single.status, TripStatus.active);
      expect(kept.instances.single, state.instances.single.json);
      expect(kept.fetchedAt, now);
      state.dispose();
    });
  });

  test('the last bus ended: written at once, so the copy does not say "on its way"', () async {
    var now = mondayMorning;
    final trip = instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'active');
    final file = MemoryCacheFile();
    await freshStore();
    final store = await LocalStore.open(cacheFile: file);
    final state = AppState(
      api: FakeApi(joined: true, instances: [trip]),
      store: store,
      clock: () => now,
      phoneLanguage: () => 'en',
    );
    await state.start();
    await settle();
    now = now.add(const Duration(minutes: 1));
    state.applyLive([tripView('ti-0730', states: {1: 'departed'})]);
    await settle();
    final writes = file.writes;
    now = now.add(const Duration(seconds: 30));
    state.applyLive([tripView('ti-0730', status: 'completed')]);
    await settle();
    expect(state.instances.single.status, isNot(TripStatus.active));
    expect(file.writes, writes + 1);
    state.dispose();
  });

  test('also a stream without any bus ends "offline"', () async {
    final now = mondayMorning;
    final api = FakeApi(joined: true);
    final state = AppState(api: api, store: await freshStore(), clock: () => now, phoneLanguage: () => 'en');
    await state.start();
    api.offline = true;
    await state.refresh();
    expect(state.offline, isTrue);
    api.offline = false;
    state.applyLive(const []);
    await settle();
    expect(state.offline, isFalse);
    state.dispose();
  });

  test('a stream that is back first ends "offline" with one read', () async {
    var now = mondayMorning;
    final trip = instance(id: 'ti-0730', tripId: trip0730, serviceDate: '2026-11-23', status: 'planned');
    final api = FakeApi(joined: true, instances: [trip]);
    final state = AppState(api: api, store: await freshStore(), clock: () => now, phoneLanguage: () => 'en');
    await state.start();
    api.offline = true;
    await state.refresh();
    expect(state.offline, isTrue);
    api.offline = false;
    now = now.add(const Duration(minutes: 1));
    state.applyLive([
      {'tripInstanceId': 'ti-0730', 'status': 'active', 'stops': const <Json>[], 'generatedAt': now.toIso8601String()},
    ]);
    await settle();
    expect(state.offline, isFalse);
    state.dispose();
  });

  group('alerts after a start without network', () {
    test('the token is sent once a refresh works, not only at the next start', () async {
      final api = FakeApi(joined: true);
      final push = FakePush();
      final store = await freshStore();
      AppState make() => AppState(api: api, store: store, push: push, clock: () => mondayMorning, phoneLanguage: () => 'en');
      final first = make();
      await first.start();
      first.dispose();

      await store.setPushOptedIn();
      api.offline = true;
      final state = make();
      await state.start();
      await settle();
      expect(state.offline, isTrue);
      expect(count(api, 'pushToken'), 0);

      api.offline = false;
      await state.refresh();
      await settle();
      expect(api.pushToken, 'fid-123');
      expect(store.pushTokenSent, 'fid-123');

      // Every later refresh leaves it alone.
      final asked = push.tokenCalls;
      await state.refresh();
      await settle();
      expect(push.tokenCalls, asked);
      state.dispose();
    });

    test('a newer token that did not reach the server is sent when the network is back', () async {
      final api = FakeApi(joined: true);
      final push = FakePush();
      final store = await freshStore();
      await store.setPushOptedIn();
      final state = AppState(api: api, store: store, push: push, clock: () => mondayMorning, phoneLanguage: () => 'en');
      await state.start();
      await settle();
      expect(store.pushTokenSent, 'fid-123');

      api
        ..offline = true
        ..pushTokenError = const OfflineException('no signal');
      push.refresh('fid-456');
      await state.refresh();
      await settle();
      expect(state.offline, isTrue);

      api
        ..offline = false
        ..pushTokenError = null;
      await state.refresh();
      await settle();
      expect(api.pushToken, 'fid-456');
      expect(store.pushTokenSent, 'fid-456');
      state.dispose();
    });

    test('only the token failed, no refresh did: sent with the next one that works', () async {
      final api = FakeApi(joined: true)..pushTokenError = const OfflineException('timeout');
      final store = await freshStore();
      await store.setPushOptedIn();
      final state = AppState(
        api: api,
        store: store,
        push: FakePush(),
        clock: () => mondayMorning,
        phoneLanguage: () => 'en',
      );
      await state.start();
      await settle();
      expect(state.offline, isFalse);
      expect(api.pushToken, isNull);
      api.pushTokenError = null;
      await state.refresh();
      await settle();
      expect(api.pushToken, 'fid-123');
      state.dispose();
    });
  });

  test('the device update does not hold the start of a phone the server knows', () async {
    final api = _SlowTouchApi();
    var now = mondayMorning;
    final store = await freshStore();
    AppState make() => AppState(api: api, store: store, clock: () => now, phoneLanguage: () => 'en');
    final first = make();
    await first.start();
    first.dispose();

    now = now.add(const Duration(hours: 13));
    api.touchGate = Completer<void>();
    final state = make();
    await state.start().timeout(const Duration(seconds: 2));
    expect(state.liveFresh, isTrue);
    expect(count(api, 'touchDevice'), 1, reason: 'still on its way');

    // "Delete my data" waits for it: it must not bring the row back.
    var erased = false;
    final erasing = state.eraseMyData().whenComplete(() => erased = true);
    await settle();
    expect(erased, isFalse);
    api.touchGate!.complete();
    await erasing;
    expect(api.calls.lastIndexOf('touchDevice'), lessThan(api.calls.lastIndexWhere((c) => c.startsWith('delete'))));
    state.dispose();
  });

  testWidgets('a tapped news notification opens at once and shows the post when it comes', (tester) async {
    final api = FakeApi(joined: true);
    final push = FakePush();
    await pumpApp(tester, api: api, push: push);
    final gate = api.catalogGate = Completer<void>();
    api.posts = [
      {
        'id': 'p2',
        'operator_id': opId,
        'route_id': null,
        'category': 'general',
        'title': {'en': 'No bus on Friday', 'ja': '金曜日は運休です'},
        'body': {'en': 'Sports day.', 'ja': '運動会のため。'},
        'published_at': '2026-11-22T22:39:00Z',
      },
    ];
    push.opened.add(const PushAlert(kind: AlertKind.news, postId: 'p2', operatorId: opId));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(NewsScreen), findsOneWidget, reason: 'the refresh still waits');
    expect(find.text('No bus on Friday'), findsNothing);
    final state = AppScope.read(tester.element(find.byType(NewsScreen)));
    expect(state.store.newsReadAt, isNull, reason: 'the post was not shown yet');

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('No bus on Friday'), findsOneWidget);
    expect(state.news.unreadPosts, 0);
  });

  testWidgets('a tapped post that was withdrawn: the others count as read once the refresh is through', (tester) async {
    final api = FakeApi(joined: true);
    final push = FakePush();
    var now = mondayMorning;
    await pumpApp(tester, api: api, push: push, clockSource: () => now);
    final gate = api.catalogGate = Completer<void>();
    now = now.add(const Duration(seconds: 5));
    push.opened.add(const PushAlert(kind: AlertKind.news, postId: 'gone', operatorId: opId));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final state = AppScope.read(tester.element(find.byType(NewsScreen)));
    expect(state.store.newsReadAt, isNull);
    // A follow that waited was sent meanwhile: everything is read again.
    unawaited(state.reload());
    state.followsChanged();
    await tester.pump();
    expect(state.store.newsReadAt, isNull, reason: 'the refresh is not through');
    gate.complete();
    await tester.pumpAndSettle();
    expect(state.store.newsReadAt, isNotNull);
  });

  testWidgets('home says how old the times on a card are when they are not live', (tester) async {
    DateTime kobe(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);
    final api = FakeApi(
      joined: true,
      instances: [
        instance(
          id: 'ti-0730',
          tripId: trip0730,
          serviceDate: '2026-11-23',
          status: 'active',
          events: [event(1, 'departed', departed: kobe(7, 31)), event(4, 'upcoming', eta: kobe(7, 46))],
        ),
      ],
    );
    api.subscriptions.add(demoFollow(4));
    final state = await pumpApp(tester, api: api);
    final onCard = find.textContaining(RegExp(r'^As of .* · '));
    expect(onCard, findsNothing);
    api.offline = true;
    await tester.runAsync(state.refresh);
    await tester.pumpAndSettle();
    expect(onCard, findsOneWidget);
  });
}
