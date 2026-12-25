import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'ewkb.dart' show LngLat;
import 'file_cache.dart';
import 'live_events.dart';
import 'models.dart';
import 'publisher_notices.dart';

export 'live_events.dart';

/// The engine's Live API (server `engine/README.md`, "Live API", format
/// `v: 1`): trip states, ETAs and, at map level, the bus position, served
/// from the engine's memory with the same access rules as the database.
///
/// Members send the Supabase access token of the anonymous device. The
/// response has no trip or pattern ids, so the app keeps reading which trips
/// exist from Supabase and lays the engine's live state over them
/// ([overlayLiveTrip]). When the engine is not reachable, the Supabase data
/// is used as it is (polling fallback).
abstract class EngineLive {
  /// `GET /v1/live/routes/:id`: today's and active trips of the route as
  /// raw trip views, or null when the route is not (or no longer) visible.
  /// Only trips around now carry `stops` (server#298); for the others
  /// [overlayLiveTrip] keeps the stop events read from Supabase.
  Future<LiveRoute?> route(String routeId);

  /// `GET /v1/live/trips/:id`: one trip view, or null when not visible.
  Future<Json?> trip(String tripInstanceId);

  /// `GET /v1/live/stops/:id`: today's arrivals at a stop around now, or null
  /// when it is not visible. For an imported stop (by ref) these are the
  /// buses its publisher has fresh live data of (server#47), with the
  /// publisher's notices (server#91).
  Future<LiveStop?> stop(String stopId);

  /// `GET /v1/live/stream?topics=…` (server#253): one stream per app for
  /// [topics] (`me`, `operator:<id>`, `route:<id>`, `trip:<id>`) as events.
  /// The stream ends after an [LiveStreamEnd] or with an error; a `404`
  /// (no topic visible) ends it with `not_found`. With [freshToken] the
  /// session is refreshed first (after `token_expired` or a 401).
  /// Cancelling closes the connection.
  Stream<LiveStreamEvent> topicStream(List<String> topics, {bool freshToken = false});

  /// `GET /v1/live/catalog-versions?operators=…` (server#253): the catalog
  /// versions of the Office operators among [operatorIds] (at most 100)
  /// that the device may see, by lower-case operator id. Others are left
  /// out. Throws [EngineUnavailable].
  Future<Map<String, Map<String, int>>> catalogVersions(List<String> operatorIds);

  /// `GET /v1/live/centrifugo/token?routes=…` (server#312): tokens for the
  /// route channels of [routeIds] (1 to [maxChannelRoutes]) on Centrifugo,
  /// or null when the engine has no Centrifugo (`404`). Routes the device
  /// may not see are left out. With [force] the session is refreshed
  /// first. Throws [EngineUnavailable].
  Future<ChannelTokens?> channelTokens(List<String> routeIds, {bool force = false});

  /// Forgets cached responses (after "delete my data").
  void clearCache();

  /// For a public link that no longer works: the operator id from the
  /// public page's `404` (`GET /v1/public/stops/c/<code>` or
  /// `routes/c/<code>`), which names the operator while the code was issued
  /// and the operator still has a public route. Null otherwise (never
  /// issued, a school's operator, or the engine not reachable).
  Future<String?> endedLinkOperator({required bool stop, required String code});

  /// `GET /v1/public/links/stops/<name>/<slug>` (or `routes`, server#71):
  /// the code a readable link leads to, or without one the operator id the
  /// `404` names while the name works and the operator has a public route.
  /// Throws [EngineUnavailable], also for `429` (too many links that lead
  /// nowhere).
  Future<({String? code, String? operatorId})> readableLink({
    required bool stop,
    required String name,
    required String slug,
  });

  /// `GET /v1/live/shapes/routes/:route` (server#217), or without a session
  /// `/v1/public/shapes/routes/:route` (server#174): the shapes of an
  /// imported route (by ref) from its timetable, empty when the engine has
  /// none (404: an Office, hidden or unknown route).
  Future<List<RouteShape>> routeShapes(String routeRef);
}

/// One shape of an imported route: the directions its trips run in and its
/// line.
class RouteShape {
  const RouteShape({required this.directions, required this.line});
  final List<int> directions;
  final List<LngLat> line;
}

