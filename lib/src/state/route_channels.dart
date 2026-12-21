import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/channel_client.dart';
import '../data/live_api.dart';
import '../data/models.dart';

/// The live part of route views over Centrifugo channels (server#312,
/// rider-app#169), while the app is in the foreground: one connection per
/// app, one subscription per route. Part of `LiveStreams`, which keeps the
/// routes on the topic stream (Server-Sent Events) while [active] is false:
/// Centrifugo not configured, not reachable, or not connected for
/// [connectGrace].
///
/// Tokens come from the engine and are asked again before they expire, when
/// the server unsubscribes a route (access or audiences changed, so its
/// channel may have too) and when a channel says the engine restarted
/// (`resubscribe`). A route the engine no longer gives a token for is gone,
/// as `not_found` on the topic stream.
class RouteChannels {
  RouteChannels({
    required this.engine,
    required this.connect,
    required this.onEvent,
    required this.onActive,
    required this.clock,
    Random? random,
  }) : _random = random ?? Random();

  final EngineLive engine;
  final ChannelConnect connect;

  /// Each publication as a whole route view (`LiveStreamData`, not partial),
  /// and `LiveStreamGone` (`not_found`) for a route that is not visible.
  final void Function(LiveStreamEvent event) onEvent;

  /// [active] changed.
  final void Function() onActive;
  final DateTime Function() clock;
  final Random _random;

  /// How long a connection may try before the routes go back to the topic
  /// stream (it keeps trying, and they move again once it connects).
  static const connectGrace = Duration(seconds: 10);

  /// After the engine answered that it has no Centrifugo (`404`), or
  /// Centrifugo refused its tokens: when to ask again.
  static const offFor = Duration(hours: 1);
  static const minBackoff = Duration(seconds: 5);
  static const maxBackoff = Duration(minutes: 3);

  /// A route the server unsubscribed twice within this time waits as long
  /// before it subscribes again.
  static const revokeHold = Duration(minutes: 1);

  List<String> _routes = const [];
  bool _running = false;

  /// Not configured, or tokens refused, until then.
  DateTime? _offUntil;

  /// Tokens or the connection failed: the topic stream carries the routes.
  bool _failed = false;
  bool _connected = false;
  ChannelConnection? _conn;
  final Map<String, _Sub> _subs = {};
  final Map<String, DateTime> _revokedAt = {};
  Future<_Answer>? _inflight;
  Timer? _graceTimer;
  Timer? _retryTimer;
  Duration _backoff = minBackoff;

  /// Number of token requests (for tests).
  @visibleForTesting
  int tokenRequests = 0;

  /// Whether the channels carry the routes now (or are about to): the
  /// topic stream leaves them out.
  bool get active => _running && !_off && !_failed;

  bool get _off {
    final until = _offUntil;
    return until != null && clock().isBefore(until);
  }

  /// Whether [routeId]'s channel delivered on the connected client.
  bool delivered(String routeId) => _connected && (_subs[routeId]?.delivered ?? false);

  /// The routes to carry (route ids, at most [maxChannelRoutes]).
  void setRoutes(List<String> routeIds) {
    final next = routeIds.take(maxChannelRoutes).toList();
    if (next.length == _routes.length && _routes.toSet().containsAll(next)) return;
    _routes = List.unmodifiable(next);
    for (final id in _subs.keys.toList()) {
      if (!_routes.contains(id)) _subs.remove(id)!.sub.cancel();
    }
    if (!_running || _off) return;
    if (_routes.isEmpty) {
      _closeConnection();
      return;
    }
    if (_routes.any((id) => !_subs.containsKey(id))) unawaited(_refresh());
  }

  /// In the foreground: connects (with fresh tokens).
  void start() {
    if (_running) return;
    _running = true;
    _backoff = minBackoff;
    if (_routes.isNotEmpty && !_off) unawaited(_refresh());
  }

  /// In the background (or "delete my data"): closes the connection.
  void pause() {
    _running = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    _closeConnection();
    _setFailed(false);
  }

  void _closeConnection() {
    _graceTimer?.cancel();
    _graceTimer = null;
    for (final s in _subs.values) {
      s.sub.cancel();
    }
    _subs.clear();
    _conn?.close();
    _conn = null;
    _connected = false;
  }

  void _setFailed(bool value) {
    final before = active;
    _failed = value;
    if (active != before) onActive();
  }

  void _setOff() {
    final before = active;
    _offUntil = clock().add(offFor);
    _closeConnection();
    _failed = false;
    _retryTimer?.cancel();
    // Asked again after [offFor] (and at the next start).
    _retryTimer = Timer(offFor, () {
      _retryTimer = null;
      if (!_running) return;
      onActive();
      unawaited(_refresh());
    });
    if (active != before) onActive();
  }

  /// Tokens for every route now, one request at a time.
  Future<_Answer> _tokens({bool force = false}) {
    final inflight = _inflight;
    if (inflight != null) return inflight;
    tokenRequests++;
    final asked = _routes;
    final f = engine.channelTokens(asked, force: force).then((t) => (asked: asked.toSet(), tokens: t));
    _inflight = f;
    void done() {
      if (identical(_inflight, f)) _inflight = null;
    }

    f.then((_) => done(), onError: (Object _) => done());
    return f;
  }

