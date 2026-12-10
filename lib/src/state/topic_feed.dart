import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/live_api.dart';

/// The app's one topic stream (`GET /v1/live/stream`, server#253) while it
/// is in the foreground, with reconnects: at once after `token_expired`
/// (with the refreshed token), after the server's `retry` delay after
/// `shutdown` or a dropped connection, and with a growing backoff after
/// errors and `unavailable`. Every delay has some jitter, so phones that
/// lost the engine at the same moment do not come back at the same moment.
/// Part of `LiveStreams`.
///
/// The topic list is fixed for a connection: a new list opens a new
/// stream, and the old one is closed once the new one delivers (README
/// "Topic stream"), so nothing is missed in between.
class TopicFeed {
  TopicFeed({required this.engine, required this.onEvent, required this.clock, Random? random})
    : _random = random ?? Random();

  final EngineLive engine;

  /// Data, operator, me and gone events, and `end` with `not_found` (no
  /// topic is visible).
  final void Function(LiveStreamEvent event) onEvent;
  final DateTime Function() clock;
  final Random _random;

  static const minBackoff = Duration(seconds: 5);
  static const maxBackoff = Duration(minutes: 3);

  List<String> _topics = const [];

  /// The topics of the next connection.
  List<String> get topics => _topics;

  StreamSubscription<LiveStreamEvent>? _sub;

  /// The stream with the previous topic list, until the new one delivers.
  StreamSubscription<LiveStreamEvent>? _old;
  Timer? _timer;
  bool _running = false;
  bool _connected = false;
  Duration _backoff = minBackoff;
  Duration _serverRetry = const Duration(seconds: 5);

  /// The stream ended with `not_found` (no topic visible): no reconnect
  /// until the topics change.
  bool _waitForTopics = false;

  /// The next connection refreshes the session first (the engine refused
  /// the token).
  bool _freshToken = false;

  /// When the feed was last started (opened in the foreground).
  DateTime? startedAt;

  /// Number of connection attempts (for tests).
  @visibleForTesting
  int attempts = 0;

  /// The delay of the reconnect waiting now (for tests).
  @visibleForTesting
  Duration? scheduled;

  bool get running => _running;

  /// The stream delivers now.
  bool get connected => _connected;

  /// Streams [topics] from now on (an empty list closes the stream).
  void setTopics(List<String> topics) {
    if (topics.length == _topics.length && _topics.toSet().containsAll(topics)) return;
    _topics = List.unmodifiable(topics);
    _waitForTopics = false;
    if (!_running) return;
    if (_topics.isEmpty) {
      _close();
      return;
    }
    _cancelTimer();
    _connect(replacing: true);
  }

  void start() {
    if (_running) return;
    _running = true;
    startedAt = clock();
    _backoff = minBackoff;
    if (_topics.isNotEmpty && !_waitForTopics) _connect();
  }

  /// Background (or "delete my data"): closes the connection; [start]
  /// opens it again.
  void pause() {
    _running = false;
    _close();
  }

  void _close() {
    _cancelTimer();
    _sub?.cancel();
    _sub = null;
    _dropOld();
    _setConnected(false);
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
    scheduled = null;
  }

  void _dropOld() {
    _old?.cancel();
    _old = null;
  }

  void _setConnected(bool value) => _connected = value;

  void _connect({bool replacing = false}) {
    if (!_running || _topics.isEmpty) return;
    _timer = null;
    scheduled = null;
    attempts++;
    if (replacing && _sub != null) {
      _dropOld();
      _old = _sub;
    } else {
      _sub?.cancel();
    }
    var ended = false;
    var gotData = false;
    final fresh = _freshToken;
    _freshToken = false;
    late final StreamSubscription<LiveStreamEvent> sub;
    sub = engine.topicStream(_topics, freshToken: fresh).listen(
      (event) {
        if (identical(sub, _old)) {
          // The old list's data is still good until the new one delivers.
          if (event is! LiveStreamEnd && event is! LiveStreamRetry && event is! LiveStreamGone) onEvent(event);
          return;
        }
        if (!identical(_sub, sub)) return;
        switch (event) {
          case LiveStreamRetry(:final delay):
            _serverRetry = delay;
          case LiveStreamEnd(:final reason):
            ended = true;
            _onEnd(reason);
          default:
            if (!gotData) {
              gotData = true;
              _dropOld();
            }
            _backoff = minBackoff;
            _setConnected(true);
            onEvent(event);
        }
      },
      onError: (Object e) {
        if (identical(sub, _old)) {
          _old = null;
          return;
        }
        if (!identical(_sub, sub)) return;
        _sub = null;
        // A 429 means another stream of the device is still open: the old
        // one goes first.
        _dropOld();
        _setConnected(false);
        final retryAfter = e is EngineUnavailable ? e.retryAfter : null;
        if (e is EngineUnavailable && e.unauthorized) _freshToken = true;
        if (e is! EngineUnavailable) debugPrint('Topic stream failed: $e');
        _schedule(retryAfter ?? _nextBackoff());
      },
      onDone: () {
        if (identical(sub, _old)) {
          _old = null;
          return;
        }
        if (!identical(_sub, sub)) return;
        _sub = null;
        _dropOld();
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
    _dropOld();
    _setConnected(false);
    switch (reason) {
      case 'token_expired':
        // Reconnect with a refreshed session; a short pause, so a token the
        // server still refuses cannot cause a tight loop.
        _freshToken = true;
        _schedule(const Duration(seconds: 1));
      case 'not_found':
        // No topic visible (`me` always is, so not expected): wait for
        // another list.
        _waitForTopics = true;
        onEvent(const LiveStreamEnd('not_found'));
      case 'shutdown':
        _schedule(_serverRetry);
      default: // unavailable, unknown
        _schedule(_nextBackoff(min: const Duration(seconds: 15)));
    }
  }

  Duration _nextBackoff({Duration min = minBackoff}) {
    final d = _backoff < min ? min : _backoff;
    final doubled = d * 2;
    _backoff = doubled > maxBackoff ? maxBackoff : doubled;
    return d;
  }

  void _schedule(Duration delay) {
    if (!_running) return;
    _cancelTimer();
    // ±20 %, so phones do not reconnect in step.
    final jittered = delay * (0.8 + 0.4 * _random.nextDouble());
    scheduled = jittered;
    _timer = Timer(jittered, _connect);
  }
}
