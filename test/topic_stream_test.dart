// The app's one topic stream (rider-app#148, server#253): which topics,
// what each event reads, catalog versions and deltas, the safety net.
import 'dart:async';
import 'dart:convert';

import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/catalog_updates.dart';
import 'package:buspilot_rider/src/state/live_streams.dart';
import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:buspilot_rider/src/state/topics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';

String _uuid(int n) => 'e0000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

Json _post(String id, {String? routeId, String publishedAt = '2026-11-22T20:00:00Z', String? expiresAt}) => {
  'id': id,
  'operator_id': opId,
  'route_id': routeId,
  'category': 'general',
  'title': {'en': 'Post $id'},
  'body': {'en': '…'},
  'published_at': publishedAt,
  'expires_at': ?expiresAt,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTimeZones);

  group('topics', () {
    test('me first, then routes and trips by priority (at most 20), then operators (100 in all)', () {
      final plan = planTopics(
        targets: [
          LiveTarget.route(_uuid(1)),
          LiveTarget.route(_uuid(1)), // once
          const LiveTarget.route('1700000000000-toyama:R1'), // imported (server#47): as it is
          const LiveTarget.trip('1700000000000-toyama:T1'), // has no topic
          LiveTarget.trip(_uuid(2)),
          for (var i = 10; i < 40; i++) LiveTarget.route(_uuid(i)),
        ],
        operators: [for (var i = 100; i < 300; i++) _uuid(i)],
      );
      expect(plan.topics.first, 'me');
      expect(plan.topics[1], 'route:${_uuid(1)}');
      expect(plan.topics[2], 'route:1700000000000-toyama:R1');
      expect(plan.topics[3], 'trip:${_uuid(2)}');
      expect(plan.targets, hasLength(maxViewTopics));
      expect(plan.topics.where((t) => t.startsWith('route:') || t.startsWith('trip:')), hasLength(20));
      expect(plan.topics, hasLength(maxTopics));
      expect(plan.topics.last, startsWith('operator:'));
      expect(plan.targets, isNot(contains(LiveTarget.route(_uuid(39)))), reason: 'left to the live poll');
    });

    test('topics the engine dropped are skipped; the same topics in another order are the same', () {
      final a = planTopics(targets: [LiveTarget.route(_uuid(1)), LiveTarget.route(_uuid(2))], operators: [opId]);
      final b = planTopics(
        targets: [LiveTarget.route(_uuid(2)), LiveTarget.route(_uuid(1))],
        operators: [opId],
        skip: {'route:${_uuid(1)}'},
      );
      expect(b.topics, ['me', 'route:${_uuid(2)}', 'operator:$opId']);
      expect(a.sameAs(planTopics(targets: [LiveTarget.route(_uuid(2)), LiveTarget.route(_uuid(1))], operators: [opId])), isTrue);
      expect(a.sameAs(b), isFalse);
    });

    test('the routes of follows first, then followed and other tours, then the other routes; not trips that are over', () {
      Json route(String id, String stop) => {
        'id': id,
        'operator_id': opId,
        'trip_pattern': [
          {
            'id': 'p-$id',
            'pattern_stop': [
              {'stop_sequence': 1, 'stop_id': stop},
            ],
            'trip': const [],
          },
        ],
      };
      final catalog = Catalog({
        'routes': [route(_uuid(1), 'sa'), route(_uuid(2), 'sb')],
        'subscriptions': [
          {'id': 'f1', 'operator_id': opId, 'scope': 'stop', 'stop_id': 'sb'},
          {'id': 'f2', 'operator_id': opId, 'trip_instance_id': _uuid(8), 'stop_sequence': 1},
        ],
      });
      Json tour(String id, String status) => {'id': id, 'kind': 'live', 'pattern_id': null, 'status': status};
      final targets = LiveStreams.followedTargets(catalog, [
        TripInstance(tour(_uuid(7), 'active')),
        TripInstance(tour(_uuid(8), 'planned')),
        TripInstance(tour(_uuid(9), 'completed')),
      ]);
      expect(targets.toSet().toList(), [
        LiveTarget.route(_uuid(2)),
        LiveTarget.trip(_uuid(8)),
        LiveTarget.trip(_uuid(7)),
        LiveTarget.route(_uuid(1)),
      ]);
    });
  });

  group('app', () {
    late DateTime now;
    late FakeApi api;
    late FakeEngine engine;
    late LocalStore store;

    Future<AppState> started({LocalStore? withStore}) async {
      final state = AppState(
        api: api,
        store: withStore ?? store,
        engine: engine,
        clock: () => now,
        phoneLanguage: () => 'en',
      );
      await state.start();
      return state;
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    Future<void> send(LiveStreamEvent e) async {
      engine.streams.last.add(e);
      await settle();
    }

    Map<String, int> held(AppState state) => CatalogUpdates.heldVersions(state.catalog.json)[opId]!;

    setUp(() async {
      now = mondayMorning;
      store = await freshStore();
      api = FakeApi(
        joined: true,
        instances: [instance(id: 'i1', tripId: trip0730, serviceDate: '2026-11-23', status: 'planned')],
      )..posts = [_post('pa'), _post('pb')];
      engine = FakeEngine()
        ..routes[routeId] = [tripView('i1', status: 'planned')]
        ..versions[opId] = {'timetable': 1, 'places': 1, 'posts': 1};
    });

    test('one stream from the start: me, the route, the operator; versions stored with the catalog', () async {
      final before = <String>[];
      api.onCatalog = () => before
        ..addAll(api.calls)
        ..addAll(engine.calls);
      final state = await started();
      expect(engine.topicLists.single, ['me', 'route:$routeId', 'operator:$opId']);
      // Also a new operator's versions: read before the load, for every
      // operator the device may see.
      expect(before, containsAll(['operator ids', 'versions:$opId']));
      expect(engine.calls.where((c) => c.startsWith('versions:')), hasLength(1));
      expect(held(state), {'timetable': 1, 'places': 1, 'posts': 1});
      expect(store.readCache()!.catalog['catalog_versions'], {
        opId: {'timetable': 1, 'places': 1, 'posts': 1},
      });
      state.dispose();
    });

    test('an operator event with the held versions reads nothing', () async {
      final state = await started();
      api.calls.clear();
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 1}));
      expect(api.calls, isEmpty);
      state.dispose();
    });

    test('posts moved: only the changed posts; deleted and not returned ones go', () async {
      final state = await started();
      api.calls.clear();
      api.posts = [_post('pb'), _post('pc', publishedAt: '2026-11-22T22:30:00Z')];
      api.changes['$opId:posts'] = {
        'version': 3,
        'reset': false,
        'changed': {
          'post': ['pb', 'pc', 'px'],
        },
        'deleted': {
          'post': ['pa'],
        },
      };
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 3}));
      expect(api.calls, ['changes:posts:1', 'rows:posts:3']);
      expect(api.catalogCalls, 1);
      expect([for (final p in state.catalog.posts) p.id], ['pc', 'pb']);
      expect(held(state)['posts'], 3);
      expect(store.readCache()!.catalog['catalog_versions'][opId]['posts'], 3);

      // Not returned (maybe published for later): dropped, not asked again
      // by the app; the server lists it again when its time comes
      // (server#258, rider-app#152).
      api.calls.clear();
      for (var i = 0; i < 4; i++) {
        now = now.add(const Duration(minutes: 15));
        await state.poll();
      }
      expect(api.calls.where((c) => c.startsWith('rows:') || c.startsWith('changes:')), isEmpty);

      // Its time came: listed as changed again, read and shown.
      api.posts = [...api.posts!, _post('px', publishedAt: '2026-11-22T23:00:00Z')];
      api.changes['$opId:posts'] = {
        'version': 4,
        'reset': false,
        'changed': {
          'post': ['px'],
        },
      };
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 4}));
      expect(api.calls, ['changes:posts:3', 'rows:posts:1']);
      expect([for (final p in state.catalog.posts) p.id], ['px', 'pc', 'pb']);
      expect(api.catalogCalls, 1);
      state.dispose();
    });

    test('changed ids are read 100 at a time', () async {
      final state = await started();
      api.changes['$opId:posts'] = {
        'version': 2,
        'changed': {
          'post': [for (var i = 0; i < 250; i++) 'p$i'],
        },
      };
      api.rowReads.clear();
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 2}));
      expect([for (final r in api.rowReads) r.$2.length], [100, 100, 50]);
      state.dispose();
    });

    test('reset, a hidden operator or too many rows: the whole catalog', () async {
      final state = await started();
      api.changes['$opId:places'] = {'version': 9, 'reset': true};
      engine.versions[opId] = {'timetable': 1, 'places': 9, 'posts': 1};
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 9, 'posts': 1}));
      expect(api.catalogCalls, 2);
      expect(held(state)['places'], 9);

      api.changes['$opId:places'] = null;
      engine.versions[opId] = {'timetable': 1, 'places': 10, 'posts': 1};
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 10, 'posts': 1}));
      expect(api.catalogCalls, 3);
      expect(held(state)['places'], 10);
      state.dispose();
    });

    test('timetable: changed and deleted trips, a pattern\'s stops; holidays read the service days again', () async {
      final state = await started();
      final days = api.serviceDaysCalls;
      api.calls.clear();
      api.extraTrips = [
        {'id': 'trip-new', 'start_time': 32400, 'service_calendar_id': calendarId},
      ];
      api.changes['$opId:timetable'] = {
        'version': 4,
        'holidays': true,
        'changed': {
          'trip': ['trip-new'],
          'pattern_stop': [patternId],
        },
        'deleted': {
          'trip': [trip0810],
        },
      };
      await send(const LiveStreamOperator(opId, {'timetable': 4, 'places': 1, 'posts': 1}));
      final pattern = state.catalog.route(routeId)!.patterns.single;
      expect([for (final t in pattern.trips) t.id], [trip0730, 'trip-new']);
      expect(pattern.stops, hasLength(6));
      expect(api.serviceDaysCalls, days + 1, reason: 'holidays changed');
      // Follows may have ended by cascade.
      expect(api.calls, containsAll(['changes:timetable:1', 'rows:trips:1', 'rows:patternStops:1', 'follows']));
      expect(api.catalogCalls, 1);
      expect(held(state)['timetable'], 4);
      state.dispose();
    });

    test('places: a route that does not come back goes', () async {
      final state = await started();
      await api.leaveOperator(opId);
      api.changes['$opId:places'] = {
        'version': 2,
        'changed': {
          'route': [routeId],
        },
      };
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 2, 'posts': 1}));
      expect(state.catalog.routes, isEmpty);
      expect(api.catalogCalls, 1);
      state.dispose();
    });

    test('me: the first hashes are taken; follows, trips and access each read their part', () async {
      final state = await started();
      api.calls.clear();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      expect(api.calls, isEmpty);
      expect(CatalogUpdates.heldMe(state.catalog.json), {'access': 'a1', 'trips': 't1', 'follows': 'f1'});

      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f2'}));
      expect(api.calls, ['follows']);
      expect(api.catalogCalls, 1);

      api.calls.clear();
      final trips = api.tripCalls;
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't2', 'follows': 'f2'}));
      expect(api.tripCalls, trips + 1);
      expect(api.calls, isNot(contains('follows')));

      await send(const LiveStreamMe({'access': 'a2', 'trips': 't2', 'follows': 'f2'}));
      expect(api.catalogCalls, 2);
      expect(CatalogUpdates.heldMe(state.catalog.json)!['access'], 'a2');
      state.dispose();
    });

    test('a route topic gone: the catalog once, and the topic is left out until the app returns', () async {
      final state = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      engine.calls.clear();
      await send(const LiveStreamGone('route:$routeId', 'not_found'));
      expect(api.catalogCalls, 2);
      // Only a dropped topic left the list: the stream goes on as it is.
      expect(engine.topicLists, hasLength(1));
      expect(engine.streams.last.hasListener, isTrue);
      // Not asked of the engine either, and its 404 reads nothing more.
      now = now.add(const Duration(seconds: 30));
      await state.poll();
      expect(engine.calls, isNot(contains('route:$routeId')));
      expect(api.catalogCalls, 2);
      state.paused();
      expect(engine.streams.last.hasListener, isFalse);
      await state.resumed();
      expect(engine.topicLists.last, ['me', 'route:$routeId', 'operator:$opId']);
      expect(engine.streams.last.hasListener, isTrue);
      state.dispose();
    });

    test('back in the foreground: the stream again, and its versions read the delta', () async {
      final state = await started();
      state.paused();
      expect(engine.streams.single.hasListener, isFalse);
      now = now.add(const Duration(hours: 2));
      await state.resumed();
      expect(engine.streams, hasLength(2));
      expect(api.catalogCalls, 1, reason: 'the stream says what changed');
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 2}));
      expect(api.calls, contains('changes:posts:1'));
      expect(api.catalogCalls, 1);
      state.dispose();
    });

    test('safety net: with the stream the catalog after 6 hours, without it after 20 minutes', () async {
      final state = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 1}));
      now = now.add(const Duration(minutes: 21));
      await state.poll();
      expect(api.catalogCalls, 1);
      now = now.add(AppState.catalogSafetyNet);
      await state.poll();
      expect(api.catalogCalls, 2);

      // The stream drops and does not come back: the 20 minutes again.
      engine.error = const EngineUnavailable('down');
      engine.streams.last.addError(const EngineUnavailable('down'));
      await settle();
      now = now.add(const Duration(minutes: 21));
      await state.poll();
      expect(api.catalogCalls, 3);
      state.dispose();
    });

    test('tours: no once-a-minute read while the stream is connected, every 10 minutes with tours', () async {
      final state = await started();
      final reads = api.liveTripCalls;
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      now = now.add(const Duration(minutes: 2));
      await state.poll();
      expect(api.liveTripCalls, reads);
      // No tours: not after 10 minutes either.
      now = now.add(const Duration(minutes: 10));
      await state.poll();
      expect(api.liveTripCalls, reads);
      engine.streams.last.addError(const EngineUnavailable('down'));
      await settle();
      now = now.add(const Duration(minutes: 2));
      await state.poll();
      expect(api.liveTripCalls, reads + 1);
      state.dispose();
    });

    test('a recent cache with versions catches up by deltas at start, without a full read', () async {
      final first = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      now = now.add(const Duration(minutes: 1));
      await first.refreshLive();
      first.dispose();

      now = now.add(const Duration(hours: 1));
      final state = await started();
      expect(api.catalogCalls, 1);
      expect(state.catalog.routes, hasLength(1));
      api.calls.clear();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 2}));
      expect(api.calls.first, 'changes:posts:1');
      expect(api.catalogCalls, 1);
      state.dispose();

      // Older than the safety net: read whole.
      now = now.add(AppState.catalogSafetyNet);
      final later = await started();
      expect(api.catalogCalls, 2);
      later.dispose();
    });

    test('a follow stopped without signal that moved meanwhile: by the change log too (rider-app#250)', () async {
      api.subscriptions.add(demoFollow(4, id: 'old'));
      final state = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      final reads = api.catalogCalls;
      api.offline = true;
      await state.follows.unfollow(state.catalog.subscriptions.single);
      api.subscriptions.single['id'] = 'new';
      api.followNotices.add({'id': 'n', 'kind': 'moved', 'subscription_id': 'old', 'new_subscription_id': 'new'});
      api.offline = false;
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f2'}));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(api.calls, contains('follows'));
      expect(reads, 1);
      expect(api.subscriptions, isEmpty);
      state.dispose();
    });

    test('a recent cache of a build that did not know timetable dates is read whole (rider-app#249)', () async {
      final first = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      now = now.add(const Duration(minutes: 1));
      await first.refreshLive();
      first.dispose();
      final cached = store.readCache()!;
      final old = jsonDecode(jsonEncode(cached.catalog)) as Json;
      for (final r in old['routes'] as List) {
        for (final p in (r as Map)['trip_pattern'] as List) {
          (p as Map).removeWhere((k, _) => k == 'valid_from' || k == 'valid_until');
        }
      }
      await store.writeCache(old, cached.instances, cached.fetchedAt);
      now = now.add(const Duration(hours: 1));
      final state = await started();
      expect(api.catalogCalls, 2);
      state.dispose();
    });

    test('a cached catalog from an older build with posts_pending loads and drops it (rider-app#152)', () async {
      final first = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      now = now.add(const Duration(minutes: 1));
      await first.refreshLive();
      first.dispose();
      final cached = store.readCache()!;
      await store.writeCache(
        {
          ...cached.catalog,
          'posts_pending': {'px': now.toUtc().toIso8601String()},
          'posts_checked_at': now.subtract(const Duration(hours: 1)).toUtc().toIso8601String(),
        },
        cached.instances,
        cached.fetchedAt,
      );

      now = now.add(const Duration(hours: 1));
      api.calls.clear();
      final state = await started();
      // Caught up from the cache as before: not read whole.
      expect(api.catalogCalls, 1);
      expect(state.catalog.routes, hasLength(1));
      expect([for (final p in state.catalog.posts) p.id], ['pa', 'pb']);
      expect(state.catalog.json.containsKey('posts_pending'), isFalse);
      expect(state.catalog.json.containsKey('posts_checked_at'), isFalse);
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 1}));
      now = now.add(const Duration(minutes: 30));
      await state.poll();
      expect(api.calls.where((c) => c.startsWith('rows:') || c.startsWith('changes:')), isEmpty);
      state.dispose();
    });

    test('a tour on its trip topic; trip_ended reads the trips, not the catalog', () async {
      final tourId = _uuid(77);
      api.liveTrips.add(liveTrip(id: tourId, status: 'active'));
      final state = await started();
      expect(engine.topicLists.last, ['me', 'trip:$tourId', 'route:$routeId', 'operator:$opId']);
      await send(LiveStreamData([tripView(tourId, states: {1: 'departed'})], topic: 'trip:$tourId'));
      expect(state.liveTrip(tourId)!.eventAt(1)!.state, StopState.departed);
      engine.calls.clear();
      now = now.add(const Duration(seconds: 30));
      await state.poll();
      expect(engine.calls, isNot(contains('trip:$tourId')), reason: 'streamed');
      final trips = api.tripCalls;
      await send(LiveStreamGone('trip:$tourId', 'trip_ended'));
      expect(api.tripCalls, trips + 1);
      expect(api.catalogCalls, 1);
      state.dispose();
    });

    test('a partial route message adds and removes trips from what the route lists', () async {
      final streams = LiveStreams(engine: engine, clock: () => now, onData: (_) {}, onGone: (_) {});
      final catalog = Catalog(demoCatalog());
      streams
        ..update(catalog, const [])
        ..open();
      await settle();
      engine.streams.last.add(LiveStreamData([tripView('a'), tripView('b')], topic: 'route:$routeId'));
      await settle();
      engine.streams.last.add(
        LiveStreamData([tripView('c')], topic: 'route:$routeId', partial: true, removed: const ['a']),
      );
      await settle();
      final round = await streams.ask(catalog, const []);
      expect(round.streamedRoutes, {routeId});
      expect(round.listed[routeId], {'b', 'c'});
      streams.clear();
    });

    test('tours while streaming: their planned stops are read every 10 minutes', () async {
      api.liveTrips.add(liveTrip(id: _uuid(77), status: 'planned'));
      final state = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      final reads = api.liveTripCalls;
      now = now.add(const Duration(minutes: 2));
      await state.poll();
      expect(api.liveTripCalls, reads);
      now = now.add(const Duration(minutes: 9));
      await state.poll();
      expect(api.liveTripCalls, reads + 1);
      state.dispose();
    });

    test('a trips request during a delta is not lost', () async {
      final state = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      final gate = Completer<void>();
      api.changesGate = gate;
      api.changes['$opId:posts'] = {'version': 2, 'reset': false, 'changed': {}, 'deleted': {}};
      final trips = api.tripCalls;
      // posts moved: a delta runs and waits; the trips are asked for
      // meanwhile, then posts move again (a delta ranks above trips).
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 2}));
      final asked = state.refreshLive(trips: true);
      api.changes['$opId:posts'] = {'version': 3, 'reset': false, 'changed': {}, 'deleted': {}};
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 3}));
      gate.complete();
      await asked;
      expect(api.tripCalls, trips + 1);
      expect(held(state)['posts'], 3);
      state.dispose();
    });

    test('a failing delta: the live state all the same, again later, the catalog after three failures', () async {
      final state = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      api.changesError = StateError('down');
      engine.versions[opId] = {'timetable': 1, 'places': 1, 'posts': 2};
      final live = engine.calls.length;
      await send(const LiveStreamOperator(opId, {'timetable': 1, 'places': 1, 'posts': 2}));
      expect(api.calls.where((c) => c.startsWith('changes:')), hasLength(1));
      expect(engine.calls.length, greaterThanOrEqualTo(live));
      expect(api.catalogCalls, 1);
      // Within the minute: not again.
      now = now.add(const Duration(seconds: 30));
      await state.poll();
      expect(api.calls.where((c) => c.startsWith('changes:')), hasLength(1));
      now = now.add(const Duration(seconds: 31));
      await state.poll();
      expect(api.calls.where((c) => c.startsWith('changes:')), hasLength(2));
      now = now.add(const Duration(minutes: 2, seconds: 1));
      await state.poll();
      expect(api.calls.where((c) => c.startsWith('changes:')), hasLength(3));
      expect(api.catalogCalls, 2, reason: 'the third failure reads the catalog whole');
      expect(held(state)['posts'], 2);
      state.dispose();
    });

    test('the stream connected but no operator told its versions: the 20 minutes', () async {
      final state = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      now = now.add(const Duration(minutes: 21));
      await state.poll();
      expect(api.catalogCalls, 2);
      state.dispose();
    });

    test('a route counts as streamed only once its topic delivered on this connection', () async {
      final state = await started();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      engine.calls.clear();
      now = now.add(const Duration(seconds: 30));
      await state.poll();
      expect(engine.calls, contains('route:$routeId'), reason: 'connected, but the route said nothing yet');
      await send(LiveStreamData([tripView('i1', status: 'planned')], topic: 'route:$routeId'));
      engine.calls.clear();
      now = now.add(const Duration(seconds: 30));
      await state.poll();
      expect(engine.calls, isNot(contains('route:$routeId')));
      // A new connection: again only after its first message for the route.
      engine.streams.last.add(const LiveStreamEnd('shutdown'));
      await settle();
      await state.resumed();
      await settle();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      engine.calls.clear();
      now = now.add(const Duration(seconds: 30));
      await state.poll();
      expect(engine.calls, contains('route:$routeId'));
      state.dispose();
    });

    test('an operator that joins during a load: the catalog once more, with its versions from before', () async {
      api.hiddenFromOperatorIds = [opId];
      final state = await started();
      expect(api.catalogCalls, 2);
      expect(held(state), {'timetable': 1, 'places': 1, 'posts': 1});
      state.dispose();
    });

    test('hashes told only during a load are not taken as matching it', () async {
      final state = await started();
      final gate = Completer<void>();
      api.catalogGate = gate;
      final load = state.refresh();
      await settle();
      await send(const LiveStreamMe({'access': 'a1', 'trips': 't1', 'follows': 'f1'}));
      gate.complete();
      await load;
      api.catalogGate = null;
      expect(CatalogUpdates.heldMe(state.catalog.json), isEmpty);
      await state.poll();
      expect(api.catalogCalls, 3, reason: 'read again with the hashes known before it');
      expect(CatalogUpdates.heldMe(state.catalog.json)!['access'], 'a1');
      state.dispose();
    });

    test('without versions from the engine, the first ones the stream tells are taken after a load', () async {
      engine.versions.clear();
      final state = await started();
      expect(CatalogUpdates.heldVersions(state.catalog.json), isEmpty);
      await send(const LiveStreamOperator(opId, {'timetable': 5, 'places': 5, 'posts': 5}));
      expect(api.catalogCalls, 1);
      expect(held(state), {'timetable': 5, 'places': 5, 'posts': 5});
      state.dispose();
    });
  });

  group('posts', () {
    test('an expired post is no longer shown, without any change from the server', () {
      final p = Post(_post('p', expiresAt: '2026-11-22T23:00:00Z'));
      expect(p.shownAt(DateTime.utc(2026, 11, 22, 22, 59)), isTrue);
      expect(p.shownAt(DateTime.utc(2026, 11, 22, 23)), isFalse);
      expect(Post(_post('q')).shownAt(DateTime.utc(2030)), isTrue);
    });
  });
}
