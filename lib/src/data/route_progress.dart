import 'arrivals.dart';
import 'models.dart';

/// Where the bus of an active trip is along its stops, in stop units: 2.0 is
/// at the third stop, 2.4 is 40 % of the way from the third to the fourth.
///
/// The share between two stops is by time (from the departure at the last
/// stop to the ETA at the next), so it needs no coordinates and works for
/// arrival-only riders too. The map places the bus at its real position.
class BusProgress {
  const BusProgress(this.position, {required this.atStop, this.estimate = false});

  final double position;

  /// The bus stands at stop [from].
  final bool atStop;

  /// Where the bus should be by the timetable ([timetableProgress]), not
  /// where it is: drawn hollow, worded 時刻表では (rider-app#80).
  final bool estimate;

  /// The last stop the bus reached.
  int get from => position.floor();

  /// The share of the way to the next stop, 0 to 1.
  double get share => position - from;
}

/// Never draw the bus closer to the next stop than this before it arrives:
/// an ETA that slips must not look like the bus is there.
const _maxShare = 0.9;

/// Where the bus is drawn after the last stop it reached while the order of
/// the next ones is open: still next to that stop, on its way to none.
const _undecidedShare = 0.4;

/// The bus along [visits] (one per stop, in route order, of one trip) at
/// [now]; null when the trip is not on its way or has not reached its first
/// stop yet. A timetable-only trip gets its estimate ([timetableProgress]).
BusProgress? busProgress(List<Visit?> visits, DateTime now) {
  final active = visits.any((v) => v?.instance?.status == TripStatus.active);
  if (!active) return timetableProgress(visits, now);
  var reached = -1;
  for (var i = 0; i < visits.length; i++) {
    final kind = visits[i]?.kind;
    if (kind == VisitKind.passed || kind == VisitKind.atStop) reached = i;
  }
  if (reached < 0) return null;
  if (visits[reached]!.kind == VisitKind.atStop || reached == visits.length - 1) {
    return BusProgress(reached.toDouble(), atStop: visits[reached]!.kind == VisitKind.atStop);
  }
  // The next stop the bus calls at; those it leaves out it only drives by.
  final ahead = visits.indexWhere((v) => v?.kind != VisitKind.skipped, reached + 1);
  if (ahead < 0) return BusProgress(reached.toDouble(), atStop: false);
  final from = visits[reached]!;
  final next = visits[ahead];
  // Several stops may come next: the bus has left the last one, no more.
  if (next?.orderOpen ?? false) return BusProgress(reached + _undecidedShare, atStop: false);
  final end = next?.time ?? (next?.noTime ?? false ? null : next?.scheduled);
  // When it left the last stop may not be known: as long before the next one
  // as the timetable has it.
  var start = from.time;
  if (start == null && end != null) {
    final leaves = from.leaves, due = next?.scheduled;
    if (leaves != null && due != null && !due.isBefore(leaves)) start = end.subtract(due.difference(leaves));
  }
  var share = 0.5;
  if (start != null && end != null && end.isAfter(start)) {
    share = now.difference(start).inMilliseconds / end.difference(start).inMilliseconds;
  }
  return BusProgress(reached + share.clamp(0.0, _maxShare) * (ahead - reached), atStop: false);
}

/// Where a timetable-only bus should be along [visits] (one per stop, in
/// route order, of one trip) at [now], by the timetable (rider-app#80): null
/// before its first departure, once its last stop is gone, and for trips
/// with a trip instance (D7: a Buspilot bus that does not report gets no
/// estimate).
///
/// The bus waits at a stop until that stop is gone ([timetableGoneAfter]
/// after the departure, D3/D10), so it never passes a stop that the list
/// and the card still call 「時刻表では まもなく」. Then it moves on by time
/// and reaches the next stop at that stop's scheduled arrival (at once, if
/// that time is already past). The times are those of the visits, on their
/// service date, so trips after midnight work as any other (rider-app#84).
BusProgress? timetableProgress(List<Visit?> visits, DateTime now) {
  final first = visits.firstOrNull;
  if (first == null || !first.timetableOnly || first.scheduled == null) return null;
  if (visits.any((v) => v != null && !v.timetableOnly)) return null;
  final lastIndex = visits.lastIndexWhere((v) => v != null);
  if (visits[lastIndex]!.kind == VisitKind.passed) return null;
  // The last stop that is gone (the list shows it grey).
  var gone = -1;
  for (var i = 0; i < visits.length; i++) {
    if (visits[i]?.kind == VisitKind.passed) gone = i;
  }
  if (gone < 0) {
    final leaves = first.leaves!;
    if (now.isBefore(leaves)) return null;
    return const BusProgress(0, atStop: true, estimate: true);
  }
  var next = gone + 1;
  while (next < visits.length && visits[next] == null) {
    next++;
  }
  if (next >= visits.length) return null;
  final from = visits[gone]!;
  final start = (from.terminal ? from.scheduled : from.leaves)?.add(timetableGoneAfter);
  final end = visits[next]!.scheduled;
  if (start == null || end == null || !now.isBefore(end) || !end.isAfter(start)) {
    return BusProgress(next.toDouble(), atStop: true, estimate: true);
  }
  final share = (now.difference(start).inMilliseconds / end.difference(start).inMilliseconds).clamp(0.0, 1.0);
  return BusProgress(gone + share * (next - gone), atStop: false, estimate: true);
}

