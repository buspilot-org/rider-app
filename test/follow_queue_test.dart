import 'dart:async';
import 'dart:convert';

import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/follow_queue.dart';
import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_areas.dart';
import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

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
    expect(ids, everyElement(matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'))));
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
    for (var i = 0; i < FollowQueue.maxTries; i++) {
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
    await tester.scrollUntilVisible(find.byKey(const ValueKey('follow-waiting')), 200, scrollable: find.byType(Scrollable).first);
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
