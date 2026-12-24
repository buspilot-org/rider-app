// The last stops of a live trip in any order (server#120, rider-app#200):
// the bus serves them as the day brings, so nothing here may suggest an
// order, a next stop or an arrival time before the engine gives one.
import 'arrivals.dart';
import 'models.dart';
import 'route_progress.dart';

/// Where the stops in any order of a trip stand; [stops] is empty for a trip
/// whose stops are all in order.
class AnyOrder {
  AnyOrder._(this.trip, this.stops, this.served, this.open);

  factory AnyOrder.of(TripInstance trip) {
    final stops = trip.anyOrderStops;
    if (stops.isEmpty) return AnyOrder._(trip, const [], const [], const []);
    final events = {for (final e in trip.events) e.sequence: e};
    final served = <(DateTime, PlannedStop)>[];
    final open = <PlannedStop>[];
    for (final s in stops) {
      final e = events[s.sequence];
      if (e != null && e.reached) {
        served.add((e.arrivedAt ?? e.passedAt ?? e.departedAt ?? DateTime.utc(1970), s));
      } else {
        open.add(s);
      }
    }
    served.sort((a, b) {
      final byTime = a.$1.compareTo(b.$1);
      return byTime != 0 ? byTime : a.$2.sequence.compareTo(b.$2.sequence);
    });
    return AnyOrder._(trip, stops, [for (final (_, s) in served) s], open);
  }

  final TripInstance trip;

  /// The stops in any order, as planned.
  final List<PlannedStop> stops;

  /// Those the bus has reached, in the order it did.
  final List<PlannedStop> served;

  /// Those it has not reached, as planned.
  final List<PlannedStop> open;

  bool contains(int sequence) => stops.any((s) => s.sequence == sequence);

  /// Whether [sequence] is one of several stops that may come next.
  bool undecided(int sequence) =>
      trip.status != TripStatus.completed &&
      trip.status != TripStatus.cancelled &&
      open.length >= 2 &&
      open.any((s) => s.sequence == sequence);

  /// The stop the trip ends at: known once at most one is open. Of a
  /// finished trip the one served last, also when others were left out.
  int? get lastSequence {
    if (open.isEmpty || trip.status == TripStatus.completed) return served.lastOrNull?.sequence;
    return open.length == 1 ? open.first.sequence : null;
  }

  /// The latest planned time: no stop is late before it (as the engine).
  DateTime? get due {
    DateTime? latest;
    for (final s in stops) {
      final at = s.planned;
      if (at != null && (latest == null || at.isAfter(latest))) latest = at;
    }
    return latest;
  }
}

/// The planned stops of [trip] as a list shows them: in order, then the
/// stops in any order the bus has served, as it served them, then the open
/// ones.
List<PlannedStop> stopsAsServed(TripInstance trip) {
  final order = AnyOrder.of(trip);
  if (order.stops.isEmpty) return trip.plannedStops;
  return [
    for (final s in trip.plannedStops)
      if (!order.contains(s.sequence)) s,
    ...order.served,
    ...order.open,
  ];
}

/// The next stop of a live trip that the bus has not left yet, with its
/// visit; null when all stops are done, the trip is cancelled, or the next
/// stop is not decided yet ([nextStopUndecided]).
({PlannedStop stop, Visit visit})? nextLiveStop(TripInstance trip, DateTime now) {
  final stops = stopsAsServed(trip);
  final visits = [for (final s in stops) liveVisitAt(trip, s.sequence, now)];
  final onceServed = visits.any((v) => v != null && v.anyOrder && (v.event?.reached ?? false));
  for (var i = 0; i < stops.length; i++) {
    final v = visits[i];
    if (v == null) continue;
    if (v.kind == VisitKind.cancelled) return null;
    if (v.kind == VisitKind.passed) continue;
    // Stops before one in any order that was served are behind the bus.
    if (!v.anyOrder && onceServed) continue;
    if (!v.anyOrder || v.kind == VisitKind.atStop) return (stop: stops[i], visit: v);
  }
  final next = nextStopIndex(visits);
  return next < 0 || !visits[next]!.anyOrder ? null : (stop: stops[next], visit: visits[next]!);
}

/// The bus is on its way, several stops may come next and it is not clearly on its way to one.
bool nextStopUndecided(TripInstance trip, DateTime now) =>
    trip.status == TripStatus.active &&
    nextLiveStop(trip, now) == null &&
    trip.plannedStops.any((s) => liveVisitAt(trip, s.sequence, now)?.awaitsOrder ?? false);