/// The index of the next stop the bus has not reached (or is approaching),
/// after the last one it reached (a stop without an event behind the bus
/// is not "next"); -1 when none (finished, cancelled). Of several open stops
/// in any order (server#120) it is the one the engine gives an arrival time
/// for, and -1 while there is none.
int nextStopIndex(List<Visit?> visits) {
  final group = visits.indexWhere((v) => v?.anyOrder ?? false);
  if (group < 0) return _nextInOrder(visits);
  if (!visits.any((v) => v != null && v.anyOrder && (v.event?.reached ?? false))) {
    final before = _nextInOrder(visits.sublist(0, group));
    if (before >= 0) return before;
  }
  var next = -1;
  for (var i = group; i < visits.length; i++) {
    final v = visits[i]!;
    if (v.kind == VisitKind.passed || v.kind == VisitKind.atStop || _notServed(v)) continue;
    if (!v.orderOpen) return i;
    if (v.time != null && (next < 0 || v.time!.isBefore(visits[next]!.time!))) next = i;
  }
  return next;
}

/// The bus does not come: cancelled, or it leaves the stop out.
bool _notServed(Visit v) => v.kind == VisitKind.cancelled || v.kind == VisitKind.skipped;

int _nextInOrder(List<Visit?> visits) {
  var start = 0;
  for (var i = 0; i < visits.length; i++) {
    final kind = visits[i]?.kind;
    if (kind == VisitKind.passed || kind == VisitKind.atStop) start = i + 1;
  }
  // Without any live state the timetable decides (passed by time).
  if (visits.every((v) => v?.event == null)) start = 0;
  for (var i = start; i < visits.length; i++) {
    final v = visits[i];
    if (v != null && v.kind != VisitKind.passed && v.kind != VisitKind.atStop && !_notServed(v)) return i;
  }
  return -1;
}

/// How a done stop is labelled: it stood there (出発済み), it went past
/// without stopping (通過), the trip ended there (到着, the last stop), or
/// unknown (no live data; the timetable time is over). A timetable-only
/// visit is always unknown: we cannot know that the bus arrived.
enum LeftHow { departed, passedBy, arrived, unknown }

LeftHow leftHow(Visit visit) => visit.timetableOnly
    ? LeftHow.unknown
    // A publisher says that the bus was here, not whether it stopped.
    : visit.instance!.fromPublisher
    ? (visit.terminal ? LeftHow.arrived : LeftHow.departed)
    // The last open stop in any order, driven past: no arrival (server#120).
    : visit.anyOrder && visit.event?.state == StopState.passed && visit.event!.arrivedAt == null
    ? LeftHow.passedBy
    : visit.terminal
    ? LeftHow.arrived
    : switch (visit.event?.state) {
  StopState.departed => LeftHow.departed,
  StopState.passed => visit.event!.arrivedAt != null ? LeftHow.departed : LeftHow.passedBy,
  // A finished trip last seen standing here (rider-app#166): it stood there.
  StopState.arrived when visit.kind == VisitKind.passed && visit.event!.arrivedAt != null => LeftHow.departed,
  _ => LeftHow.unknown,
};

/// A row of the compact stop list: a stop (by index), or a run of hidden
/// stops from [from] to [to] (inclusive) shown as one row.
typedef CompactRow = ({int? stop, int from, int to});

/// The compact stop list of follow mode, like a train's door display: the
/// last stop the bus reached, the next two, the terminal, and every stop
/// the rider follows; runs of other stops collapse into one row each.
/// Stops in [revealed] (opened by the rider) stay shown as the bus moves. [next] is the next stop
/// ([nextStopIndex]); [travelled] as in [BusProgress] (-1 before the first
/// stop).
List<CompactRow> compactStops({
  required int count,
  required double travelled,
  required int next,
  required Set<int> followed,
  Set<int> revealed = const {},
}) {
  final shown = <int>{
    if (travelled >= 0 && travelled < count) travelled.floor(),
    if (next >= 0) ...[next, next + 1],
    count - 1,
    ...followed,
    ...revealed,
  }.where((i) => i >= 0 && i < count).toSet();
  final rows = <CompactRow>[];
  var i = 0;
  while (i < count) {
    if (shown.contains(i)) {
      rows.add((stop: i, from: i, to: i));
      i++;
      continue;
    }
    var j = i;
    while (j + 1 < count && !shown.contains(j + 1)) {
      j++;
    }
    if (j == i) {
      // One hidden stop takes no less room than its "1 more" row.
      for (var k = i; k <= j; k++) {
        rows.add((stop: k, from: k, to: k));
      }
    } else {
      rows.add((stop: null, from: i, to: j));
    }
    i = j + 1;
  }
  return rows;
}