/// A route or a trip whose live state the app shows.
class LiveTarget {
  const LiveTarget.route(this.id) : isRoute = true;
  const LiveTarget.trip(this.id) : isRoute = false;
  final String id;
  final bool isRoute;

  /// Its topic on the topic stream (`route:<id>`, `trip:<id>`), as the
  /// engine names it in events (uuids in lower case, refs as they are).
  String get topic => '${isRoute ? 'route' : 'trip'}:${isImportedId(id) ? id : id.toLowerCase()}';

  /// The id as one path segment: an imported route's ref
  /// (`<feed key>:<GTFS id>`, server#174) may hold `:`, `%` and `/`.
  String get path => isRoute
      ? '/v1/live/routes/${Uri.encodeComponent(id)}'
      : '/v1/live/trips/${Uri.encodeComponent(id)}';

  @override
  bool operator ==(Object other) => other is LiveTarget && other.id == id && other.isRoute == isRoute;

  @override
  int get hashCode => Object.hash(id, isRoute);
}

/// At most this many routes per token request (the engine's limit).
const maxChannelRoutes = 50;

/// The engine's answer for route channels (server#312): Centrifugo's
/// WebSocket address, a connection token, and per route as asked its
/// channel and subscription token. All tokens expire at [expiresAt].
class ChannelTokens {
  const ChannelTokens({required this.url, required this.connection, required this.routes, this.expiresAt});

  final String url;
  final String connection;
  final DateTime? expiresAt;
  final Map<String, ({String channel, String token})> routes;

  /// Null when [json] is not such an answer.
  static ChannelTokens? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = json['url'];
    final connection = json['connection'];
    final routes = json['routes'];
    if (url is! String || connection is! String || routes is! Map) return null;
    if (!url.startsWith('wss://') && !url.startsWith('ws://')) return null;
    return ChannelTokens(
      url: url,
      connection: connection,
      expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
      routes: {
        for (final e in routes.entries)
          if (e.value case {'channel': final String channel, 'token': final String token})
            '${e.key}': (channel: channel, token: token),
      },
    );
  }
}

/// A route as the engine shows it to this device.
class LiveRoute {
  const LiveRoute({required this.access, required this.trips, this.notices = const []});

  /// "eta" or "map".
  final String access;

  /// Raw trip views (`trips[]`).
  final List<Json> trips;

  /// Of an imported route: what its publisher tells riders now (server#91).
  final List<PublisherNotice> notices;

  factory LiveRoute.fromJson(Json json) => LiveRoute(
    access: json['access'] as String? ?? 'eta',
    trips: [for (final t in json['trips'] as List? ?? const []) (t as Map).cast<String, dynamic>()],
    notices: parseNotices(json['notices']),
  );
}

/// A stop as the engine shows it to this device.
class LiveStop {
  const LiveStop({required this.arrivals, this.notices = const []});

  /// Raw arrivals (`arrivals[]`).
  final List<Json> arrivals;

  /// As [LiveRoute.notices], about the routes at this stop.
  final List<PublisherNotice> notices;

  factory LiveStop.fromJson(Json json) => LiveStop(
    arrivals: [
      for (final a in json['arrivals'] as List? ?? const [])
        if (a is Map) a.cast<String, dynamic>(),
    ],
    notices: parseNotices(json['notices']),
  );
}

/// The engine did not answer usefully (network, 401, 429, 5xx, bad JSON).
class EngineUnavailable implements Exception {
  const EngineUnavailable(this.reason, {this.retryAfter, this.unauthorized = false, this.status});
  final String reason;
  final Duration? retryAfter;

  /// The HTTP status, when the engine answered.
  final int? status;

  /// 401: the token was refused (expired); retry with a refreshed one.
  final bool unauthorized;

  @override
  String toString() => 'EngineUnavailable($reason)';
}

/// [EngineLive] over HTTP.
class HttpEngineLive implements EngineLive {
  HttpEngineLive({required String baseUrl, required this.token, http.Client? client, FileCache? files})
    : _base = Uri.parse(baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl),
      _client = client ?? http.Client(),
      _files = files ?? MemoryFileCache();

  /// Imported routes' lines kept on the phone (rider-app#145).
  final FileCache _files;

