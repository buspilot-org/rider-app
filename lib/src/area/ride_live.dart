// The live trip behind a bus found in search (server#113). An area file has
// the timetable only; for an operator that works with Buspilot the engine
// tells the live state of the route's trips while the bus's page is open.

import '../data/arrivals.dart';
import '../data/live_api.dart' show overlayLiveTrip;
import '../data/models.dart';
import 'area_trips.dart';

/// One bus of the timetable with the engine's live state.
class RideLive {
  RideLive._(this.run, this.trip, this._sequences);

  final TripRun run;
  final TripInstance trip;

  /// The stop sequence at each position of the pattern; empty while the
  /// engine tells no stops (long before the bus leaves).
  final List<int> _sequences;

  /// The trip of [views] (a route's trip views) that is [run]. The views do
  /// not name the trip of the timetable, so it is found by its day, its times
  /// and its stops. Null when none fits, or more than one: better no live
  /// state than another bus's.
  static RideLive? find(TripRun run, List<Json> views, DateTime now) {
    RideLive? found;
    for (final v in views) {
      final sequences = _fits(run, v);
      if (sequences == null) continue;
      if (found != null) return null;
      found = RideLive._(
        run,
        TripInstance(
          overlayLiveTrip({
            'id': v['id'],
            'kind': v['kind'],
            'route_id': run.route.id,
            'service_date': v['serviceDate'],
          }, v, receivedAt: now),
        ),
        sequences,
      );
    }
    return found;
  }

  static List<int>? _fits(TripRun run, Json v) {
    if (v['kind'] != 'scheduled' || v['serviceDate'] != formatDate(run.serviceDate)) return null;
    bool at(Object? time, DateTime expected) => tryParseTime(time)?.isAtSameMomentAs(expected) ?? false;
    final last = run.pattern.stops.length - 1;
    if (!at(v['scheduledStart'], run.midnight.add(Duration(seconds: run.trip.start)))) return null;
    if (v['scheduledEnd'] != null && !at(v['scheduledEnd'], run.arrivalAt(last))) return null;
    final stops = [
      for (final s in v['stops'] as List? ?? const [])
        if (s is Map && s['sequence'] is num) s,
    ]..sort((a, b) => (a['sequence'] as num).compareTo(b['sequence'] as num));
    if (stops.isEmpty) return const [];
    if (stops.length != last + 1) return null;
    for (final (i, s) in stops.indexed) {
      if (s['stop'] case {'id': final String id} when id != run.stopAt(i).id) return null;
    }
    return [for (final s in stops) (s['sequence'] as num).toInt()];
  }

  /// The bus at [position] of the pattern.
  Visit visitAt(int position, DateTime now) => visitOfLiveTrip(
    trip,
    _sequences.isEmpty ? -1 : _sequences[position],
    now,
    scheduled: run.arrivalAt(position),
    departure: run.departureAt(position),
    origin: position == 0,
    terminal: position == run.pattern.stops.length - 1,
  );

  /// The engine knows where the bus is now, and when it comes to [visit]'s
  /// stop.
  bool knows(Visit visit) =>
      !(trip.live?.stale ?? true) &&
      trip.offRouteSince == null &&
      (visit.kind == VisitKind.atStop || visit.event?.eta != null);
}
