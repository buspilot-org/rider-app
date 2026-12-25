import 'dart:async';

import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/publisher_notices.dart';

/// In-memory engine: route views per route id, and streams the test feeds.
class FakeEngine implements EngineLive {
  /// route id → trip views; a missing route answers 404 (null).
  final Map<String, List<Json>> routes = {};

  /// Route or stop ref → its publisher's raw notices.
  final Map<String, List<Json>> notices = {};

  /// trip id → trip view.
  final Map<String, Json> trips = {};

  /// Thrown by every request (engine not reachable).
  Object? error;

  final calls = <String>[];

  /// One controller per stream connection, newest last.
  final streams = <StreamController<LiveStreamEvent>>[];

  @override
  Future<LiveRoute?> route(String routeId) async {
    calls.add('route:$routeId');
    if (error != null) throw error!;
    final t = routes[routeId];
    return t == null ? null : LiveRoute(access: 'eta', trips: t, notices: parseNotices(notices[routeId]));
  }

  @override
  Future<Json?> trip(String tripInstanceId) async {
    calls.add('trip:$tripInstanceId');
    if (error != null) throw error!;
    return trips[tripInstanceId];
  }

  /// Stops whose requests fail.
  final down = <String>{};

  /// Stop ref → the arrivals there; a missing stop answers 404 (null).
  final Map<String, List<Json>> stops = {};

  @override
  Future<LiveStop?> stop(String stopId) async {
    calls.add('stop:$stopId');
    if (error != null) throw error!;
    if (down.contains(stopId)) throw const EngineUnavailable('down');
    final arrivals = stops[stopId];
    return arrivals == null ? null : LiveStop(arrivals: arrivals, notices: parseNotices(notices[stopId]));
  }

  /// Public code → operator id the public 404 names.
  final Map<String, String> endedLinks = {};

  @override
  Future<String?> endedLinkOperator({required bool stop, required String code}) async {
    calls.add('ended:${stop ? 's' : 'r'}/$code');
    return endedLinks[code];
  }

  /// `s/<name>/<slug>` → the code; [readableOperators] by name for the
  /// `404`. Unknown: neither.
  final Map<String, String> readable = {};
  final Map<String, String> readableOperators = {};

  @override
  Future<({String? code, String? operatorId})> readableLink({
    required bool stop,
    required String name,
    required String slug,
  }) async {
    final path = '${stop ? 's' : 'r'}/$name/$slug';
    calls.add('readable:$path');
    if (error != null) throw error!;
    final code = readable[path];
    return (
      code: code,
      operatorId: code == null ? readableOperators[name] : null,
    );
  }

  /// Route ref → its shapes; a missing route answers 404 (none).
  final Map<String, List<RouteShape>> shapes = {};

  @override
  Future<List<RouteShape>> routeShapes(String routeRef) async {
    calls.add('shapes:$routeRef');
    if (error != null) throw error!;
    return shapes[routeRef] ?? const [];
  }

  /// The answer of `channelTokens` (null: no Centrifugo, `404`); routes
  /// not in [channelRoutes] are left out.
  ChannelTokens? channelAnswer;

  /// route id → channel name.
  final Map<String, String> channelRoutes = {};

  /// Thrown by `channelTokens` only.
  Object? channelError;

  /// Routes and force of each token request.
  final tokenCalls = <({List<String> routes, bool force})>[];

  /// While set, token requests wait for it.
  Completer<void>? tokenGate;

  @override
  Future<ChannelTokens?> channelTokens(List<String> routeIds, {bool force = false}) async {
    tokenCalls.add((routes: List.of(routeIds), force: force));
    await tokenGate?.future;
    if (channelError ?? error case final e?) throw e;
    final a = channelAnswer;
    if (a == null) return null;
    return ChannelTokens(
      url: a.url,
      connection: a.connection,
      routes: {
        for (final id in routeIds)
          if (channelRoutes[id] case final ch?) id: (channel: ch, token: 'tok:$ch'),
      },
    );
  }

  bool cacheCleared = false;

  /// freshToken of each stream connection.
  final freshTokens = <bool>[];

  @override
  void clearCache() => cacheCleared = true;

  /// Operator id → catalog versions (`GET /v1/live/catalog-versions`);
  /// an operator not here is left out, as a hidden one.
  final Map<String, Map<String, int>> versions = {};

  @override
  Future<Map<String, Map<String, int>>> catalogVersions(List<String> operatorIds) async {
    calls.add('versions:${operatorIds.join(',')}');
    if (error != null) throw error!;
    return {
      for (final id in operatorIds)
        if (versions[id] case final v?) id: Map.of(v),
    };
  }

  /// The topics of each stream connection.
  final topicLists = <List<String>>[];

  @override
  Stream<LiveStreamEvent> topicStream(List<String> topics, {bool freshToken = false}) {
    freshTokens.add(freshToken);
    topicLists.add(List.of(topics));
    calls.add('stream:${topics.join(',')}');
    final c = StreamController<LiveStreamEvent>();
    streams.add(c);
    if (error != null) {
      scheduleMicrotask(() {
        c.addError(error!);
        c.close();
      });
    }
    return c.stream;
  }
}

/// A trip view of the Live API for [id] with stop states by sequence.
Json tripView(
  String id, {
  String status = 'active',
  Map<int, String> states = const {},
  Map<int, String> etas = const {},
  Map<int, String> departed = const {},
  bool stale = false,
  bool offRoute = false,
  int? delayS,
  Map<String, Object?>? vehicle,
  String? lastSeenAt,
  String access = 'eta',
}) => {
  'id': id,
  'kind': 'scheduled',
  'status': status,
  'serviceDate': '2026-11-23',
  'access': access,
  'tracked': true,
  'stale': stale,
  'lastSeenAt': lastSeenAt,
  'offRoute': offRoute,
  'delayS': delayS,
  'vehicle': vehicle,
  'stops': [
    for (var seq = 1; seq <= 6; seq++)
      {
        'sequence': seq,
        'stop': {'id': 's$seq', 'name': {'ja': '停留所$seq'}, 'location': null},
        'state': states[seq] ?? 'upcoming',
        'scheduledArrival': null,
        'eta': etas[seq],
        'arrivedAt': null,
        'departedAt': departed[seq],
        'passedAt': null,
      },
  ],
};
