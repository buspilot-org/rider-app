import 'dart:async';
import 'dart:convert';

import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/live_feed.dart';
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

    test('cancelling while connecting closes the response (no stream left open)', () async {
      final sent = Completer<void>();
      final respond = Completer<http.StreamedResponse>();
      var bodyCancelled = false;
      final client = _GateClient((req) {
        sent.complete();
        return respond.future;
      });
      final engine = HttpEngineLive(baseUrl: 'http://engine.test', token: ({bool force = false}) async => 'tok', client: client);
      final sub = engine.stream(const LiveTarget.route('r1')).listen((_) {});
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
        engine.stream(const LiveTarget.trip('t1'), freshToken: true).toList(),
        throwsA(isA<EngineUnavailable>().having((e) => e.unauthorized, 'unauthorized', isTrue)),
      );
      expect(forced, [true]);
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

  group('feed', () {
    test('reconnects after token_expired and a dropped connection, stops on not_found', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final data = <List<Json>>[];
        final gone = <String>[];
        final feed = LiveFeed(
          engine: engine,
          target: const LiveTarget.route('r1'),
          onData: data.add,
          onGone: gone.add,
        )..start();
        async.flushMicrotasks();
        expect(engine.streams, hasLength(1));
        engine.streams[0].add(LiveStreamData([tripView('t1')]));
        engine.streams[0].add(const LiveStreamEnd('token_expired'));
        async.elapse(const Duration(seconds: 1));
        expect(data, hasLength(1));
        expect(engine.streams, hasLength(2));
        // The reconnect refreshes the session first.
        expect(engine.freshTokens, [false, true]);

        // Dropped without an end event: after the retry delay.
        engine.streams[1].add(const LiveStreamRetry(Duration(seconds: 3)));
        engine.streams[1].add(LiveStreamData([tripView('t1')]));
        engine.streams[1].close();
        async.elapse(const Duration(seconds: 2));
        expect(engine.streams, hasLength(2));
        async.elapse(const Duration(seconds: 1));
        expect(engine.streams, hasLength(3));

        engine.streams[2].add(const LiveStreamEnd('not_found'));
        async.elapse(const Duration(minutes: 5));
        expect(gone, ['not_found']);
        expect(engine.streams, hasLength(3));
        expect(feed.running, isFalse);
      });
    });

    test('errors back off, pause closes the stream', () {
      fakeAsync((async) {
        final engine = FakeEngine()..error = const EngineUnavailable('down');
        final feed = LiveFeed(engine: engine, target: const LiveTarget.trip('t1'), onData: (_) {}, onGone: (_) {})
          ..start();
        async.elapse(const Duration(seconds: 1));
        expect(feed.attempts, 1);
        async.elapse(const Duration(seconds: 5));
        expect(feed.attempts, 2);
        async.elapse(const Duration(seconds: 8));
        expect(feed.attempts, 2); // 10 s now
        async.elapse(const Duration(seconds: 1));
        expect(feed.attempts, 3);
        feed.pause();
        async.elapse(const Duration(minutes: 5));
        expect(feed.attempts, 3);
        engine.error = null;
        feed.start();
        async.flushMicrotasks();
        expect(feed.attempts, 4);
        expect(engine.streams.last.hasListener, isTrue);
        feed.pause();
        expect(engine.streams.last.hasListener, isFalse);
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

    testWidgets('the route screen streams while open; an unknown trip refreshes', (tester) async {
      final api = FakeApi(joined: true, instances: [_instance('i1', tripId: trip0730)]);
      final engine = FakeEngine()..routes[routeId] = [tripView('i1')];
      final state = await pumpApp(tester, api: api, engine: engine);
      await tester.tap(find.text('Morning route A'));
      await tester.pumpAndSettle();
      expect(engine.calls, contains('stream:/v1/live/routes/$routeId'));
      final stream = engine.streams.single;

      final catalogCalls = api.catalogCalls;
      final tripCalls = api.tripCalls;
      engine.routes[routeId] = [tripView('i1', states: {1: 'departed', 2: 'arrived'})];
      stream.add(LiveStreamData([
        tripView('i1', states: {1: 'departed', 2: 'arrived'}),
        tripView('i-new'),
      ]));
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
      stream.add(LiveStreamData([tripView('i1', states: {1: 'departed', 2: 'departed', 3: 'arrived'})]));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      engine.error = const EngineUnavailable('down');
      await tester.runAsync(state.refresh);
      expect(state.instances.single.eventAt(3)!.state, StopState.arrived);
      expect(state.instances.single.live, isNotNull);
      engine.error = null;

      // Closing the screen closes the stream.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(stream.hasListener, isFalse);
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
