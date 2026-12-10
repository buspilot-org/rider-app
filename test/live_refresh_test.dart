// What a poll, a return to the app and a stream read (rider-app#140, #141):
// the catalog only when old, the live state from the engine except where a
// stream delivers, Supabase only as a slower fallback.
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/data_loader.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTimeZones);

  late DateTime now;
  late FakeApi api;
  late FakeEngine engine;

  Future<AppState> started({
    FakeEngine? withEngine,
    bool noEngine = false,
  }) async {
    final state = AppState(
      api: api,
      store: await freshStore(),
      engine: noEngine ? null : (withEngine ?? engine),
      clock: () => now,
      phoneLanguage: () => 'en',
    );
    await state.start();
    return state;
  }

  setUp(() {
    now = mondayMorning;
    api = FakeApi(
      joined: true,
      instances: [
        instance(
          id: 'i1',
          tripId: trip0730,
          serviceDate: '2026-11-23',
          status: 'planned',
        ),
        instance(
          id: 'i2',
          tripId: trip0810,
          serviceDate: '2026-11-23',
          status: 'planned',
        ),
      ],
    );
    engine = FakeEngine()
      ..routes[routeId] = [tripView('i1'), tripView('i2', status: 'planned')];
  });

  test(
    'trips are read without stop events; the engine has the live state',
    () async {
      final state = await started();
      expect(api.catalogCalls, 1);
      expect(api.tripCalls, 1);
      expect(api.stateCalls, 0, reason: 'the engine answered');
      final i1 = state.instances.firstWhere((i) => i.id == 'i1');
      expect(i1.status, TripStatus.active);
      expect(i1.events, hasLength(6));
      expect(i1.live, isNotNull);
      state.dispose();
    },
  );

  test(
    'a poll reads the live state only; the catalog when it is 20 minutes old',
    () async {
      final state = await started();
      engine.calls.clear();
      api.calls.clear();

      now = now.add(const Duration(seconds: 30));
      engine.routes[routeId] = [
        tripView('i1', states: {1: 'departed', 2: 'arrived'}),
        tripView('i2', status: 'planned'),
      ];
      await state.poll();
      expect(api.catalogCalls, 1);
      expect(api.tripCalls, 1);
      expect(engine.calls, ['route:$routeId']);
      expect(
        state.instances.firstWhere((i) => i.id == 'i1').eventAt(2)!.state,
        StopState.arrived,
      );
      expect(state.fetchedAt, now);

      // The planned trip starts: known already, no read of the trips.
      engine.routes[routeId] = [tripView('i1'), tripView('i2')];
      now = now.add(const Duration(seconds: 30));
      await state.poll();
      expect(api.tripCalls, 1);
      expect(
        state.instances.firstWhere((i) => i.id == 'i2').status,
        TripStatus.active,
      );

      now = mondayMorning.add(AppState.catalogMaxAge);
      await state.poll();
      expect(api.catalogCalls, 2);
      expect(api.tripCalls, 2);
      state.dispose();
    },
  );

  test(
    'a trip the engine names that the app does not know: the trips once',
    () async {
      final state = await started();
      engine.routes[routeId] = [
        tripView('i1'),
        tripView('i2', status: 'planned'),
        tripView('i3'),
      ];
      api.instances.add(
        instance(
          id: 'i3',
          tripId: trip0810,
          serviceDate: '2026-11-23',
          status: 'active',
        ),
      );
      now = now.add(const Duration(seconds: 30));
      await state.poll();
      expect(api.tripCalls, 2);
      expect(api.catalogCalls, 1);
      expect(state.instances.map((i) => i.id), contains('i3'));
      // Asked once: not again with every poll.
      engine.routes[routeId] = [tripView('i1'), tripView('i9')];
      await state.poll();
      await state.poll();
      expect(api.tripCalls, 3);
      state.dispose();
    },
  );

  test('no engine request for a route whose stream delivers', () async {
    final state = await started();
    final watch = state.watch(const LiveTarget.route(routeId));
    await Future<void>.delayed(Duration.zero);
    engine.streams.single.add(
      LiveStreamData([
        tripView('i1', states: {1: 'departed'}),
      ], topic: 'route:$routeId'),
    );
    await Future<void>.delayed(Duration.zero);
    engine.calls.clear();

    now = now.add(const Duration(seconds: 30));
    await state.poll();
    expect(engine.calls, isEmpty);
    expect(
      state.instances.firstWhere((i) => i.id == 'i1').eventAt(1)!.state,
      StopState.departed,
    );
    expect(api.stateCalls, 0);

    // The stream dropped: the poll asks again.
    engine.streams.single.addError(const EngineUnavailable('gone'));
    await Future<void>.delayed(Duration.zero);
    await state.poll();
    expect(engine.calls, ['route:$routeId']);
    watch.cancel();
    state.dispose();
  });

  test('engine down: Supabase at most every 60 s, its stop events, not the planned trips', () async {
    api.instances[0] = instance(
      id: 'i1',
      tripId: trip0730,
      serviceDate: '2026-11-23',
      status: 'active',
      events: [event(1, 'departed')],
    );
    final state = await started();
    final updated = state.fetchedAt;
    engine.error = const EngineUnavailable('down');

    now = now.add(const Duration(seconds: 30));
    await state.poll();
    expect(api.stateCalls, 0, reason: 'the engine answered at the start');
    // Not new: Supabase was read less than a minute ago (the live trips).
    expect(state.fetchedAt, updated);
    expect(state.offline, isFalse);

    now = now.add(DataLoader.supabaseLiveEvery);
    await state.poll();
    expect(api.calls.where((c) => c.startsWith('states:')), [
      'states:$routeId',
    ]);
    final i1 = state.instances.firstWhere((i) => i.id == 'i1');
    expect(i1.live, isNull);
    expect(i1.eventAt(1)!.state, StopState.departed);
    expect(
      state.instances.firstWhere((i) => i.id == 'i2').status,
      TripStatus.planned,
    );
    expect(state.fetchedAt, now);

    // Offline altogether: said once Supabase is asked.
    api.offline = true;
    now = now.add(DataLoader.supabaseLiveEvery);
    await state.poll();
    expect(state.offline, isTrue);
    state.dispose();
  });

  test('without an engine the live state comes from Supabase', () async {
    api.instances[0] = instance(
      id: 'i1',
      tripId: trip0730,
      serviceDate: '2026-11-23',
      status: 'active',
      events: [event(1, 'departed')],
    );
    final state = await started(noEngine: true);
    expect(api.stateCalls, 1);
    expect(
      state.instances.firstWhere((i) => i.id == 'i1').eventAt(1)!.state,
      StopState.departed,
    );
    api.instances[0]['stop_event'] = [
      event(1, 'departed'),
      event(2, 'arrived'),
    ];
    now = now.add(DataLoader.supabaseLiveEvery);
    await state.poll();
    expect(api.stateCalls, 2);
    expect(api.catalogCalls, 1);
    expect(
      state.instances.firstWhere((i) => i.id == 'i1').eventAt(2)!.state,
      StopState.arrived,
    );
    state.dispose();
  });

  test('a trip of the day before that the engine no longer lists: how it ended from Supabase', () async {
    // 00:20 on Tuesday: Monday's trip i0 ran after midnight.
    now = DateTime.utc(2026, 11, 23, 15, 20);
    api.instances
      ..clear()
      ..add(
        instance(
          id: 'i0',
          tripId: trip0730,
          serviceDate: '2026-11-23',
          status: 'active',
        ),
      );
    engine.routes[routeId] = [tripView('i0')];
    final state = await started();
    expect(state.instances.single.status, TripStatus.active);
    expect(api.stateCalls, 0);

    api.instances.single['status'] = 'completed';
    engine.routes[routeId] = [];
    now = now.add(DataLoader.supabaseLiveEvery);
    await state.poll();
    expect(api.stateCalls, 1);
    expect(state.instances.single.status, TripStatus.completed);
    state.dispose();
  });

  test('a trip after midnight that ended stays ended over many polls', () async {
    // 00:20 on Tuesday: Monday's trip i0 ran after midnight.
    now = DateTime.utc(2026, 11, 23, 15, 20);
    api.instances
      ..clear()
      ..add(instance(id: 'i0', tripId: trip0730, serviceDate: '2026-11-23', status: 'active'));
    engine.routes[routeId] = [tripView('i0')];
    final state = await started();
    api.instances.single['status'] = 'completed';
    engine.routes[routeId] = [];
    final statuses = <TripStatus>[];
    for (var i = 0; i < 6; i++) {
      now = now.add(const Duration(seconds: 30));
      await state.poll();
      statuses.add(state.instances.single.status);
    }
    // Ended at the first poll with a Supabase read, and stays so.
    expect(statuses.first, TripStatus.active, reason: 'Supabase was read 30 s ago');
    expect(statuses.skip(1), everyElement(TripStatus.completed));
    expect(api.stateCalls, 1);
    state.dispose();
  });

  test('with the route streamed, a trip after midnight the stream no longer lists ends', () async {
    now = DateTime.utc(2026, 11, 23, 15, 20);
    api.instances
      ..clear()
      ..add(instance(id: 'i0', tripId: trip0730, serviceDate: '2026-11-23', status: 'active'));
    engine.routes[routeId] = [tripView('i0')];
    final state = await started();
    final watch = state.watch(const LiveTarget.route(routeId));
    await Future<void>.delayed(Duration.zero);
    engine.streams.single.add(LiveStreamData([tripView('i0')], topic: 'route:$routeId'));
    await Future<void>.delayed(Duration.zero);
    api.instances.single['status'] = 'completed';
    engine.streams.single.add(const LiveStreamData([], topic: 'route:$routeId'));
    await Future<void>.delayed(Duration.zero);
    engine.calls.clear();
    for (var i = 0; i < 4; i++) {
      now = now.add(const Duration(seconds: 30));
      await state.poll();
    }
    expect(engine.calls, isEmpty);
    expect(state.instances.single.status, TripStatus.completed);
    expect(api.stateCalls, 1);
    watch.cancel();
    state.dispose();
  });

  test('a tour on a route keeps its stops when the engine is down', () async {
    final tour = liveTrip(routeId: routeId, status: 'active', events: [event(1, 'departed')]);
    api.liveTrips.add(tour);
    api.instances.add({...tour});
    final state = await started();
    engine.error = const EngineUnavailable('down');
    now = now.add(DataLoader.supabaseLiveEvery);
    await state.poll();
    expect(api.stateCalls, 1);
    final trip = state.liveTrip('live-1')!;
    expect(trip.plannedStops, hasLength(3));
    expect(trip.operatorId, opId);
    expect(trip.eventAt(1)!.state, StopState.departed);
    state.dispose();
  });

  test('a route the engine no longer shows reads the catalog once', () async {
    final state = await started();
    engine.routes.remove(routeId);
    now = now.add(const Duration(seconds: 30));
    await state.poll();
    expect(api.catalogCalls, 2);
    await state.poll();
    await state.poll();
    expect(api.catalogCalls, 2);
    state.dispose();
  });

  test('a poll that reads nothing leaves the time and the offline note', () async {
    final state = await started();
    final watch = state.watch(const LiveTarget.route(routeId));
    await Future<void>.delayed(Duration.zero);
    engine.streams.single.add(LiveStreamData([tripView('i1'), tripView('i2', status: 'planned')], topic: 'route:$routeId'));
    await Future<void>.delayed(Duration.zero);
    final updated = state.fetchedAt;
    state.offline = true;
    now = now.add(const Duration(seconds: 30));
    await state.poll();
    expect(state.fetchedAt, updated);
    expect(state.offline, isTrue);
    watch.cancel();
    state.dispose();
  });

  test('a push reads Supabase at once while the engine is down', () async {
    final state = await started();
    engine.error = const EngineUnavailable('down');
    api.instances[1]['status'] = 'cancelled';
    now = now.add(const Duration(seconds: 10));
    await state.refreshLive(now: true);
    expect(api.stateCalls, 1);
    expect(state.instances.firstWhere((i) => i.id == 'i2').status, TripStatus.cancelled);
    state.dispose();
  });

  group('back in the app', () {
    test('within a minute: nothing; later the live state; after 20 minutes the catalog', () async {
      final state = await started();
      engine.calls.clear();

      now = now.add(const Duration(seconds: 50));
      await state.resumed();
      expect(engine.calls, isEmpty);
      expect(api.catalogCalls, 1);

      now = now.add(const Duration(seconds: 20));
      await state.resumed();
      expect(engine.calls, ['route:$routeId']);
      expect(api.catalogCalls, 1);
      expect(api.tripCalls, 1);

      now = mondayMorning.add(const Duration(minutes: 25));
      await state.resumed();
      expect(api.catalogCalls, 2);
      state.dispose();
    });

    test('pull-to-refresh and own changes read the catalog at once', () async {
      final state = await started();
      now = now.add(const Duration(seconds: 5));
      await state.refresh();
      expect(api.catalogCalls, 2);
      expect(api.tripCalls, 2);
      state.dispose();
    });
  });
}