  final Uri _base;
  final http.Client _client;

  /// The current Supabase access token (refreshed when it expires soon, or
  /// always with `force`, e.g. after the engine refused it), or null when
  /// not signed in.
  final Future<String?> Function({bool force}) token;

  static const _timeout = Duration(seconds: 8);

  @override
  void clearCache() => _etags.clear();

  /// Last body per URL, for `If-None-Match` (the engine answers 304 while
  /// nothing changed).
  final Map<Uri, ({String etag, String body})> _etags = {};

  Uri _uri(String path, {String? query}) => _base.replace(path: '${_base.path}$path', query: query);

  Future<Map<String, String>> _headers({bool force = false}) async {
    final t = await token(force: force);
    if (t == null) throw const EngineUnavailable('not signed in', unauthorized: true);
    return {'Authorization': 'Bearer $t', 'Accept': 'application/json'};
  }

  /// GET [path] (with [query], already encoded): the JSON body, or null
  /// on 404.
  Future<Json?> _get(String path, {String? query}) async {
    final uri = _uri(path, query: query);
    final headers = await _headers();
    final cached = _etags[uri];
    if (cached != null) headers['If-None-Match'] = cached.etag;
    final http.Response res;
    try {
      res = await _client.get(uri, headers: headers).timeout(_timeout);
    } on TimeoutException {
      throw const EngineUnavailable('timeout');
    } on SocketException catch (e) {
      throw EngineUnavailable('network: ${e.message}');
    } on http.ClientException catch (e) {
      throw EngineUnavailable('network: ${e.message}');
    }
    final String body;
    switch (res.statusCode) {
      case 200:
        body = utf8.decode(res.bodyBytes);
        final etag = res.headers['etag'];
        if (etag != null) {
          // Trip URLs change daily: keep the cache small.
          if (_etags.length >= 64 && !_etags.containsKey(uri)) _etags.remove(_etags.keys.first);
          _etags[uri] = (etag: etag, body: body);
        } else {
          _etags.remove(uri);
        }
      case 304 when cached != null:
        body = cached.body;
      case 404:
        _etags.remove(uri);
        return null;
      default:
        throw _failure(res.statusCode, res.headers);
    }
    try {
      final json = jsonDecode(body);
      if (json is! Map || json['v'] != 1) throw const FormatException('format');
      return json.cast<String, dynamic>();
    } on FormatException {
      _etags.remove(uri);
      throw const EngineUnavailable('unexpected response');
    }
  }

  static EngineUnavailable _failure(int status, Map<String, String> headers) {
    final seconds = int.tryParse(headers['retry-after'] ?? '');
    return EngineUnavailable(
      'HTTP $status',
      retryAfter: seconds == null ? null : Duration(seconds: seconds),
      unauthorized: status == 401,
      status: status,
    );
  }

  /// Signed in, from the address for signed-in clients: it has the lines of
  /// every imported route the rider may see, also those not for everyone
  /// (rider-app#199). Without a session, or from an engine without that
  /// address, the public one, without the token.
  @override
  Future<List<RouteShape>> routeShapes(String routeRef) => _routeShapes(routeRef, useKept: true);

