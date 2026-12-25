// Route channels on Centrifugo (rider-app#169, server#312): the live part
// of routes from channels, joined with the trips; tokens and their refresh;
// a server-side unsubscribe; the fallback to the topic stream; hidden
// screens.
import 'dart:async';
import 'dart:convert';

import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/live_streams.dart';
import 'package:buspilot_rider/src/state/route_channels.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_channels.dart';
import 'fakes/fake_engine.dart';

const _other = 'e0000000-0000-4000-8000-000000000002';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const route = LiveTarget.route(routeId);

  late FakeEngine engine;
  late FakeChannels channels;
  late List<Json> views;
  late List<String> gone;

  LiveStreams make(FakeAsync async) {
    final start = DateTime.utc(2026, 12, 21, 3);
    return LiveStreams(
      engine: engine,
      channels: channels.open,
      clock: () => start.add(async.elapsed),
      onData: views.addAll,
      onGone: gone.add,
    )..open();
  }

  Json live(List<String> ids) => {
    'v': 1,
    'part': 'live',
    'access': 'eta',
    'trips': [for (final id in ids) tripView(id)],
  };

  setUp(() {
    engine = FakeEngine()
      ..channelAnswer = const ChannelTokens(url: 'wss://engine.example.org/connection/websocket', connection: 'c', routes: {})
      ..channelRoutes[routeId] = 'route:r1_a'
      ..channelRoutes[_other] = 'route:r2_a';
    channels = FakeChannels();
    views = [];
    gone = [];
  });

  test('routes go on channels: one token request, a subscription each, the stream without them', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      streams.watch(const LiveTarget.route(_other));
      async.flushMicrotasks();
      expect(channels.conns, hasLength(1));
      expect(channels.last.url, 'wss://engine.example.org/connection/websocket');
      expect(channels.last.open.keys, {'route:r1_a', 'route:r2_a'});
      expect(engine.tokenCalls.last.routes.toSet(), {routeId, _other});
      expect(streams.topics, ['me']);
      expect(engine.topicLists.last, ['me']);
      streams.clear();
    });
  });

  test('a publication is the route live part: its trips, joined by id, and not asked by the refresh', () {
    fakeAsync((async) {
      final streams = make(async);
      final catalog = Catalog(demoCatalog());
      streams.update(catalog, const []);
      streams.watch(route);
      async.flushMicrotasks();
      final sub = channels.last.open['route:r1_a']!;
      channels.last.up();
      expect(streams.streaming(route), isFalse, reason: 'nothing delivered yet');

      sub.onData(live(['t1', 't2']));
      expect([for (final v in views) v['id']], ['t1', 't2']);
      expect(streams.streaming(route), isTrue);

      // The next publication lists the trips around now: t1 left.
      sub.onData(live(['t2', 't3']));
      late EngineRound round;
      unawaited(streams.ask(catalog, const []).then((r) => round = r));
      async.elapse(Duration.zero);
      expect(round.streamedRoutes, {routeId});
      expect(round.listed[routeId], {'t2', 't3'});
      expect(engine.calls, isNot(contains('route:$routeId')));

      // A trip the app does not know yet loads with the trips once.
      final (instances, unknown) = streams.apply([tripView('t9')], const [], DateTime.utc(2026, 12, 21, 3));
      expect(instances, isEmpty);
      expect(unknown, isTrue);
      streams.clear();
    });
  });

  test('an imported route (server#47): on a channel by its ref, its runs kept apart from the trips', () {
    fakeAsync((async) {
      const ref = '1700000000000-Toyama:Route%20A';
      engine.channelRoutes[ref] = 'route:imported_a';
      final streams = make(async);
      streams.watch(const LiveTarget.route(ref));
      async.flushMicrotasks();
      expect(engine.tokenCalls.last.routes, [ref]);
      final sub = channels.last.open['route:imported_a']!;
      channels.last.up();
      sub.onData(live(['a', 'b']));
      expect(streams.streaming(const LiveTarget.route(ref)), isTrue);
      expect([for (final v in streams.routeViews(ref)) v['id']], ['a', 'b']);
      // A publication is the whole route.
      sub.onData(live(['b']));
      expect([for (final v in streams.routeViews(ref)) v['id']], ['b']);
      expect(views, isEmpty);
      streams.clear();
      expect(streams.routeViews(ref), isEmpty);
    });
  });

  test('no Centrifugo (404): the routes stay on the stream, asked again after an hour', () {
    fakeAsync((async) {
      engine.channelAnswer = null;
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      expect(channels.conns, isEmpty);
      expect(streams.topics, ['me', route.topic]);
      expect(engine.tokenCalls, hasLength(1));

      async.elapse(RouteChannels.offFor - const Duration(minutes: 1));
      expect(engine.tokenCalls, hasLength(1));
      async.elapse(const Duration(minutes: 1));
      expect(engine.tokenCalls, hasLength(2));
      expect(streams.topics, ['me', route.topic]);
      streams.clear();
    });
  });

  test('tokens cannot be had: the routes on the stream until a retry works', () {
    fakeAsync((async) {
      engine.channelError = const EngineUnavailable('HTTP 503', status: 503);
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      expect(streams.topics, ['me', route.topic]);

      engine.channelError = null;
      async.elapse(const Duration(seconds: 7));
      expect(channels.conns, hasLength(1));
      expect(streams.topics, ['me']);
      expect(engine.topicLists.last, ['me']);
      streams.clear();
    });
  });

  test('not connected for 10 s: the routes go back on the stream; connected again: off it', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      async.elapse(RouteChannels.connectGrace - const Duration(seconds: 1));
      expect(streams.topics, ['me']);
      async.elapse(const Duration(seconds: 1));
      expect(streams.topics, ['me', route.topic]);
      expect(engine.topicLists.last, ['me', route.topic]);

      channels.last.up();
      expect(streams.topics, ['me']);
      channels.last.open['route:r1_a']!.onData(live(['t1']));
      expect(streams.streaming(route), isTrue);

      // A lost connection: not streamed meanwhile, back on the stream later.
      channels.last.up(false);
      expect(streams.streaming(route), isFalse);
      async.elapse(RouteChannels.connectGrace);
      expect(streams.topics, ['me', route.topic]);
      streams.clear();
    });
  });

  test('the connection token is refused: the routes go back on the stream', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      channels.last.up();
      channels.last.onClosed();
      expect(channels.last.closed, isTrue);
      expect(streams.topics, ['me', route.topic]);
      streams.clear();
    });
  });

  test('the server unsubscribes a route that is no longer visible: it is gone', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      channels.last.up();
      final sub = channels.last.open['route:r1_a']!;
      sub.onData(live(['t1']));

      engine.channelRoutes.remove(routeId);
      sub.onUnsubscribed();
      async.flushMicrotasks();
      expect(engine.tokenCalls.last.force, isFalse, reason: 'no session refresh');
      expect(gone, ['not_found']);
      expect(streams.streaming(route), isFalse);
      expect(streams.topics, ['me'], reason: 'gone until the foreground again');
      expect(channels.last.open, isEmpty);
      streams.clear();
    });
  });

  test('the server unsubscribes a route now on another channel: subscribed to that one', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      channels.last.up();
      final old = channels.last.open['route:r1_a']!;

      engine.channelRoutes[routeId] = 'route:r1_b';
      old.onUnsubscribed();
      async.flushMicrotasks();
      expect(channels.last.open.keys, ['route:r1_b']);
      expect(gone, isEmpty);

      // The old channel's late publications are not used.
      old.onData(live(['old']));
      expect(views, isEmpty);
      channels.last.open['route:r1_b']!.onData(live(['t1']));
      expect([for (final v in views) v['id']], ['t1']);
      streams.clear();
    });
  });

  test('unsubscribed again and again: subscribed at most once a minute', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      channels.last.open['route:r1_a']!.onUnsubscribed();
      async.flushMicrotasks();
      final calls = engine.tokenCalls.length;
      channels.last.open['route:r1_a']!.onUnsubscribed();
      async.flushMicrotasks();
      expect(engine.tokenCalls, hasLength(calls));
      async.elapse(RouteChannels.revokeHold);
      expect(engine.tokenCalls, hasLength(calls + 1));
      expect(channels.last.open.keys, ['route:r1_a']);
      streams.clear();
    });
  });

  test('token refresh: a new token on the same channel; another channel ends this subscription', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      final sub = channels.last.open['route:r1_a']!;

      String? token;
      unawaited(sub.getToken().then((t) => token = t));
      async.flushMicrotasks();
      expect(token, 'tok:route:r1_a');
      expect(engine.tokenCalls.last.force, isFalse, reason: 'no session refresh');

      String? connection;
      unawaited(channels.last.getToken().then((t) => connection = t));
      async.flushMicrotasks();
      expect(connection, 'c');

      engine.channelRoutes[routeId] = 'route:r1_b';
      token = 'unset';
      unawaited(sub.getToken().then((t) => token = t));
      async.flushMicrotasks();
      expect(token, isNull);
      expect(sub.cancelled, isTrue);
      expect(channels.last.open.keys, ['route:r1_b']);
      streams.clear();
    });
  });

  test('a restarted engine says resubscribe: new tokens and channels, no data', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      final calls = engine.tokenCalls.length;
      engine.channelRoutes[routeId] = 'route:r1_new';
      channels.last.open['route:r1_a']!.onData({'v': 1, 'resubscribe': true});
      async.flushMicrotasks();
      expect(engine.tokenCalls, hasLength(calls + 1));
      expect(engine.tokenCalls.last.force, isFalse, reason: 'no session refresh');
      expect(channels.last.open.keys, ['route:r1_new']);
      expect(views, isEmpty);
      streams.clear();
    });
  });

  test('a route added while tokens are asked is not taken for gone', () {
    fakeAsync((async) {
      final gate = engine.tokenGate = Completer<void>();
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      streams.watch(const LiveTarget.route(_other));
      async.flushMicrotasks();
      engine.tokenGate = null;
      gate.complete();
      async.flushMicrotasks();
      expect(gone, isEmpty);
      expect(channels.last.open.keys.toSet(), {'route:r1_a', 'route:r2_a'});
      streams.clear();
    });
  });

  test('a covered route screen leaves its channel after the grace time, and comes back at once', () {
    fakeAsync((async) {
      final streams = make(async);
      final watch = streams.watch(route);
      async.flushMicrotasks();
      final sub = channels.last.open['route:r1_a']!;
      watch.covered(true);
      async.elapse(LiveStreams.coverGrace);
      expect(sub.cancelled, isTrue);

      watch.covered(false);
      async.flushMicrotasks();
      expect(channels.last.open.keys, ['route:r1_a']);
      watch.cancel();
      expect(channels.last.open, isEmpty);
      streams.clear();
    });
  });

  test('background closes the connection; the foreground connects with fresh tokens', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      final first = channels.last;
      final calls = engine.tokenCalls.length;
      streams.pause();
      expect(first.closed, isTrue);
      expect(first.open, isEmpty);

      streams.resume();
      async.flushMicrotasks();
      expect(channels.conns, hasLength(2));
      expect(engine.tokenCalls, hasLength(calls + 1));
      expect(channels.last.open.keys, ['route:r1_a']);
      streams.clear();
    });
  });

  test('routes known before the app opens go on channels, not the stream', () {
    fakeAsync((async) {
      final start = DateTime.utc(2026, 12, 21, 3);
      final streams = LiveStreams(
        engine: engine,
        channels: channels.open,
        clock: () => start.add(async.elapsed),
        onData: views.addAll,
        onGone: gone.add,
      );
      // As AppState starts: the device's routes first, then open.
      streams.update(Catalog(demoCatalog()), const []);
      streams.open();
      async.flushMicrotasks();
      expect(engine.topicLists.last.where((t) => t.startsWith('route:')), isEmpty);
      expect(channels.last.open.keys, contains('route:r1_a'));
      streams.clear();
    });
  });

  test('resubscribe and no tokens yet: not streamed meanwhile, asked again until they come', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      channels.last.up();
      final sub = channels.last.open['route:r1_a']!;
      sub.onData(live(['t1']));
      expect(streams.streaming(route), isTrue);

      engine.channelError = const EngineUnavailable('HTTP 503', status: 503);
      sub.onData({'v': 1, 'resubscribe': true});
      async.flushMicrotasks();
      expect(streams.streaming(route), isFalse, reason: 'the old channel stays quiet: the poll asks');
      expect(streams.topics, ['me'], reason: 'the connection works');

      engine
        ..channelError = null
        ..channelRoutes[routeId] = 'route:r1_new';
      async.elapse(const Duration(seconds: 7));
      expect(channels.last.open.keys, ['route:r1_new']);
      streams.clear();
    });
  });

  test('revoked and no tokens: asked again with backoff', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      engine.channelError = const EngineUnavailable('timeout');
      channels.last.open['route:r1_a']!.onUnsubscribed();
      async.flushMicrotasks();
      expect(channels.last.open, isEmpty);
      engine.channelError = null;
      async.elapse(const Duration(seconds: 7));
      expect(channels.last.open.keys, ['route:r1_a']);
      streams.clear();
    });
  });

  test('no Centrifugo, then background and back within the hour: still off, asked when the hour is over', () {
    fakeAsync((async) {
      engine.channelAnswer = null;
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      async.elapse(const Duration(minutes: 30));
      streams
        ..pause()
        ..resume();
      async.flushMicrotasks();
      expect(engine.tokenCalls, hasLength(1));
      expect(streams.topics, ['me', route.topic]);

      engine.channelAnswer = const ChannelTokens(url: 'wss://engine.example.org/connection/websocket', connection: 'c', routes: {});
      async.elapse(const Duration(minutes: 30));
      expect(engine.tokenCalls, hasLength(2));
      expect(channels.last.open.keys, ['route:r1_a']);
      expect(streams.topics, ['me']);
      streams.clear();
    });
  });

  test('a gone route is reported once and not asked for again', () {
    fakeAsync((async) {
      engine.channelRoutes.remove(routeId);
      final streams = make(async);
      streams.watch(route);
      streams.watch(const LiveTarget.route(_other));
      async.flushMicrotasks();
      expect(gone, ['not_found']);
      final calls = engine.tokenCalls.length;

      // Another route is revoked: its request leaves the gone one out.
      channels.last.open['route:r2_a']!.onUnsubscribed();
      async.flushMicrotasks();
      expect(gone, ['not_found']);
      expect(engine.tokenCalls, hasLength(calls + 1));
      expect(engine.tokenCalls.last.routes, [_other]);
      streams.clear();
    });
  });

  test('all routes left while tokens were asked: no connection is opened', () {
    fakeAsync((async) {
      final gate = engine.tokenGate = Completer<void>();
      final streams = make(async);
      final watch = streams.watch(route);
      async.flushMicrotasks();
      watch.cancel();
      engine.tokenGate = null;
      gate.complete();
      async.flushMicrotasks();
      expect(channels.conns, isEmpty);
      streams.clear();
    });
  });

  test('a token refresh that joins a request under way gets its token', () {
    fakeAsync((async) {
      final streams = make(async);
      streams.watch(route);
      async.flushMicrotasks();
      final sub = channels.last.open['route:r1_a']!;
      // A request for another route alone is under way.
      final gate = engine.tokenGate = Completer<void>();
      streams.watch(const LiveTarget.route(_other));
      async.flushMicrotasks();
      Object? error;
      String? token = 'unset';
      unawaited(sub.getToken().then((t) => token = t, onError: (Object e) => error = e));
      engine.tokenGate = null;
      gate.complete();
      async.flushMicrotasks();
      // Asked with both routes, as the first request did: a token.
      expect(error, isNull);
      expect(token, 'tok:route:r1_a');
      expect(sub.cancelled, isFalse);
      streams.clear();
    });
  });

  group('the token request', () {
    HttpEngineLive make(Future<http.Response> Function(http.Request req) answer) => HttpEngineLive(
      baseUrl: 'https://engine.example.org/',
      token: ({bool force = false}) async => force ? 'fresh' : 'jwt',
      client: MockClient(answer),
    );

    test('asks for every route in one request and reads the answer', () async {
      late http.Request seen;
      final live = make((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'url': 'wss://engine.example.org/connection/websocket',
            'connection': 'conn',
            'expiresAt': '2026-12-21T03:10:00.000Z',
            'routes': {
              routeId: {'channel': 'route:r1_a', 'token': 'sub1'},
              'broken': {'channel': 1},
            },
          }),
          200,
        );
      });
      final t = (await live.channelTokens([routeId, _other], force: true))!;
      expect(seen.url.path, '/v1/live/centrifugo/token');
      expect(seen.url.queryParameters['routes'], '$routeId,$_other');
      expect(seen.headers['Authorization'], 'Bearer fresh');
      expect(t.url, 'wss://engine.example.org/connection/websocket');
      expect(t.connection, 'conn');
      expect(t.expiresAt, DateTime.utc(2026, 12, 21, 3, 10));
      expect(t.routes.keys, [routeId]);
      expect(t.routes[routeId]!.token, 'sub1');
    });

    test('404: no Centrifugo; other failures and odd answers: unavailable', () async {
      expect(await make((_) async => http.Response('{"error":"not configured"}', 404)).channelTokens([routeId]), isNull);
      for (final res in [
        http.Response('', 503),
        http.Response('not json', 200),
        http.Response(jsonEncode({'url': 'https://x', 'connection': 'c', 'routes': {}}), 200),
      ]) {
        await expectLater(make((_) async => res).channelTokens([routeId]), throwsA(isA<EngineUnavailable>()));
      }
      final refused = make((_) async => http.Response('', 401));
      await expectLater(
        refused.channelTokens([routeId]),
        throwsA(isA<EngineUnavailable>().having((e) => e.unauthorized, 'unauthorized', isTrue)),
      );
    });
  });

  test('without channels the routes stay on the stream (tests, builds without them)', () {
    fakeAsync((async) {
      final streams = LiveStreams(engine: engine, clock: DateTime.now, onData: (_) {}, onGone: (_) {})..open();
      streams.watch(route);
      async.flushMicrotasks();
      expect(streams.topics, ['me', route.topic]);
      expect(engine.tokenCalls, isEmpty);
      streams.clear();
    });
  });
}
