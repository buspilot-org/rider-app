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

  /// Bumped on [pause]: answers to earlier requests are dropped.
  int _gen = 0;

  /// The engine has no Centrifugo, or Centrifugo refused the connection:
  /// until [_offUntil], when [_offTimer] (or the next [start]) asks again.
  bool _off = false;
  DateTime? _offUntil;
  Timer? _offTimer;

  /// Tokens or the connection failed: the topic stream carries the routes.
  bool _failed = false;
  bool _connected = false;
  ChannelConnection? _conn;
  final Map<String, _Sub> _subs = {};

  /// Routes the engine gave no token for, reported once, until [start].
  final Set<String> _gone = {};
  final Map<String, DateTime> _revokedAt = {};

  /// A channel said the engine restarted: new tokens are needed.
  bool _stale = false;

  /// The next request refreshes the session first (the engine refused it).
  bool _forceNext = false;
  Future<_Answer>? _inflight;
  Timer? _graceTimer;
  Timer? _retryTimer;
  Duration _backoff = minBackoff;

  /// Whether the channels carry the routes now (or are about to): the
  /// topic stream leaves them out.
  bool get active => _running && !_off && !_failed;

  /// Whether [routeId]'s channel delivered on the connected client.
  bool delivered(String routeId) => _connected && (_subs[routeId]?.delivered ?? false);

  List<String> get _wanted => [
    for (final id in _routes)
      if (!_gone.contains(id)) id,
  ];

  /// Some route has no current subscription.
  bool get _missing => _stale || _wanted.any((id) => !_subs.containsKey(id));

  /// The routes to carry (route ids, at most [maxChannelRoutes]).
  void setRoutes(List<String> routeIds) {
    final next = routeIds.take(maxChannelRoutes).toList();
    if (next.length == _routes.length && _routes.toSet().containsAll(next)) return;
    _routes = List.unmodifiable(next);
    for (final id in _subs.keys.toList()) {
      if (!_routes.contains(id)) _subs.remove(id)!.sub.cancel();
    }
    if (!_running || _off) return;
    if (_wanted.isEmpty) {
      _closeConnection();
      return;
    }
    if (_missing) unawaited(_refresh());
  }

  /// In the foreground: connects (with fresh tokens).
  void start() {
    if (_running) return;
    final before = active;
    _running = true;
    _backoff = minBackoff;
    _gone.clear();
    _revokedAt.clear();
    final until = _offUntil;
    if (_off && until != null && !clock().isBefore(until)) _off = false;
    if (_off && until != null) _armOff(until.difference(clock()));
    if (active != before) onActive();
    if (!_off && _wanted.isNotEmpty) unawaited(_refresh());
  }

  /// In the background (or "delete my data"): closes the connection.
  void pause() {
    final before = active;
    _running = false;
    _gen++;
    _inflight = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _offTimer?.cancel();
    _offTimer = null;
    _closeConnection();
    _failed = false;
    _stale = false;
    if (active != before) onActive();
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
    _off = true;
    _offUntil = clock().add(offFor);
    _closeConnection();
    _failed = false;
    _retryTimer?.cancel();
    _retryTimer = null;
    _armOff(offFor);
    if (active != before) onActive();
  }

  void _armOff(Duration after) {
    _offTimer?.cancel();
    _offTimer = Timer(after, () {
      _offTimer = null;
      if (!_running) return;
      final before = active;
      _off = false;
      if (active != before) onActive();
      if (_wanted.isNotEmpty) unawaited(_refresh());
    });
  }

  /// Tokens for every route wanted now, one request at a time. The session
  /// is refreshed only after the engine refused it.
  Future<_Answer> _tokens() {
    final inflight = _inflight;
    if (inflight != null) return inflight;
    final asked = _wanted;
    if (asked.isEmpty) return Future.value((asked: <String>{}, tokens: null, gen: _gen));
    final force = _forceNext;
    _forceNext = false;
    final gen = _gen;
    final f = engine.channelTokens(asked, force: force).then((t) => (asked: asked.toSet(), tokens: t, gen: gen));
    _inflight = f;
    void done() {
      if (identical(_inflight, f)) _inflight = null;
    }

    f.then(
      (_) => done(),
      onError: (Object e) {
        if (e is EngineUnavailable && e.unauthorized) _forceNext = true;
        done();
      },
    );
    return f;
  }

  /// Asks for tokens and subscribes; while that fails, asks again with
  /// backoff, and the topic stream carries the routes if no connection is up.
  Future<void> _refresh() async {
    if (!_running || _wanted.isEmpty) return;
    final gen = _gen;
    final _Answer answer;
    try {
      answer = await _tokens();
    } on EngineUnavailable catch (e) {
      debugPrint('Route channels: $e');
      if (!_running || gen != _gen) return;
      if (_conn == null) _setFailed(true);
      if (_missing) _scheduleRetry();
      return;
    }
    if (!_running || gen != _gen || answer.gen != _gen) return;
    if (answer.asked.isEmpty) return;
    if (answer.tokens == null) {
      _setOff();
      return;
    }
    _backoff = minBackoff;
    _retryTimer?.cancel();
    _retryTimer = null;
    _apply(answer);
  }

  void _scheduleRetry() {
    if (_retryTimer != null) return;
    final d = _backoff;
    _backoff = d * 2 > maxBackoff ? maxBackoff : d * 2;
    _retryTimer = Timer(d * (0.8 + 0.4 * _random.nextDouble()), () {
      _retryTimer = null;
      unawaited(_refresh());
    });
  }

  /// Subscribes to the channels of [answer], and reports the routes it
  /// asked for and has no token for as gone (once).
  void _apply(_Answer answer) {
    final tokens = answer.tokens;
    if (tokens == null || !_running || answer.gen != _gen || _wanted.isEmpty) return;
    var conn = _conn;
    if (conn == null) {
      conn = _conn = connect(
        url: tokens.url,
        token: tokens.connection,
        getToken: () async {
          final next = await _tokens();
          if (next.asked.isEmpty) throw const EngineUnavailable('no routes');
          return next.tokens?.connection;
        },
        onState: _onState,
        onClosed: () {
          debugPrint('Route channels: Centrifugo closed the connection');
          _setOff();
        },
      );
      conn.connect();
      // Tokens came: the channels get [connectGrace] to connect.
      _startGrace();
      _setFailed(false);
    }
    _stale = false;
    final gone = <String>[];
    var unasked = false;
    for (final id in _wanted) {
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
          final next = await _tokens();
          // A request from before this route came: the client asks again.
          if (!next.asked.contains(id)) throw const EngineUnavailable('route not asked yet');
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
    _gone.addAll(gone);
    for (final id in gone) {
      onEvent(LiveStreamGone(_topic(id), 'not_found'));
    }
    if (unasked) unawaited(_refresh());
  }

  void _onData(String id, _Sub entry, Json data) {
    if (!identical(_subs[id], entry) || data['v'] != 1) return;
    if (data['resubscribe'] == true) {
      // The engine restarted: its channels have new names, and these ones
      // stay quiet. Until new tokens come, the poll asks for the routes.
      _stale = true;
      for (final s in _subs.values) {
        s.delivered = false;
      }
      unawaited(_refresh());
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
      _retryTimer?.cancel();
      _retryTimer = Timer(revokeHold, () {
        _retryTimer = null;
        unawaited(_refresh());
      });
      return;
    }
    unawaited(_refresh());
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
typedef _Answer = ({Set<String> asked, ChannelTokens? tokens, int gen});

class _Sub {
  late ChannelSubscription sub;

  /// A publication came since the last (re)connect.
  bool delivered = false;
}
