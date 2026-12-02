// One change when no bus goes directly (rider-app#68): ride to a stop of the
// same name in the same area, then take another bus from there. Planned on
// the phone from the timetable, like direct rides.

import 'area_places.dart';
import 'area_search.dart';
import 'area_trips.dart';

/// Two buses with one change at a stop of the same name (the poles may
/// differ: one on each side of the road).
class Transfer {
  Transfer(this.first, this.second);

  final Ride first;
  final Ride second;

  DateTime get departure => first.departure;
  DateTime get arrival => second.arrival;
  Duration get duration => arrival.difference(departure);

  /// From getting off the first bus to the second one leaving.
  Duration get wait => second.departure.difference(first.arrival);

  /// The second bus leaves from another pole than the first one stops at.
  bool get otherPole => first.toStop.id != second.fromStop.id;

  /// Stable id, e.g. for widget keys.
  String get key => '${first.run.key}>${second.run.key}';
}

/// Least time between getting off and the next bus leaving: enough to cross
/// the road to the other pole.
const minChange = Duration(minutes: 3);

/// Longest wait between the two buses worth offering.
const maxWait = Duration(minutes: 90);

/// Trips from [from] to [to] with one change, leaving from [now] on, for
/// [within], soonest first. Only for stops of one area; the change is at
/// one stop (poles of one name close together), of any operator there. A trip is left
/// out when another leaves later and arrives no later.
List<Transfer> oneChangeRides(
  StopGroup from,
  StopGroup to,
  DateTime now, {
  Duration within = const Duration(hours: 30),
  int limit = 6,
}) {
  if (from.area.id != to.area.id || from.area.version != to.area.version || from.key == to.key) return const [];
  final area = from.area;

  // Places after a pole of [from] on some pattern, and before a pole of
  // [to]: same name and close together (same-name stops in other towns are
  // other places, see [stopPlaces]).
  final places = placeIndex(area);
  Map<String, StopGroup> reachable(StopGroup g, {required bool after}) => {
    for (final s in g.stopIndexes)
      for (final v in area.visits[s] ?? const <({int pattern, int position})>[])
        for (final (pos, stop) in area.patterns[v.pattern].stops.indexed)
          if (after ? pos > v.position : pos < v.position) places[stop].key: places[stop],
  };
  final before = reachable(to, after: false);
  final ends = {...from.stopIndexes, ...to.stopIndexes};
  final changes = [
    for (final e in reachable(from, after: true).entries)
      if (before.containsKey(e.key) && !e.value.stopIndexes.any(ends.contains)) e.value,
  ];

  final all = <Transfer>[];
  for (final at in changes) {
    final firsts = directRides(from, at, now, within: within);
    if (firsts.isEmpty) continue;
    final seconds = directRides(at, to, now, within: within + maxWait + const Duration(hours: 3));
    for (final a in firsts) {
      final earliest = a.arrival.add(minChange);
      final latest = a.arrival.add(maxWait);
      Ride? best;
      for (final b in seconds) {
        if (b.departure.isBefore(earliest)) continue;
        if (b.departure.isAfter(latest)) break;
        if (b.run.key == a.run.key) continue;
        if (best == null || b.arrival.isBefore(best.arrival)) best = b;
      }
      if (best != null) all.add(Transfer(a, best));
    }
  }

  // Latest departure first: keep a trip only if it arrives before every
  // trip that leaves at the same time or later.
  all.sort((a, b) {
    final d = b.departure.compareTo(a.departure);
    return d != 0 ? d : a.arrival.compareTo(b.arrival);
  });
  final kept = <Transfer>[];
  DateTime? bestArrival;
  for (final t in all) {
    if (bestArrival != null && !t.arrival.isBefore(bestArrival)) continue;
    kept.add(t);
    bestArrival = t.arrival;
  }
  return kept.reversed.take(limit).toList();
}
