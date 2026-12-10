import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/live_api.dart';
import '../data/models.dart';

/// One Live API stream (a route or a trip) while a screen shows it, with
/// reconnects: at once after `token_expired` (with the refreshed token),
/// after the server's `retry` delay after `shutdown` or a dropped
/// connection, with a growing backoff after errors and `unavailable`, and
/// never after `not_found` / `trip_ended` ([onGone]). Paused while the app
/// is in the background.
///
/// While the stream delivers ([onConnected]), the periodic refresh does not
/// ask the engine for this route or trip (rider-app#140); while it cannot
/// connect, the refresh does, so updates come every 30 s instead of within
/// seconds.
class LiveFeed {
  LiveFeed({
    required this.engine,
    required this.target,
    required this.onData,
    required this.onGone,
    this.onConnected,
  });

  final EngineLive engine;
  final LiveTarget target;
  final void Function(List<Json> trips) onData;

  /// The route or trip is no longer visible, or the trip is over.
  final void Function(String reason) onGone;

  /// Whether the stream delivers data now (for the "live" hint).
  final void Function(bool connected)? onConnected;

  static const _minBackoff = Duration(seconds: 5);
  static const _maxBackoff = Duration(minutes: 1);

  StreamSubscription<LiveStreamEvent>? _sub;
  Timer? _timer;
  bool _running = false;
  bool _stopped = false;
  bool _connected = false;
  Duration _backoff = _minBackoff;
  Duration _serverRetry = const Duration(seconds: 5);

  /// The next connection refreshes the session first (the engine refused
  /// the token).
  bool _freshToken = false;

  /// Number of connection attempts (for tests).
  @visibleForTesting
  int attempts = 0;

  bool get running => _running;

  void start() {
    if (_running || _stopped) return;
    _running = true;
    _connect();
  }

  /// Background: closes the connection, [start] opens it again.
  void pause() {
    _running = false;
    _timer?.cancel();
    _timer = null;
    _sub?.cancel();
    _sub = null;
    _setConnected(false);
  }

  void stop() {
    pause();
    _stopped = true;
  }

  void _setConnected(bool value) {
    if (_connected == value) return;
    _connected = value;
    onConnected?.call(value);
  }

  void _connect() {
    if (!_running) return;
    _timer = null;
    attempts++;
    var ended = false;
    var gotData = false;
    final fresh = _freshToken;
    _freshToken = false;
    late final StreamSubscription<LiveStreamEvent> sub;
    sub = engine.stream(target, freshToken: fresh).listen(
      (event) {
        if (!identical(_sub, sub)) return;
        switch (event) {
          case LiveStreamData(:final trips):
            gotData = true;
            _backoff = _minBackoff;
            _setConnected(true);
            onData(trips);
          case LiveStreamRetry(:final delay):
            _serverRetry = delay;
          case LiveStreamEnd(:final reason):
            ended = true;
            _onEnd(reason);
        }
      },
      onError: (Object e) {
        if (!identical(_sub, sub)) return;
        _sub = null;
        _setConnected(false);
        final retryAfter = e is EngineUnavailable ? e.retryAfter : null;
        if (e is EngineUnavailable && e.unauthorized) _freshToken = true;
        if (e is! EngineUnavailable) debugPrint('Live stream failed: $e');
        _schedule(retryAfter ?? _nextBackoff());
      },
      onDone: () {
        if (!identical(_sub, sub)) return;
        _sub = null;
        _setConnected(false);
        // Closed without an end event: the connection dropped. Right after
        // connecting (a proxy that cuts streams), back off.
        if (!ended) _schedule(gotData ? _serverRetry : _nextBackoff(min: _serverRetry));
      },
      cancelOnError: true,
    );
    _sub = sub;
  }

  void _onEnd(String reason) {
    _sub?.cancel();
    _sub = null;
    _setConnected(false);
    switch (reason) {
      case 'token_expired':
        // Reconnect with a refreshed session; a short pause, so a token the
        // server still refuses cannot cause a tight loop.
        _freshToken = true;
        _schedule(const Duration(seconds: 1));
      case 'not_found':
      case 'trip_ended':
        stop();
        onGone(reason);
      case 'shutdown':
        _schedule(_serverRetry);
      default: // unavailable, unknown
        _schedule(_nextBackoff(min: const Duration(seconds: 15)));
    }
  }

  Duration _nextBackoff({Duration min = _minBackoff}) {
    final d = _backoff < min ? min : _backoff;
    final doubled = d * 2;
    _backoff = doubled > _maxBackoff ? _maxBackoff : doubled;
    return d;
  }

  void _schedule(Duration delay) {
    if (!_running) return;
    _timer?.cancel();
    _timer = Timer(delay, _connect);
  }
}
