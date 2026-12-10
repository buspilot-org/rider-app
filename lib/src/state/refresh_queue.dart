/// What a refresh loads, from least to most (rider-app#140).
enum RefreshLevel {
  /// The live state of today's trips.
  live,

  /// Which trips exist, and their live state.
  trips,

  /// The parts of the catalog the topic stream says changed (rider-app#148),
  /// and the live state; which trips exist only when asked as well
  /// ([RefreshQueue.withTrips]).
  delta,

  /// The catalog, the trips and their live state.
  catalog,
}

/// Runs one refresh at a time. A request during a running refresh runs
/// once more afterwards, at the most asked level (so a change just made is
/// never missed), and completes with it. Part of `AppState`.
class RefreshQueue {
  RefreshQueue(this._run);

  final Future<void> Function(RefreshLevel level) _run;

  Future<void>? _inflight;

  /// What to load once more after the running refresh (null: nothing).
  RefreshLevel? _again;

  /// A `trips` request merged into the next run (a `delta` ranks above it
  /// but does not read the trips by itself).
  bool _againTrips = false;

  /// The run now was asked to read which trips exist too.
  bool withTrips = false;

  /// The running refresh (with what runs after it), or null.
  Future<void>? get inflight => _inflight;

  /// Loads [level] (at least) once more after the running refresh.
  void again(RefreshLevel level) {
    if (level == RefreshLevel.trips) _againTrips = true;
    final a = _again;
    _again = a == null || level.index > a.index ? level : a;
  }

  Future<void> request(RefreshLevel level) {
    if (_inflight != null) {
      again(level);
      return _inflight!;
    }
    return _inflight = () async {
      try {
        RefreshLevel? next = level;
        while (next != null) {
          withTrips = next == RefreshLevel.trips || _againTrips;
          _again = null;
          _againTrips = false;
          await _run(next);
          next = _again;
        }
      } finally {
        _inflight = null;
        withTrips = false;
      }
    }();
  }
}
