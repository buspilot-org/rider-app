// The live trip behind a bus found in search (server#113). An area file has
// the timetable only; for an operator that works with Buspilot, or one that
// publishes live data itself (server#47), the engine tells the live state of
// the route's trips while the bus's page is open.

import '../data/arrivals.dart';
import '../data/live_api.dart' show overlayLiveTrip;
import '../data/models.dart';
import '../data/publisher_trip.dart';
import 'area_trips.dart';

/// One bus of the timetable with the engine's live state.
class RideLive {
  RideLive._(this.run, this.trip, this._sequences);

  final TripRun run;
  final TripInstance trip;

  /// The stop sequence at each position of the pattern; empty while the
  /// engine tells no stops (long before the bus leaves).
  final List<int> _sequences;

  /// The trip of [views] (a route's trip views) that is [run]: by the
  /// timetable's trip id and the day; from an engine that does not name the
  /// trip by its day, times and stops. Null when none fits, or more than one:
  /// better no live state than another bus's.
  static RideLive? find(TripRun run, List<Json> views, DateTime now) {
    RideLive? found;
    if (!run.operator.isOffice) return _findPublished(run, views, now);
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

  /// [run] among trip rows of the database, which name the trip but not its
  /// stops: only its status counts.
  static RideLive? fromRows(TripRun run, List<Json> rows, DateTime now) => find(run, [
    for (final r in rows)
      {'id': r['id'], 'kind': r['kind'], 'tripId': r['trip_id'], 'serviceDate': r['service_date'], 'status': r['status']},
  ], now);

  /// A run of an imported trip: named by the trip, with the publisher's own
  /// sequence numbers. With other stops than here only a cancellation counts.
  static RideLive? _findPublished(TripRun run, List<Json> views, DateTime now) {
    for (final v in views) {
      if (v['tripId'] != run.trip.id || v['serviceDate'] != formatDate(run.serviceDate)) continue;
      final stops = publisherStops(v, [for (var i = 0; i < run.pattern.stops.length; i++) run.stopAt(i).id]);
      if (stops == null && v['status'] != 'cancelled') return null;
      return RideLive._(run, publisherTrip({'route_id': run.route.id}, v, receivedAt: now), [
        for (final s in stops ?? const <Json>[]) (s['sequence'] as num).toInt(),
      ]);
    }
    return null;
  }

  static List<int>? _fits(TripRun run, Json v) {
    if (v['kind'] != 'scheduled' || v['serviceDate'] != formatDate(run.serviceDate)) return null;
    final last = run.pattern.stops.length - 1;
    final stops = [
      for (final s in v['stops'] as List? ?? const [])
        if (s is Map && s['sequence'] is num) s,
    ]..sort((a, b) => (a['sequence'] as num).compareTo(b['sequence'] as num));
    final same =
        stops.length == last + 1 &&
        stops.indexed.every((e) => switch (e.$2['stop']) {
          {'id': final String id} => id == run.stopAt(e.$1).id,
          _ => true,
        });
    final sequences = [
      if (same)
        for (final s in stops) (s['sequence'] as num).toInt(),
    ];
    // Its stops may just have been changed: then only its status counts.
    if (v['tripId'] case final String id) return id == run.trip.id ? sequences : null;
    bool at(Object? time, DateTime expected) => tryParseTime(time)?.isAtSameMomentAs(expected) ?? false;
    if (!at(v['scheduledStart'], run.midnight.add(Duration(seconds: run.trip.start)))) return null;
    if (v['scheduledEnd'] != null && !at(v['scheduledEnd'], run.arrivalAt(last))) return null;
    return stops.isEmpty || same ? sequences : null;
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

  bool get cancelled => trip.status == TripStatus.cancelled;

  bool get finished => trip.status == TripStatus.completed;

  /// Cancelled or finished: true without any later news too.
  bool get over => cancelled || finished;

  /// The bus has left [visit]'s stop: told by the engine, not assumed from
  /// the time.
  bool left(Visit visit) =>
      finished ||
      visit.kind == VisitKind.passed && const {StopState.departed, StopState.passed}.contains(visit.event?.state);

  /// The engine knows where the bus is now, and when it comes to [visit]'s
  /// stop.
  bool knows(Visit visit) =>
      visit.kind != VisitKind.passed &&
      !visit.timetableOnly &&
      !(trip.live?.stale ?? true) &&
      trip.offRouteSince == null &&
      (visit.kind == VisitKind.atStop || visit.event?.eta != null);
}
