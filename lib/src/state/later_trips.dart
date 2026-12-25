import 'dart:async';

import '../data/models.dart';
import 'app_state.dart';

/// The trips of a route on a later day that are cancelled already
/// (rider-app#240). The app's own trips and the engine's live state are
/// those of today, so a page open for a bus of tomorrow reads them itself:
/// when it opens, then every [maxAge]. Mostly there are none.
class LaterTrips {
  LaterTrips(this._changed);

  /// Called when [rows] came.
  final void Function() _changed;

  static const maxAge = Duration(minutes: 5);
  static const _retryAfter = Duration(seconds: 30);

  /// Trip rows of the database, as in [TripInstance.json]. Kept past
  /// midnight, until the app has the trips of the new day.
  List<Json> rows = const [];

  DateTime? _next;
  int _round = 0;
  bool _closed = false;

  /// Reads the trips of [routeId] on [day] if it is time to, or [now].
  Future<void> look(AppState state, String routeId, DateTime day, {bool now = false}) async {
    final at = state.clock();
    final next = _next;
    // A clock set back does not stop it for long.
    if (!now && next != null && at.isBefore(next) && next.difference(at) <= maxAge) return;
    _next = at.add(maxAge);
    final round = ++_round;
    final all = await state.tripStatesOn(routeId, formatDate(day));
    if (_closed || round != _round) return;
    if (all == null) {
      _next = at.add(_retryAfter);
      return;
    }
    // One that runs already (just after midnight) needs live data, not this.
    final read = [for (final t in all) if (t['status'] == 'cancelled') t];
    if (rows.isEmpty && read.isEmpty) return;
    rows = read;
    _changed();
  }

  void close() => _closed = true;
}