  Future<List<RouteShape>> _routeShapes(String routeRef, {required bool useKept}) async {
    // The engine tags the answer (ETag), so a kept copy is checked with a 304
    // rather than loaded again, and shown when the network fails
    // (rider-app#145). Both addresses give the same body.
    final path = '/shapes/routes/${Uri.encodeComponent(routeRef)}';
    final key = 'route-shapes:$routeRef';
    final generation = _files.generation;
    final kept = useKept ? await _files.read(key) : null;
    final headers = {'Accept': 'application/json', 'If-None-Match': ?kept?.tag};
    Future<http.Response> signedIn(String token) async {
      // No redirects: they could lead the token elsewhere.
      final request = http.Request('GET', _uri('/v1/live$path'))
        ..followRedirects = false
        ..headers.addAll({...headers, 'Authorization': 'Bearer $token'});
      return http.Response.fromStream(await _client.send(request));
    }

    http.Response? res;
    // Whether the engine told this rider that there is no line (404).
    var asRider = false;
    try {
      if (await token() case final t?) {
        res = await signedIn(t).timeout(_timeout);
        if (res.statusCode == 401) {
          final fresh = await token(force: true);
          if (fresh != null) res = await signedIn(fresh).timeout(_timeout);
        }
        asRider = res.statusCode == 404;
      }
      if (res == null || res.statusCode == 401 || res.statusCode == 404) {
        res = await _client.get(_uri('/v1/public$path'), headers: headers).timeout(_timeout);
      }
    } on TimeoutException {
      if (kept != null) return _shapes(kept.bytes);
      throw const EngineUnavailable('timeout');
    } on SocketException catch (e) {
      if (kept != null) return _shapes(kept.bytes);
      throw EngineUnavailable('network: ${e.message}');
    } on http.ClientException catch (e) {
      if (kept != null) return _shapes(kept.bytes);
      throw EngineUnavailable('network: ${e.message}');
    }
    if (res.statusCode == 304 && kept != null) {
      try {
        return _shapes(kept.bytes);
      } on EngineUnavailable {
        // The kept copy is unreadable: dropped, and loaded again whole.
        await _files.remove(key);
        return _routeShapes(routeRef, useKept: false);
      }
    }
    if (res.statusCode == 404) {
      // Not for everyone, and not signed in just now: the kept line stays.
      if (kept != null && !asRider) return _shapes(kept.bytes);
      if (kept != null) await _files.remove(key);
      return const [];
    }
    if (res.statusCode != 200) {
      if (kept != null && (res.statusCode >= 500 || res.statusCode == 429)) return _shapes(kept.bytes);
      throw _failure(res.statusCode, res.headers);
    }
    final shapes = _shapes(res.bodyBytes);
    final etag = res.headers['etag'];
    if (generation != _files.generation) {
      // "Delete my data" meanwhile: not kept.
    } else if (etag != null) {
      unawaited(_files.write(key, CachedFile(res.bodyBytes, tag: etag)));
    } else if (kept != null) {
      unawaited(_files.remove(key));
    }
    return shapes;
  }

  /// The shapes in an answer of `…/shapes/routes/…`.
  static List<RouteShape> _shapes(List<int> body) {
    try {
      final json = jsonDecode(utf8.decode(body));
      final shapes = json is Map ? json['shapes'] : null;
      if (shapes is! List) throw const FormatException('format');
      return [
        for (final s in shapes)
          if (s is Map)
            RouteShape(
              directions: [
                for (final d in (s['directions'] as List? ?? const []))
                  if (d is num) d.toInt(),
              ],
              line: [
                for (final c in (s['coordinates'] as List? ?? const []))
                  if (c is List && c.length >= 2 && c[0] is num && c[1] is num)
                    LngLat((c[0] as num).toDouble(), (c[1] as num).toDouble()),
              ],
            ),
      ];
    } on FormatException {
      throw const EngineUnavailable('unexpected response');
    }
  }

  @override
  Future<String?> endedLinkOperator({required bool stop, required String code}) async {
    // Public, without the device's token.
    final uri = _uri('/v1/public/${stop ? 'stops' : 'routes'}/c/${Uri.encodeComponent(code)}');
    try {
      final res = await _client.get(uri, headers: {'Accept': 'application/json'}).timeout(_timeout);
      if (res.statusCode != 404) return null;
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      final id = json is Map && json['operator'] is Map ? (json['operator'] as Map)['id'] : null;
      return id is String && id.isNotEmpty ? id : null;
    } catch (_) {
      // Only for the contact line; without it the notice still shows.
      return null;
    }
  }

