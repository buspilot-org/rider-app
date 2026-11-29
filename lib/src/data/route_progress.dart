import 'arrivals.dart';
import 'models.dart';

/// Where the bus of an active trip is along its stops, in stop units: 2.0 is
/// at the third stop, 2.4 is 40 % of the way from the third to the fourth.
///
/// The share between two stops is by time (from the departure at the last
/// stop to the ETA at the next), so it needs no coordinates and works for
/// arrival-only riders too. The map places the bus at its real position.
class BusProgress {
  const BusProgress(this.position, {required this.atStop});

  final double position;

  /// The bus stands at stop [from].
  final bool atStop;

  /// The last stop the bus reached.
  int get from => position.floor();

  /// The share of the way to the next stop, 0 to 1.
  double get share => position - from;
}

/// Never draw the bus closer to the next stop than this before it arrives:
/// an ETA that slips must not look like the bus is there.
const _maxShare = 0.9;

/// The bus along [visits] (one per stop, in route order, of one trip) at
/// [now]; null when the trip is not on its way or has not reached its first
/// stop yet.
BusProgress? busProgress(List<Visit?> visits, DateTime now) {
  final active = visits.any((v) => v?.instance?.status == TripStatus.active);
  if (!active) return null;
  var reached = -1;
  for (var i = 0; i < visits.length; i++) {
    final kind = visits[i]?.kind;
    if (kind == VisitKind.passed || kind == VisitKind.atStop) reached = i;
  }
  if (reached < 0) return null;
  if (visits[reached]!.kind == VisitKind.atStop || reached == visits.length - 1) {
    return BusProgress(reached.toDouble(), atStop: visits[reached]!.kind == VisitKind.atStop);
  }
  final start = visits[reached]!.time;
  final next = visits[reached + 1];
  final end = next?.time ?? next?.scheduled;
  var share = 0.5;
  if (start != null && end != null && end.isAfter(start)) {
    share = now.difference(start).inMilliseconds / end.difference(start).inMilliseconds;
  }
  return BusProgress(reached + share.clamp(0.0, _maxShare), atStop: false);
}

/// The index of the next stop the bus has not reached (or is approaching),
/// after the last one it reached (a stop without an event behind the bus
/// is not "next"); -1 when none (finished, cancelled).
int nextStopIndex(List<Visit?> visits) {
  var start = 0;
  for (var i = 0; i < visits.length; i++) {
    final kind = visits[i]?.kind;
    if (kind == VisitKind.passed || kind == VisitKind.atStop) start = i + 1;
  }
  // Without any live state the timetable decides (passed by time).
  if (visits.every((v) => v?.event == null)) start = 0;
  for (var i = start; i < visits.length; i++) {
    final v = visits[i];
    if (v != null && v.kind != VisitKind.passed && v.kind != VisitKind.atStop && v.kind != VisitKind.cancelled) return i;
  }
  return -1;
}

/// How a stop the bus has left is labelled: it stood there (出発済み), it
/// went past without stopping (通過), or unknown (no live data; the
/// timetable time is over).
enum LeftHow { departed, passedBy, unknown }

LeftHow leftHow(Visit visit) => switch (visit.event?.state) {
  StopState.departed => LeftHow.departed,
  StopState.passed => visit.event!.arrivedAt != null ? LeftHow.departed : LeftHow.passedBy,
  _ => LeftHow.unknown,
};