  /// Asks for tokens and subscribes, or falls back while that fails.
  Future<void> _refresh({bool force = false}) async {
    if (!_running || _routes.isEmpty) return;
    final _Answer answer;
    try {
      answer = await _tokens(force: force);
    } on EngineUnavailable catch (e) {
      debugPrint('Route channels: $e');
      if (!_running) return;
      if (_conn == null) {
        _setFailed(true);
        _scheduleRetry(force: e.unauthorized);
      }
      return;
    }
    if (!_running) return;
    if (answer.tokens == null) {
      _setOff();
      return;
    }
    _backoff = minBackoff;
    _apply(answer);
  }

  void _scheduleRetry({bool force = false}) {
    _retryTimer?.cancel();
    final d = _backoff;
    _backoff = d * 2 > maxBackoff ? maxBackoff : d * 2;
    _retryTimer = Timer(d * (0.8 + 0.4 * _random.nextDouble()), () {
      _retryTimer = null;
      unawaited(_refresh(force: force));
    });
  }

  /// Subscribes to the channels of [answer], and reports the routes it
  /// asked for and has no token for as gone.
  void _apply(_Answer answer) {
    final tokens = answer.tokens;
    if (tokens == null || !_running) return;
    var conn = _conn;
    if (conn == null) {
      conn = _conn = connect(
        url: tokens.url,
        token: tokens.connection,
        getToken: () async => (await _tokens(force: true)).tokens?.connection,
        onState: _onState,
        onClosed: () {
          debugPrint('Route channels: connection token refused');
          _setOff();
        },
      );
      conn.connect();
      // Tokens came: the channels get [connectGrace] to connect.
      _startGrace();
      _setFailed(false);
    }
    final gone = <String>[];
    var unasked = false;
    for (final id in _routes) {
      final t = tokens.routes[id];
      final current = _subs[id];
      if (t == null) {
        if (!answer.asked.contains(id)) {
          // Added while the request ran.
          unasked = true;
          continue;
        }
        current?.sub.cancel();
        _subs.remove(id);
        gone.add(id);
        continue;
      }
      if (current != null && current.sub.channel == t.channel) continue;
      current?.sub.cancel();
      final entry = _Sub();
      _subs[id] = entry;
      entry.sub = conn.subscribe(
        t.channel,
        token: t.token,
        getToken: () async {
          final next = await _tokens(force: true);
          if (next.tokens == null) {
            _setOff();
            return null;
          }
          final mine = next.tokens!.routes[id];
          // Not visible, or another channel now: this subscription ends;
          // the answer subscribes to the new one.
          if (mine == null || mine.channel != t.channel) {
            scheduleMicrotask(() => _apply(next));
            return null;
          }
          return mine.token;
        },
        onData: (data) => _onData(id, entry, data),
        onUnsubscribed: () => _onRevoked(id, entry),
      );
    }
    for (final id in gone) {
      onEvent(LiveStreamGone(_topic(id), 'not_found'));
    }
    if (unasked) unawaited(_refresh());
  }

  void _onData(String id, _Sub entry, Json data) {
    if (!identical(_subs[id], entry) || data['v'] != 1) return;
    if (data['resubscribe'] == true) {
      // The engine restarted: its channels have new names.
      unawaited(_refresh(force: true));
      return;
    }
    entry.delivered = true;
    final event = topicEvent('route', {...data, 'topic': _topic(id), 'partial': false});
    if (event != null) onEvent(event);
  }

  /// The server ended [id]'s subscription (or gave no new token): ask the
  /// engine again; it says whether the route is still visible and on which
  /// channel.
  void _onRevoked(String id, _Sub entry) {
    if (!identical(_subs[id], entry)) return;
    _subs.remove(id);
    // Out of the client's list as well, so the channel can be subscribed again.
    entry.sub.cancel();
    final now = clock();
    final last = _revokedAt[id];
    _revokedAt[id] = now;
    if (last != null && now.difference(last) < revokeHold) {
      _retryTimer ??= Timer(revokeHold, () {
        _retryTimer = null;
        unawaited(_refresh(force: true));
      });
      return;
    }
    unawaited(_refresh(force: true));
  }

  void _onState(bool connected) {
    if (_conn == null) return;
    _connected = connected;
    if (connected) {
      _graceTimer?.cancel();
      _graceTimer = null;
      _setFailed(false);
    } else {
      for (final s in _subs.values) {
        s.delivered = false;
      }
      _startGrace();
    }
  }

  void _startGrace() {
    if (_graceTimer != null || _connected) return;
    _graceTimer = Timer(connectGrace, () {
      _graceTimer = null;
      if (!_connected && _conn != null) _setFailed(true);
    });
  }

  static String _topic(String routeId) => LiveTarget.route(routeId).topic;
}

/// A token answer and the routes it was asked for.
typedef _Answer = ({Set<String> asked, ChannelTokens? tokens});

class _Sub {
  late ChannelSubscription sub;

  /// A publication came since the last (re)connect.
  bool delivered = false;
}