  @override
  Future<({String? code, String? operatorId})> readableLink({
    required bool stop,
    required String name,
    required String slug,
  }) async {
    // Public, without the device's token.
    final uri = _uri(
      '/v1/public/links/${stop ? 'stops' : 'routes'}/${Uri.encodeComponent(name)}/${Uri.encodeComponent(slug)}',
    );
    final http.Response res;
    try {
      res = await _client.get(uri, headers: {'Accept': 'application/json'}).timeout(_timeout);
    } on TimeoutException {
      throw const EngineUnavailable('timeout');
    } on SocketException catch (e) {
      throw EngineUnavailable('network: ${e.message}');
    } on http.ClientException catch (e) {
      throw EngineUnavailable('network: ${e.message}');
    }
    if (res.statusCode != 200 && res.statusCode != 404) throw _failure(res.statusCode, res.headers);
    try {
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is! Map) throw const FormatException('format');
      if (res.statusCode == 404) {
        // The engine's own 404, not one of a proxy in between.
        if (json['error'] != 'not found') throw const FormatException('format');
        final operator = json['operator'];
        final id = operator is Map ? operator['id'] : null;
        return (
          code: null,
          operatorId: id is String && id.isNotEmpty ? id : null,
        );
      }
      final code = json['code'];
      if (json['v'] != 1 || code is! String || code.isEmpty) throw const FormatException('format');
      return (code: code, operatorId: null);
    } on FormatException {
      throw const EngineUnavailable('unexpected response');
    }
  }

  @override
  Future<LiveRoute?> route(String routeId) async {
    final json = await _get(LiveTarget.route(routeId).path);
    return json == null ? null : LiveRoute.fromJson(json);
  }

  @override
  Future<ChannelTokens?> channelTokens(List<String> routeIds, {bool force = false}) async {
    if (routeIds.isEmpty || routeIds.length > maxChannelRoutes) throw ArgumentError.value(routeIds.length, 'routeIds');
    final uri = _uri('/v1/live/centrifugo/token', query: 'routes=${routeIds.map(Uri.encodeComponent).join(',')}');
    final http.Response res;
    try {
      res = await _client.get(uri, headers: await _headers(force: force)).timeout(_timeout);
    } on TimeoutException {
      throw const EngineUnavailable('timeout');
    } on SocketException catch (e) {
      throw EngineUnavailable('network: ${e.message}');
    } on http.ClientException catch (e) {
      throw EngineUnavailable('network: ${e.message}');
    }
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw _failure(res.statusCode, res.headers);
    try {
      return ChannelTokens.fromJson(jsonDecode(utf8.decode(res.bodyBytes))) ??
          (throw const EngineUnavailable('unexpected response'));
    } on FormatException {
      throw const EngineUnavailable('unexpected response');
    }
  }

  @override
  Future<Json?> trip(String tripInstanceId) async {
    final json = await _get(LiveTarget.trip(tripInstanceId).path);
    final trip = json?['trip'];
    return trip is Map ? trip.cast<String, dynamic>() : null;
  }

  @override
  Future<LiveStop?> stop(String stopId) async {
    final json = await _get('/v1/live/stops/${Uri.encodeComponent(stopId)}');
    return json == null ? null : LiveStop.fromJson(json);
  }

  @override
  Future<Map<String, Map<String, int>>> catalogVersions(List<String> operatorIds) async {
    if (operatorIds.isEmpty) return const {};
    final ids = (operatorIds.map((id) => id.toLowerCase()).toSet().toList()..sort()).take(100).join(',');
    final json = await _get('/v1/live/catalog-versions', query: 'operators=$ids');
    final ops = json?['operators'];
    if (ops is! Map) return const {};
    return {
      for (final e in ops.entries)
        '${e.key}'.toLowerCase(): ?parseCatalogVersions(e.value),
    };
  }

  @override
  Stream<LiveStreamEvent> topicStream(List<String> topics, {bool freshToken = false}) {
    // One query parameter, the whole list encoded once (README "Topic
    // stream").
    final query = 'topics=${Uri.encodeComponent(topics.join(','))}';
    // A controller, not async*: cancelling must abort a connect that is
    // still waiting and close the response, or the engine keeps counting
    // the stream (4 per user) until it ends it itself.
    final abort = Completer<void>();
    StreamSubscription<LiveStreamEvent>? events;
    late final StreamController<LiveStreamEvent> out;
    EngineUnavailable map(Object e) => switch (e) {
      EngineUnavailable() => e,
      TimeoutException() => const EngineUnavailable('timeout'),
      SocketException(:final message) => EngineUnavailable('network: $message'),
      http.ClientException(:final message) => EngineUnavailable('network: $message'),
      _ => EngineUnavailable('$e'),
    };

    Future<void> connect() async {
      try {
        final request = http.AbortableRequest('GET', _uri('/v1/live/stream', query: query), abortTrigger: abort.future)
          ..headers.addAll(await _headers(force: freshToken))
          ..headers['Accept'] = 'text/event-stream';
        if (abort.isCompleted) return;
        final res = await _client.send(request).timeout(_timeout);
        if (abort.isCompleted) {
          unawaited(res.stream.listen(null, onError: (Object _) {}).cancel().catchError((Object _) {}));
          return;
        }
        if (res.statusCode == 404) {
          unawaited(res.stream.listen(null, onError: (Object _) {}).cancel().catchError((Object _) {}));
          out.add(const LiveStreamEnd('not_found'));
          await out.close();
          return;
        }
        if (res.statusCode != 200) {
          unawaited(res.stream.listen(null, onError: (Object _) {}).cancel().catchError((Object _) {}));
          throw _failure(res.statusCode, res.headers);
        }
        // The engine pings every 20 s: silence for longer means a dead link.
        final lines = res.stream
            .timeout(const Duration(seconds: 45))
            .transform(utf8.decoder)
            .transform(const LineSplitter());
        events = parseServerSentEvents(lines).listen(
          out.add,
          onError: (Object e) {
            if (!out.isClosed) out.addError(map(e));
            out.close();
          },
          onDone: out.close,
          cancelOnError: true,
        );
      } catch (e) {
        if (abort.isCompleted || out.isClosed) return;
        out.addError(map(e));
        await out.close();
      }
    }

    out = StreamController<LiveStreamEvent>(
      onListen: connect,
      onCancel: () async {
        // Stop listening first, then abort the request. Aborting makes the
        // response stream fail with a ClientException; that failure is
        // expected here and must not surface as an unhandled error.
        try {
          await events?.cancel();
        } catch (_) {}
        if (!abort.isCompleted) abort.complete();
      },
    );
    return out.stream;
  }
}

