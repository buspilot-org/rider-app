import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/topic_feed.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';

Json _instance(String id, {String? tripId, String status = 'planned', List<Json> events = const []}) => {
  'id': id,
  'trip_id': tripId,
  'pattern_id': patternId,
  'route_id': routeId,
  'service_date': '2026-11-23',
  'kind': 'scheduled',
  'status': status,
  'off_route_since': null,
  'stop_event': events,
};

void main() {
  setUpAll(initTimeZones);

  group('server-sent events', () {
    test('route and trip events, retry, comments and the end event', () async {
      final route = jsonEncode({
        'v': 1,
        'access': 'map',
        'trips': [tripView('t1')],
      });
      final lines = Stream.fromIterable([
        'retry: 5000',
        '',
        ': ping',
        'event: route',
        'data: $route',
        '',
        'event: trip',
        'data: ${jsonEncode({'v': 1, 'trip': tripView('t2')})}',
        '',
        'event: other',
        'data: {}',
        '',
        'event: end',
        'data: {"reason": "token_expired"}',
        '',
        'event: route',
        'data: $route',
        '',
      ]);
      final events = await parseServerSentEvents(lines).toList();
      expect(events, hasLength(4));
      expect((events[0] as LiveStreamRetry).delay, const Duration(seconds: 5));
      expect((events[1] as LiveStreamData).trips.single['id'], 't1');
      expect((events[2] as LiveStreamData).trips.single['id'], 't2');
      // Nothing after the end event.
      expect((events[3] as LiveStreamEnd).reason, 'token_expired');
    });

    test('topic events: operator, me, gone, a partial route', () async {
      final lines = Stream.fromIterable([
        'event: operator',
        'data: ${jsonEncode({'topic': 'operator:ABC', 'v': 1, 'versions': {'timetable': 3, 'places': 1, 'posts': 7}})}',
        '',
        'event: me',
        'data: ${jsonEncode({'topic': 'me', 'v': 1, 'access': 'a1', 'trips': 't1', 'follows': 'f1', 'changed': ['access']})}',
        '',
        'event: route',
        'data: ${jsonEncode({'topic': 'route:R1', 'v': 1, 'partial': true, 'removed': ['t9'], 'trips': [tripView('t1')]})}',
        '',
        'event: gone',
        'data: {"topic": "trip:t2", "reason": "trip_ended"}',
        '',
      ]);
      final events = await parseServerSentEvents(lines).toList();
      final op = events[0] as LiveStreamOperator;
      expect(op.operatorId, 'abc');
      expect(op.versions, {'timetable': 3, 'places': 1, 'posts': 7});
      expect((events[1] as LiveStreamMe).hashes, {'access': 'a1', 'trips': 't1', 'follows': 'f1'});
      final route = events[2] as LiveStreamData;
      expect(route.topic, 'route:r1');
      expect(route.partial, isTrue);
      expect(route.removed, ['t9']);
      final gone = events[3] as LiveStreamGone;
      expect((gone.topic, gone.reason), ('trip:t2', 'trip_ended'));
    });

    test('a newer format version is skipped', () async {
      final events = await parseServerSentEvents(
        Stream.fromIterable(['event: route', 'data: {"v": 2, "trips": []}', '']),
      ).toList();
      expect(events, isEmpty);
    });
  });

  group('HTTP client', () {
    test('Bearer token, ETag with 304, 404 as null, errors as unavailable', () async {
      final seen = <http.BaseRequest>[];
      var calls = 0;
      final client = MockClient((req) async {
        seen.add(req);
        calls++;
        if (req.url.path.endsWith('/gone')) return http.Response('', 404);
        if (req.url.path.endsWith('/busy')) return http.Response('', 503, headers: {'retry-after': '7'});
        if (req.headers['If-None-Match'] == '"e1"') return http.Response('', 304);
        return http.Response(
          jsonEncode({'v': 1, 'access': 'map', 'trips': [tripView('t1')]}),
          200,
          headers: {'etag': '"e1"', 'content-type': 'application/json'},
        );
      });
      final engine = HttpEngineLive(baseUrl: 'http://engine.test/', token: ({bool force = false}) async => 'tok', client: client);

      final first = await engine.route('r1');
      expect(first!.access, 'map');
      expect(seen.first.url.toString(), 'http://engine.test/v1/live/routes/r1');
      expect(seen.first.headers['Authorization'], 'Bearer tok');
      // Unchanged: 304 gives the same trips.
      final second = await engine.route('r1');
      expect(second!.trips.single['id'], 't1');
      expect(seen[1].headers['If-None-Match'], '"e1"');
      expect(calls, 2);

      expect(await engine.route('gone'), isNull);
      await expectLater(
        engine.route('busy'),
        throwsA(isA<EngineUnavailable>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 7))),
      );
    });

    test('readable link: the code, a 404 with or without the operator, anything else is no answer', () async {
      final seen = <http.BaseRequest>[];
      final answers = [
        http.Response(jsonEncode({'v': 1, 'kind': 'stop', 'code': '5f11dww'}), 200),
        http.Response(
          jsonEncode({
            'error': 'not found',
            'operator': {'id': 'op1', 'slug': 'x', 'name': <String, String>{}},
          }),
          404,
        ),
        http.Response(jsonEncode({'error': 'not found'}), 404),
        http.Response('<html>', 404),
        http.Response(jsonEncode({'error': 'too many requests'}), 429, headers: {'retry-after': '9'}),
        http.Response(jsonEncode({'v': 2, 'code': '5f11dww'}), 200),
      ];
      final client = MockClient((req) async {
        seen.add(req);
        return answers[seen.length - 1];
      });
      final engine = HttpEngineLive(
        baseUrl: 'http://engine.test',
        token: ({bool force = false}) async => 'tok',
        client: client,
      );
      Future<({String? code, String? operatorId})> ask() =>
          engine.readableLink(stop: true, name: 'hotel-sakura', slug: 'lobby');
      expect(await ask(), (code: '5f11dww', operatorId: null));
      expect(seen.first.url.toString(), 'http://engine.test/v1/public/links/stops/hotel-sakura/lobby');
      expect(seen.first.headers.containsKey('Authorization'), isFalse);
      expect(await ask(), (code: null, operatorId: 'op1'));
      expect(await ask(), (code: null, operatorId: null));
      await expectLater(ask(), throwsA(isA<EngineUnavailable>()));
      await expectLater(ask(), throwsA(isA<EngineUnavailable>().having((e) => e.status, 'status', 429)));
      await expectLater(ask(), throwsA(isA<EngineUnavailable>()));
    });

    test('cancelling while connecting closes the response (no stream left open)', () async {
      final sent = Completer<void>();
      final respond = Completer<http.StreamedResponse>();
      var bodyCancelled = false;
      final client = _GateClient((req) {
        sent.complete();
        return respond.future;
      });
      final engine = HttpEngineLive(baseUrl: 'http://engine.test', token: ({bool force = false}) async => 'tok', client: client);
      final sub = engine.topicStream(const ['me']).listen((_) {});
      await sent.future;
      await sub.cancel();
      final body = StreamController<List<int>>(onCancel: () => bodyCancelled = true);
      respond.complete(http.StreamedResponse(body.stream, 200));
      await Future<void>.delayed(Duration.zero);
      expect(client.aborted, isTrue);
      expect(bodyCancelled, isTrue);
    });

    test('a refused token is refreshed on the next connection', () async {
      final forced = <bool>[];
      final engine = HttpEngineLive(
        baseUrl: 'http://engine.test',
        token: ({bool force = false}) async {
          forced.add(force);
          return 'tok';
        },
        client: MockClient((_) async => http.Response('', 401)),
      );
      await expectLater(
        engine.topicStream(const ['me'], freshToken: true).toList(),
        throwsA(isA<EngineUnavailable>().having((e) => e.unauthorized, 'unauthorized', isTrue)),
      );
      expect(forced, [true]);
    });

    test('the topic list is one encoded parameter; catalog versions by operator', () async {
      final seen = <Uri>[];
      final client = MockClient((req) async {
        seen.add(req.url);
        if (req.url.path.endsWith('/catalog-versions')) {
          return http.Response(
            jsonEncode({
              'v': 1,
              'operators': {
                'op-1': {'timetable': 2, 'places': 0, 'posts': 5},
              },
            }),
            200,
          );
        }
        return http.Response('', 404);
      });
      final engine = HttpEngineLive(baseUrl: 'http://engine.test', token: ({bool force = false}) async => 'tok', client: client);
      final events = await engine.topicStream(const ['me', 'operator:op-1', 'route:r1']).toList();
      expect(seen.single.path, '/v1/live/stream');
      expect(seen.single.query, 'topics=me%2Coperator%3Aop-1%2Croute%3Ar1');
      expect(seen.single.queryParameters['topics'], 'me,operator:op-1,route:r1');
      // No topic visible: a 404, not a stream.
      expect((events.single as LiveStreamEnd).reason, 'not_found');

      final versions = await engine.catalogVersions(const ['OP-2', 'op-1']);
      expect(seen.last.queryParameters['operators'], 'op-1,op-2');
      expect(versions, {
        'op-1': {'timetable': 2, 'places': 0, 'posts': 5},
      });
    });

    test('not signed in: no request', () async {
      var calls = 0;
      final engine = HttpEngineLive(
        baseUrl: 'http://engine.test',
        token: ({bool force = false}) async => null,
        client: MockClient((_) async {
          calls++;
          return http.Response('', 200);
        }),
      );
      await expectLater(engine.trip('t1'), throwsA(isA<EngineUnavailable>()));
      expect(calls, 0);
    });
  });

  group('overlay', () {
    test('status, stop events, off route and the live state', () {
      final at = DateTime.utc(2026, 11, 22, 22, 41);
      final json = overlayLiveTrip(
        _instance('t1'),
        tripView(
          't1',
          states: {1: 'departed', 2: 'approaching'},
          departed: {1: '2026-11-22T22:31:00.000Z'},
          etas: {2: '2026-11-22T22:43:00.000Z'},
          delayS: 180,
          lastSeenAt: '2026-11-22T22:40:50.000Z',
          vehicle: {'lon': 135.19, 'lat': 34.70, 'heading': 90, 'recordedAt': '2026-11-22T22:40:50.000Z'},
          access: 'map',
        ),
        receivedAt: at,
      );
      final i = TripInstance(json);
      expect(i.status, TripStatus.active);
      expect(i.eventAt(1)!.state, StopState.departed);
      expect(i.eventAt(1)!.departedAt, DateTime.utc(2026, 11, 22, 22, 31));
      expect(i.eventAt(2)!.eta, DateTime.utc(2026, 11, 22, 22, 43));
      expect(i.offRouteSince, isNull);
      expect(i.live!.delay, const Duration(minutes: 3));
      expect(i.live!.mapAccess, isTrue);
      expect(i.live!.vehicle!.lng, 135.19);
      expect(liveVehicle(i)!.position.lat, 34.70);

      // Off route: since when the bus was last seen, kept while it lasts.
      final off = TripInstance(
        overlayLiveTrip(json, tripView('t1', offRoute: true, lastSeenAt: '2026-11-22T22:42:00.000Z'), receivedAt: at),
      );
      expect(off.offRouteSince, DateTime.utc(2026, 11, 22, 22, 42));
      expect(off.live!.vehicle, isNull);
      final still = overlayLiveTrip(off.json, tripView('t1', offRoute: true, lastSeenAt: '2026-11-22T22:45:00.000Z'), receivedAt: at);
      expect(TripInstance(still).offRouteSince, DateTime.utc(2026, 11, 22, 22, 42));
    });
  });

  group('topic feed', () {
    TopicFeed feedOf(FakeEngine engine, List<LiveStreamEvent> got) =>
        TopicFeed(engine: engine, onEvent: got.add, clock: DateTime.now, random: _NoJitter());

    test('reconnects after token_expired and a dropped connection; not_found waits for other topics', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final got = <LiveStreamEvent>[];
        final feed = feedOf(engine, got)
          ..setTopics(const ['me', 'route:r1'])
          ..start();
        async.flushMicrotasks();
        expect(engine.streams, hasLength(1));
        engine.streams[0].add(LiveStreamData([tripView('t1')], topic: 'route:r1'));
        async.flushMicrotasks();
        expect(feed.connected, isTrue);
        engine.streams[0].add(const LiveStreamEnd('token_expired'));
        async.elapse(const Duration(seconds: 1));
        expect(got, hasLength(1));
        expect(engine.streams, hasLength(2));
        // The reconnect refreshes the session first.
        expect(engine.freshTokens, [false, true]);

        // Dropped without an end event: after the retry delay.
        engine.streams[1].add(const LiveStreamRetry(Duration(seconds: 3)));
        engine.streams[1].add(const LiveStreamMe({'access': 'a'}));
        engine.streams[1].close();
        async.elapse(const Duration(seconds: 2));
        expect(engine.streams, hasLength(2));
        async.elapse(const Duration(seconds: 1));
        expect(engine.streams, hasLength(3));

        // No topic visible: told once, then quiet until the list changes.
        engine.streams[2].add(const LiveStreamEnd('not_found'));
        async.elapse(const Duration(minutes: 5));
        expect(got.last, isA<LiveStreamEnd>());
        expect(engine.streams, hasLength(3));
        feed.setTopics(const ['me']);
        async.flushMicrotasks();
        expect(engine.streams, hasLength(4));
        feed.pause();
      });
    });

    test('errors back off with jitter, up to a few minutes; pause closes the stream', () {
      fakeAsync((async) {
        final engine = FakeEngine()..error = const EngineUnavailable('down');
        final feed = TopicFeed(engine: engine, onEvent: (_) {}, clock: DateTime.now, random: _MaxJitter())
          ..setTopics(const ['me'])
          ..start();
        async.flushMicrotasks();
        expect(feed.attempts, 1);
        // 5 s, +20 %.
        expect(feed.scheduled, const Duration(seconds: 6));
        async.elapse(const Duration(seconds: 6));
        expect(feed.attempts, 2);
        expect(feed.scheduled, const Duration(seconds: 12));
        for (var i = 0; i < 10; i++) {
          async.elapse(feed.scheduled!);
        }
        expect(feed.scheduled, TopicFeed.maxBackoff * 1.2);
        final attempts = feed.attempts;
        feed.pause();
        async.elapse(const Duration(minutes: 10));
        expect(feed.attempts, attempts);
        engine.error = null;
        feed.start();
        async.flushMicrotasks();
        expect(feed.attempts, attempts + 1);
        expect(engine.streams.last.hasListener, isTrue);
        feed.pause();
        expect(engine.streams.last.hasListener, isFalse);
      });
    });

    test('new topics: the new stream opens, the old one closes once the new one delivers', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final got = <LiveStreamEvent>[];
        final feed = feedOf(engine, got)
          ..setTopics(const ['me', 'route:r1'])
          ..start();
        async.flushMicrotasks();
        engine.streams[0].add(const LiveStreamMe({'access': 'a'}));
        async.flushMicrotasks();
        // The same topics in another order: no new stream.
        feed.setTopics(const ['route:r1', 'me']);
        expect(engine.streams, hasLength(1));

        feed.setTopics(const ['me', 'route:r1', 'route:r2']);
        async.flushMicrotasks();
        expect(engine.streams, hasLength(2));
        expect(engine.topicLists.last, ['me', 'route:r1', 'route:r2']);
        // Until the new one delivers, the old one stays and its data counts.
        expect(engine.streams[0].hasListener, isTrue);
        engine.streams[0].add(LiveStreamData([tripView('t1')], topic: 'route:r1'));
        async.flushMicrotasks();
        expect(got, hasLength(2));
        engine.streams[1].add(const LiveStreamMe({'access': 'a'}));
        async.flushMicrotasks();
        expect(engine.streams[0].hasListener, isFalse);
        expect(engine.streams[1].hasListener, isTrue);
        expect(feed.connected, isTrue);
        feed.pause();
      });
    });

    test('two changes in a row: the delivering stream stays, the one that never delivered goes', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final feed = feedOf(engine, [])
          ..setTopics(const ['me'])
          ..start();
        async.flushMicrotasks();
        engine.streams[0].add(const LiveStreamMe({'access': 'a'}));
        async.flushMicrotasks();
        feed.setTopics(const ['me', 'route:r1']);
        async.flushMicrotasks();
        feed.setTopics(const ['me', 'route:r1', 'route:r2']);
        async.flushMicrotasks();
        expect(engine.streams, hasLength(3));
        expect(engine.streams[0].hasListener, isTrue, reason: 'still the one that delivers');
        expect(engine.streams[1].hasListener, isFalse);
        expect(engine.streams[2].hasListener, isTrue);
        engine.streams[2].add(const LiveStreamMe({'access': 'a'}));
        async.flushMicrotasks();
        expect(engine.streams[0].hasListener, isFalse);
        feed.pause();
      });
    });

    test('429: waits at least as long as asked and longer each time; new topics do not skip the wait', () {
      fakeAsync((async) {
        final clock = async.getClock(DateTime.utc(2026, 11, 23));
        final engine = FakeEngine()
          ..error = const EngineUnavailable('too many', retryAfter: Duration(seconds: 30), status: 429);
        final feed = TopicFeed(engine: engine, onEvent: (_) {}, clock: clock.now, random: _NoJitter())
          ..setTopics(const ['me'])
          ..start();
        async.flushMicrotasks();
        expect(feed.attempts, 1);
        // Retry-After 30 s beats the first backoff (5 s); +10 % at most.
        expect(feed.scheduled, const Duration(seconds: 33));
        feed.setTopics(const ['me', 'route:r1']);
        async.flushMicrotasks();
        expect(feed.attempts, 1, reason: 'new topics wait too');
        async.elapse(const Duration(seconds: 33));
        expect(feed.attempts, 2);
        expect(engine.topicLists.last, ['me', 'route:r1']);
        // Backoff grows past Retry-After: 5, 10, 20, 40 s.
        for (var i = 0; i < 2; i++) {
          async.elapse(feed.scheduled!);
        }
        expect(feed.attempts, 4);
        expect(feed.scheduled, const Duration(seconds: 44));
        feed.pause();
      });
    });

    test('a list that found no topic is tried again on return to the foreground', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final feed = feedOf(engine, [])
          ..setTopics(const ['me', 'route:r1'])
          ..start();
        async.flushMicrotasks();
        engine.streams[0].add(const LiveStreamEnd('not_found'));
        async.elapse(const Duration(minutes: 5));
        expect(engine.streams, hasLength(1));
        feed
          ..pause()
          ..start();
        async.flushMicrotasks();
        expect(engine.streams, hasLength(2));
        feed.pause();
      });
    });
  });

  group('app state', () {
    testWidgets('refresh lays the engine state over Supabase; falls back when it is down', (tester) async {
      final api = FakeApi(
        joined: true,
        instances: [_instance('i1', tripId: trip0730)],
      );
      final engine = FakeEngine()
        ..routes[routeId] = [
          tripView('i1', states: {1: 'departed'}, etas: {2: '2026-11-22T22:43:00.000Z'}),
        ];
      final state = await pumpApp(tester, api: api, engine: engine);
      expect(engine.calls, contains('route:$routeId'));
      final i = state.instances.single;
      expect(i.status, TripStatus.active);
      expect(i.eventAt(1)!.state, StopState.departed);
      expect(i.live, isNotNull);

      // Engine down: the Supabase rows as they are.
      engine.error = const EngineUnavailable('down');
      await tester.runAsync(state.refresh);
      expect(state.instances.single.status, TripStatus.planned);
      expect(state.instances.single.live, isNull);
    });

    testWidgets('one stream with the routes of the device; an unknown trip refreshes', (tester) async {
      final api = FakeApi(joined: true, instances: [_instance('i1', tripId: trip0730)]);
      final engine = FakeEngine()..routes[routeId] = [tripView('i1')];
      final state = await pumpApp(tester, api: api, engine: engine);
      // The app's one stream, from the start: its own data, its route and
      // its operator.
      expect(engine.topicLists.single, ['me', 'route:$routeId', 'operator:$opId']);
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
      // The route is on the stream already: no other.
      expect(engine.streams, hasLength(1));
      final stream = engine.streams.single;

      final catalogCalls = api.catalogCalls;
      final tripCalls = api.tripCalls;
      engine.routes[routeId] = [tripView('i1', states: {1: 'departed', 2: 'arrived'})];
      stream.add(LiveStreamData([
        tripView('i1', states: {1: 'departed', 2: 'arrived'}),
        tripView('i-new'),
      ], topic: 'route:$routeId'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(state.instances.single.eventAt(2)!.state, StopState.arrived);
      expect(state.liveAt, isNotNull);
      // The unknown trip: the trips once more, not the catalog.
      expect(api.tripCalls, tripCalls + 1);
      expect(api.catalogCalls, catalogCalls);

      // A refresh that read the engine before a stream update keeps the
      // update; one that cannot reach the engine keeps the stream's state.
      engine.routes[routeId] = [tripView('i1', states: {1: 'departed'})];
      stream.add(LiveStreamData([tripView('i1', states: {1: 'departed', 2: 'departed', 3: 'arrived'})], topic: 'route:$routeId'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      engine.error = const EngineUnavailable('down');
      await tester.runAsync(state.refresh);
      expect(state.instances.single.eventAt(3)!.state, StopState.arrived);
      expect(state.instances.single.live, isNotNull);
      engine.error = null;

      // Closing the screen leaves the app's stream as it is.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(stream.hasListener, isTrue);
      expect(engine.streams, hasLength(1));
      state.paused();
      expect(stream.hasListener, isFalse, reason: 'closed in the background');
    });
  });
}

/// A client whose send waits for the test, and that notes an abort.
class _GateClient extends http.BaseClient {
  _GateClient(this.onSend);
  final Future<http.StreamedResponse> Function(http.BaseRequest) onSend;
  bool aborted = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request is http.Abortable) {
      request.abortTrigger?.then((_) => aborted = true);
    }
    return onSend(request);
  }
}

/// No jitter: the middle of the range, every delay as the rule says.
class _NoJitter implements Random {
  @override
  double nextDouble() => 0.5;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

/// The most jitter: every delay 20 % longer.
class _MaxJitter extends _NoJitter {
  @override
  double nextDouble() => 1.0;
}
