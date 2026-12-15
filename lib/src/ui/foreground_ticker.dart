import 'dart:async';

import 'package:flutter/widgets.dart';

/// A periodic timer that runs only while its screen can be seen: the app is
/// in the foreground (resumed or inactive, as in split screen) and the
/// screen is on top ([current]). Hidden, it does not wake the phone at all
/// (rider-app#143).
///
/// Back on screen, it ticks right after the current frame if a tick was
/// missed (one [interval] has passed since the last one), else when the
/// interval since the last tick is over; then every [interval]. With
/// [catchUpOnResume] false that is only when the screen comes back on top,
/// not when the app does (the app refreshes by itself then).
class ForegroundTicker {
  ForegroundTicker({required this.interval, required this.onTick, required this.clock, this.catchUpOnResume = true});

  final Duration interval;
  final void Function() onTick;
  final DateTime Function() clock;
  final bool catchUpOnResume;

  Timer? _timer;
  AppLifecycleListener? _listener;
  bool _current = true;
  bool _foreground = true;
  DateTime? _last;

  /// The timer runs now (for tests).
  @visibleForTesting
  bool get running => _timer != null;

  /// Starts watching the app's lifecycle; the first tick is one [interval]
  /// from now.
  void start() {
    _listener = AppLifecycleListener(onStateChange: _onState);
    _foreground = _visible(WidgetsBinding.instance.lifecycleState);
    _last = clock();
    _update(catchUp: false);
  }

  /// The screen is on top (true) or covered by another one.
  set current(bool value) {
    if (value == _current) return;
    _current = value;
    _update(catchUp: true);
  }

  static bool _visible(AppLifecycleState? s) => s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;

  void _onState(AppLifecycleState s) {
    final foreground = _visible(s);
    if (foreground == _foreground) return;
    _foreground = foreground;
    _update(catchUp: catchUpOnResume);
  }

  void _update({required bool catchUp}) {
    if (_listener == null) return;
    if (!_current || !_foreground) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return;
    final last = _last;
    final elapsed = last == null ? interval : clock().difference(last);
    if (elapsed >= Duration.zero && elapsed < interval) {
      // Keeps the period: a short cover does not put the next tick off.
      _timer = Timer(interval - elapsed, _tickAndRepeat);
    } else if (catchUp) {
      // Not at once: this runs during a build (didChangeDependencies), and
      // a tick may notify listeners. The timer stands for it meanwhile.
      _timer = Timer.periodic(interval, (_) => _tick());
      _last = clock();
      scheduleMicrotask(() {
        if (_timer != null) onTick();
      });
    } else {
      _last = clock();
      _timer = Timer.periodic(interval, (_) => _tick());
    }
  }

  void _tickAndRepeat() {
    _tick();
    _timer = Timer.periodic(interval, (_) => _tick());
  }

  void _tick() {
    _last = clock();
    onTick();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _listener?.dispose();
    _listener = null;
  }
}