/// [instance] (Supabase JSON of a trip instance) with the engine's live
/// state of the same trip ([view], a trip view of the Live API): status,
/// stop states and times, off route, and under `live` what only the engine
/// knows (stale, last seen, delay, the bus position at map level).
Json overlayLiveTrip(Json instance, Json view, {required DateTime receivedAt}) {
  final out = Map<String, dynamic>.of(instance);
  final status = view['status'];
  if (status is String && TripStatus.values.any((s) => s.name == status)) out['status'] = status;
  final offRoute = view['offRoute'] == true;
  out['off_route_since'] = offRoute
      ? (instance['off_route_since'] ?? view['lastSeenAt'] ?? receivedAt.toUtc().toIso8601String())
      : null;
  final stops = view['stops'];
  if (stops is List) {
    out['stop_event'] = [
      for (final s in stops)
        if (s is Map && s['sequence'] is num)
          {
            'stop_sequence': s['sequence'],
            'state': StopState.values.any((x) => x.name == s['state']) ? s['state'] : 'upcoming',
            'eta': s['eta'],
            'arrived_at': s['arrivedAt'],
            'departed_at': s['departedAt'],
            'passed_at': s['passedAt'],
            'any_order': s['anyOrder'] == true,
            if (s['skipped'] == true) 'skipped': true,
          },
    ];
  }
  final vehicle = view['vehicle'];
  out['live'] = {
    'received_at': receivedAt.toUtc().toIso8601String(),
    'access': view['access'],
    'tracked': view['tracked'] == true,
    'stale': view['stale'] == true,
    'last_seen_at': view['lastSeenAt'],
    'delay_s': view['delayS'],
    'vehicle': vehicle is Map && vehicle['lon'] is num && vehicle['lat'] is num
        ? {
            'lon': vehicle['lon'],
            'lat': vehicle['lat'],
            'heading': vehicle['heading'],
            'recorded_at': vehicle['recordedAt'],
          }
        : null,
    // Stop locations where the engine shows them (map level, followed
    // stops): sequence → [lon, lat].
    'stop_locations': {
      if (stops is List)
        for (final s in stops)
          if (s is Map && s['sequence'] is num && s['stop'] is Map && (s['stop'] as Map)['location'] is List)
            '${s['sequence']}': (s['stop'] as Map)['location'],
    },
  };
  return out;
}
