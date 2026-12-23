import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException;

import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/supabase_api.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/follow_queue.dart';
import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException, PostgrestException;

import 'fakes/fake_areas.dart';
import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// Holds the second half of a catalog load.
class _SlowTrips extends FakeApi {
  _SlowTrips() : super(joined: true);
  Completer<void>? tripsGate;
  bool held = false;

  /// Holds the unfollow on its way.
  Completer<void>? unfollowGate;
  @override
  Future<void> deleteSubscription(String id) async {
    await unfollowGate?.future;
    return super.deleteSubscription(id);
  }

  @override
  Future<List<Json>> fetchLiveTrips({required List<String> operatorIds, required List<String> serviceDates}) async {
    if (tripsGate case final gate?) {
      held = true;
      await gate.future;
    }
    return super.fetchLiveTrips(operatorIds: operatorIds, serviceDates: serviceDates);
  }
}

void main() {
  setUpAll(initTimeZones);

  Subscription nishicho({List<String> routes = const []}) => Subscription(
    operatorId: toyamaOp,
    stopId: toyamaRef('stop-nishicho'),
    routeIds: [for (final r in routes) toyamaRef(r)],
  );

  Future<AppState> started(FakeApi api, {LocalStore? store}) async {
    final areas = fakeAreas(FakeAreaSource());
    final state = AppState(
      api: api,
      store: store ?? await freshStore(),
      areas: areas,
      clock: () => mondayMorning,
      phoneLanguage: () => 'en',
    );
    addTearDown(state.dispose);
    await areas.start();
    await state.start();
    return state;
  }

  Future<void> idle() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('new ids are random UUIDs', () {
    final ids = {for (var i = 0; i < 50; i++) newFollowId()};
    expect(ids, hasLength(50));
    expect(
      ids,
      everyElement(matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'))),
    );
  });

  test('without signal: shown at once with its buses, sent later, once', () async {
    final api = FakeApi();
    final state = await started(api);
    final before = api.subscriptions.length;
    api.offline = true;
    expect(await state.follows.save(nishicho()), isTrue);
    final follow = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    expect(state.catalog.routesAt(follow.stopId!), isNotEmpty);
    expect(state.follows.queue.stateOf(follow.id), (waiting: true, isNew: true));
    expect(state.areas.followedKey, 'jp-16@v1', reason: 'its prefecture stays on the phone');
    expect(api.subscriptions, hasLength(before));

    api.offline = false;
    await state.poll();
    await idle();
    expect(api.subscriptions, hasLength(before + 1));
    expect(api.subscriptions.last['id'], follow.id);
    expect(state.follows.queue.isEmpty, isTrue);
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')).single.id, follow.id);
  });

  test('the answer is lost: sent again, still one follow', () async {
    final api = FakeApi();
    final state = await started(api);
    api.loseAnswer = true;
    await state.follows.save(nishicho());
    expect(state.follows.queue.hasWaiting, isTrue);
    await state.poll();
    await idle();
    expect(api.subscriptions.where((s) => s['stop_ref'] == toyamaRef('stop-nishicho')), hasLength(1));
    expect(state.follows.queue.isEmpty, isTrue);
  });

  test('the app is closed before the signal is back: kept, and sent at the next start', () async {
    final api = FakeApi();
    final store = await freshStore();
    final state = await started(api, store: store);
    api.offline = true;
    await state.follows.save(nishicho());
    await idle();
    expect(jsonDecode(store.followQueue!) as List, hasLength(1));

    final again = await started(api, store: store);
    expect(again.catalog.followsAt(toyamaRef('stop-nishicho')), hasLength(1));
    api.offline = false;
    await again.poll();
    await idle();
    expect(api.subscriptions.where((s) => s['stop_ref'] == toyamaRef('stop-nishicho')), hasLength(1));
    expect(store.followQueue, isNull);
  });

  test('other routes: the new follow takes the place of the old in one step', () async {
    final api = FakeApi();
    final state = await started(api);
    await state.follows.save(nishicho());
    await idle();
    final old = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    await state.follows.save(old.copyWith(routeIds: [toyamaRef('route-west')]));
    await idle();
    final now = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    expect(now.id, isNot(old.id));
    expect(now.routeIds, [toyamaRef('route-west')]);
    expect(api.subscriptions.where((s) => s['id'] == old.id), isEmpty);
  });

  test('followed and unfollowed without signal: nothing is sent', () async {
    final api = FakeApi();
    final state = await started(api);
    api.offline = true;
    // Not even tried: the queue is asked directly.
    unawaited(state.follows.queue.create(nishicho().copyWith(id: newFollowId())));
    final follow = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    unawaited(state.follows.queue.remove(follow.id!));
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')), isEmpty);
    expect(state.follows.queue.hasWaiting, isFalse);
    api.offline = false;
    await state.poll();
    await idle();
    expect(api.calls.where((c) => c.startsWith('saveSubscription')), isEmpty);
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')), isEmpty);
  });

  test('unfollowed after a lost answer: gone on the server too', () async {
    final api = FakeApi();
    final state = await started(api);
    api.loseAnswer = true;
    await state.follows.save(nishicho());
    api.offline = true;
    await state.follows.unfollow(state.catalog.followsAt(toyamaRef('stop-nishicho')).single);
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')), isEmpty);
    api.offline = false;
    await state.poll();
    await idle();
    expect(api.subscriptions.where((s) => s['stop_ref'] == toyamaRef('stop-nishicho')), isEmpty);
  });

  test('refused while the screen waits: the error comes, and the follow goes', () async {
    final api = FakeApi();
    final state = await started(api);
    api.saveError = StateError('no');
    await expectLater(state.follows.save(nishicho()), throwsStateError);
    await idle();
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')), isEmpty);
    expect(state.follows.refused, isFalse);
  });

  test('refused later: home is told, and the other changes go on', () async {
    final api = FakeApi();
    final state = await started(api);
    api.offline = true;
    await state.follows.save(nishicho());
    api
      ..offline = false
      ..saveError = StateError('no');
    await state.poll();
    await idle();
    expect(state.follows.refused, isTrue);
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')), isEmpty);
    expect(state.follows.queue.isEmpty, isTrue);
  });

  test('the server is busy: kept for the next try, given up after some', () async {
    final api = FakeApi();
    final state = await started(api);
    final busy = StateError('503');
    api
      ..passingErrors.add(busy)
      ..saveError = busy;
    await state.follows.save(nishicho());
    expect(state.follows.queue.hasWaiting, isTrue);
    for (var i = 0; i < FollowQueue.maxFailures; i++) {
      await state.poll();
      await idle();
    }
    expect(state.follows.queue.hasWaiting, isFalse);
    expect(state.follows.refused, isTrue);
  });

  test('a load that began before the change was sent does not hide it', () async {
    final api = FakeApi();
    final state = await started(api);
    final gate = api.catalogGate = Completer<void>();
    final load = state.refresh();
    await idle();
    unawaited(state.follows.save(nishicho()));
    await idle();
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')), hasLength(1));
    gate.complete();
    api.catalogGate = null;
    await load;
    await idle();
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')), hasLength(1));
    expect(state.follows.queue.isEmpty, isTrue);
  });

  test('a change made while a load is almost done stays visible', () async {
    final api = _SlowTrips();
    final state = await started(api);
    await state.follows.save(nishicho());
    await idle();
    final follow = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    final gate = api.tripsGate = Completer<void>();
    final load = state.refresh();
    await idle();
    expect(api.held, isTrue);
    final sending = api.unfollowGate = Completer<void>();
    unawaited(state.follows.queue.remove(follow.id!));
    // Not even for a moment, until it is sent.
    final shown = <int>[];
    void look() => shown.add(state.catalog.followsAt(toyamaRef('stop-nishicho')).length);
    state.addListener(look);
    api.tripsGate = null;
    gate.complete();
    await load;
    await idle();
    state.removeListener(look);
    expect(shown, isNotEmpty);
    expect(shown, everyElement(0));
    sending.complete();
    await idle();
    expect(state.follows.queue.isEmpty, isTrue);
  });

  test('tries without signal do not count: one busy answer afterwards drops nothing', () async {
    final api = FakeApi();
    final state = await started(api);
    api.offline = true;
    await state.follows.save(nishicho());
    for (var i = 0; i < FollowQueue.maxFailures + 5; i++) {
      await state.follows.send();
    }
    final busy = StateError('503');
    api
      ..offline = false
      ..passingErrors.add(busy)
      ..saveError = busy;
    await state.follows.send();
    expect(state.follows.refused, isFalse);
    api.saveError = null;
    await state.poll();
    await idle();
    expect(api.subscriptions.where((s) => s['stop_ref'] == toyamaRef('stop-nishicho')), hasLength(1));
  });

  test('failed tries leave the phone\'s copy as large as it was', () async {
    final api = FakeApi();
    final state = await started(api);
    api.offline = true;
    await state.follows.save(nishicho());
    final size = jsonEncode(state.catalog.json).length;
    for (var i = 0; i < 5; i++) {
      await state.poll();
      state.followsChanged();
    }
    expect(jsonEncode(state.catalog.json).length, size);
  });

  for (final refused in [true, false]) {
    test('follows that a new one makes needless go only when it is saved (refused: $refused)', () async {
      final api = FakeApi();
      final state = await started(api);
      await state.follows.save(nishicho());
      await idle();
      final old = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
      if (refused) api.saveError = StateError('no');
      final next = nishicho(routes: ['route-west']).copyWith(id: newFollowId());
      final made = state.follows.queue.create(next, ends: [old.id!]);
      // Shown as if it were done.
      expect(state.catalog.followsAt(toyamaRef('stop-nishicho')).single.id, next.id);
      unawaited(state.follows.send());
      if (refused) {
        await expectLater(made, throwsStateError);
      } else {
        await made;
      }
      await idle();
      final left = refused ? old.id : next.id;
      expect(api.subscriptions.where((s) => s['stop_ref'] == toyamaRef('stop-nishicho')).map((s) => s['id']), [left]);
      expect(state.catalog.followsAt(toyamaRef('stop-nishicho')).single.id, left);
      expect(state.follows.queue.isEmpty, isTrue);
    });
  }

  test('a replacement that waits: the old alerts still come, so not "no alerts yet"', () async {
    final api = FakeApi();
    final state = await started(api);
    await state.follows.save(nishicho());
    await idle();
    expect(state.follows.waiting, isFalse);
    api.offline = true;
    final old = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    await state.follows.save(old.copyWith(routeIds: [toyamaRef('route-west')]));
    expect(state.follows.waiting, isTrue);
    final now = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    expect(state.follows.queue.stateOf(now.id), (waiting: true, isNew: false));
  });

  test('a refused replacement and the app closed: the next start reads everything again', () async {
    final api = FakeApi();
    final store = await freshStore();
    final state = await started(api, store: store);
    await state.follows.save(nishicho());
    await idle();
    final old = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    expect(state.catalog.json['catalog_at'], isNotNull);
    api.offline = true;
    await state.follows.save(old.copyWith(routeIds: [toyamaRef('route-west')]));
    api
      ..offline = false
      ..saveError = LimitException(LimitException.routesPerFollow, max: 50)
      ..catalogGate = Completer<void>();
    unawaited(state.follows.send());
    await idle();
    expect(store.readCache()!.catalog['catalog_at'], isNull);
    // What was refused is told after the restart too, with the reason.
    api.catalogGate!.complete();
    api.catalogGate = null;
    final again = await started(api, store: store);
    expect(again.follows.refusedLimit?.max, 50);
    expect(again.catalog.followsAt(toyamaRef('stop-nishicho')).single.id, old.id);
    again.follows.refusedSeen();
    expect(again.follows.refused, isFalse);
  });

  test('a replacement dropped again without signal: alerts of the old one may still come', () async {
    final api = FakeApi();
    final state = await started(api);
    await state.follows.save(nishicho());
    await idle();
    api.offline = true;
    final old = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    // Something else waits before it: the replacement is not even tried.
    unawaited(state.follows.queue.closeNotice('n1'));
    await state.follows.save(old.copyWith(routeIds: [toyamaRef('route-west')]));
    await state.follows.unfollow(state.catalog.followsAt(toyamaRef('stop-nishicho')).single);
    expect(state.follows.waiting, isTrue);
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')), isEmpty);
    api.offline = false;
    await state.poll();
    await idle();
    expect(api.subscriptions.where((s) => s['stop_ref'] == toyamaRef('stop-nishicho')), isEmpty);
  });

  test('with signal, an unfollowed replacement is gone for good: nothing waits', () async {
    final api = FakeApi();
    final state = await started(api);
    await state.follows.save(nishicho());
    await idle();
    final old = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    api.offline = true;
    unawaited(state.follows.queue.closeNotice('n1'));
    await state.follows.save(old.copyWith(routeIds: [toyamaRef('route-west')]));
    api.offline = false;
    await state.follows.unfollow(state.catalog.followsAt(toyamaRef('stop-nishicho')).single);
    expect(state.follows.waiting, isFalse);
    await idle();
    expect(api.subscriptions.where((s) => s['stop_ref'] == toyamaRef('stop-nishicho')), isEmpty);
  });

  test('refused while a load runs, and the next load fails: the poll after it reads again', () async {
    final api = _SlowTrips();
    final state = await started(api);
    await state.follows.save(nishicho());
    await idle();
    final old = state.catalog.followsAt(toyamaRef('stop-nishicho')).single;
    api.offline = true;
    await state.follows.save(old.copyWith(routeIds: [toyamaRef('route-west')]));
    api
      ..offline = false
      ..saveError = StateError('no');
    final gate = api.tripsGate = Completer<void>();
    final load = state.refresh();
    await idle();
    expect(api.held, isTrue);
    // Refused now; the load after this one meets no signal.
    await state.follows.send();
    api.onCatalog = () => api.offline = true;
    api.tripsGate = null;
    gate.complete();
    await load;
    await idle();
    expect(state.offline, isTrue);
    expect(state.catalog.json['catalog_at'], isNull);
    api
      ..onCatalog = null
      ..offline = false;
    await state.poll();
    await idle();
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')).single.id, old.id);
  });

  for (final status in ['planned', 'completed']) {
    test('a stop of a live trip refused later: told while the bus still runs ($status)', () async {
      final api = FakeApi(joined: true)..liveTrips = [liveTrip()];
      final state = await started(api);
      api.offline = true;
      await state.follows.save(Subscription(operatorId: opId, tripInstanceId: 'live-1', stopSequence: 2));
      expect(state.catalog.liveSubscriptionFor('live-1', 2), isNotNull);
      api
        ..offline = false
        ..liveTrips = [liveTrip(status: status)]
        ..saveError = const LimitException(LimitException.followsPerDevice, max: 100);
      // Everything is due: the trips are read, then the follow is sent.
      state.catalogAt = null;
      await state.poll();
      await idle();
      expect(state.catalog.liveSubscriptionFor('live-1', 2), isNull);
      expect(state.follows.refused, status == 'planned');
    });
  }

  testWidgets('a team follow made without signal: the single trips go once it is saved, also after a restart', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final api = FakeApi(joined: true)
        ..liveTrips = [
          liveTrip(audienceIds: ['a1']),
        ];
      final store = await freshStore();
      final state = await started(api, store: store);
      await state.follows.save(Subscription(operatorId: opId, tripInstanceId: 'live-1', stopSequence: 2));
      await idle();
      api.offline = true;
      await state.follows.save(Subscription(operatorId: opId, stopId: 's3', audienceId: 'a1'));
      expect(state.catalog.subscriptions.single.isTeam, isTrue);
      await idle();
      expect(api.subscriptions.single['scope'], 'live_trip');
      api.offline = false;
      final again = await started(api, store: store);
      expect(again.catalog.subscriptions.single.isTeam, isTrue);
      await again.poll();
      await idle();
      await again.poll();
      await idle();
      expect(api.subscriptions.map((s) => s['audience_id']), ['a1']);
      expect(again.catalog.subscriptions.single.isTeam, isTrue);
    });
  });

  test('refused for a day that is over: nothing to say', () async {
    final api = FakeApi();
    final state = await started(api);
    api.offline = true;
    await state.follows.save(nishicho().copyWith(schedule: FollowSchedule.once(DateTime.utc(2026, 11, 20))));
    api
      ..offline = false
      ..saveError = StateError('over');
    await state.poll();
    await idle();
    expect(state.follows.refused, isFalse);
    expect(state.catalog.followsAt(toyamaRef('stop-nishicho')), isEmpty);
  });

  test('what is a refusal, and what only a bad moment', () {
    bool refusal(Object e) => SupabaseApi.isRefusal(e);
    for (final code in ['22023', '23505', '23514', '42501', 'P0001', 'P0002']) {
      expect(
        refusal(PostgrestException(message: 'no', code: code)),
        isTrue,
        reason: code,
      );
    }
    expect(refusal(const LimitException(LimitException.followsPerDevice, max: 100)), isTrue);
    for (final code in [
      '200',
      '401',
      '429',
      '503',
      'PGRST002',
      'PGRST202',
      'PGRST301',
      '23503',
      '40001',
      '57P01',
      null,
    ]) {
      expect(
        refusal(PostgrestException(message: 'later', code: code)),
        isFalse,
        reason: '$code',
      );
    }
    for (final e in [
      const HandshakeException('Connection terminated during handshake'),
      const OfflineException('x'),
      const FormatException('<html>'),
      const AuthException('slow down', statusCode: '429'),
    ]) {
      expect(refusal(e), isFalse, reason: '$e');
    }
  });

  testWidgets('refused, and it was the only follow: home still says so', (tester) async {
    final api = FakeApi();
    final state = await pumpApp(tester, api: api, areas: fakeAreas(FakeAreaSource()), now: mondayMorning);
    api.offline = true;
    await state.follows.save(nishicho());
    api
      ..offline = false
      ..saveError = StateError('no');
    await tester.runAsync(() async {
      await state.poll();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('follow-refused'));
    expect(state.catalog.routes, isEmpty);
    expect(card, findsOneWidget);
    await tester.tap(find.descendant(of: card, matching: find.byType(TextButton)));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
  });

  test('"delete my data" forgets what waits', () async {
    final api = FakeApi();
    final store = await freshStore();
    final state = await started(api, store: store);
    api.offline = true;
    await state.follows.save(nishicho());
    api.offline = false;
    await state.eraseMyData();
    await idle();
    expect(store.followQueue, isNull);
    expect(state.follows.queue.isEmpty, isTrue);
  });

  testWidgets('home says that a follow waits for signal', (tester) async {
    final api = FakeApi();
    final state = await pumpApp(tester, api: api, areas: fakeAreas(FakeAreaSource()), now: mondayMorning);
    api.offline = true;
    await state.follows.save(nishicho());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('follow-waiting')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('No alerts yet'), findsOneWidget);
    api.offline = false;
    await tester.runAsync(() async {
      await state.poll();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('follow-waiting')), findsNothing);
  });
}
