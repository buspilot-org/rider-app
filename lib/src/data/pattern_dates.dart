// An operator's old and new timetable side by side (rider-app#249): a pattern
// can have a first and a last day, and the app shows those of the day the
// rider looks at. Worked out from the phone's own copy, so the day changes
// without new data.
import 'arrivals.dart';
import 'models.dart';

extension PatternDates on TripPattern {
  /// Whether its trips can start on [day] (a UTC midnight date). The last day
  /// itself has none any more: it is there for the night buses of the day
  /// before.
  bool usedOn(DateTime day) => !startsAfter(day) && !isOverOn(day);

  bool startsAfter(DateTime day) => validFrom?.isAfter(day) ?? false;

  bool isOverOn(DateTime day) => validUntil != null && !day.isBefore(validUntil!);
}

/// Those of [patterns] to show for [day]: the ones used then; between two
/// timetables the next one, after the last one the last.
List<TripPattern> patternsOn(List<TripPattern> patterns, DateTime day) {
  final used = patterns.where((p) => p.usedOn(day)).toList();
  if (used.isNotEmpty) return used;
  final next = patterns.where((p) => p.startsAfter(day) && !p.isOverOn(p.validFrom!)).toList();
  if (next.isNotEmpty) {
    final first = next.map((p) => p.validFrom!).reduce((a, b) => a.isBefore(b) ? a : b);
    return next.where((p) => p.validFrom == first).toList();
  }
  final ended = patterns.where((p) => p.validUntil != null).toList();
  if (ended.isEmpty) return patterns;
  final last = ended.map((p) => p.validUntil!).reduce((a, b) => a.isAfter(b) ? a : b);
  return ended.where((p) => p.validUntil == last).toList();
}

/// Whether two patterns of a route go the same way: in the same direction or,
/// where the data has none, to the same last stop.
bool sameWay(TripPattern a, TripPattern b) => a.direction != null && b.direction != null
    ? a.direction == b.direction
    : a.stops.lastOrNull?.stopId == b.stops.lastOrNull?.stopId;

/// The patterns that take over from [shown] after [day]: the upcoming ones of
/// [patterns] that go the same way.
List<TripPattern> patternsAfter(List<TripPattern> patterns, List<TripPattern> shown, DateTime day) => [
  for (final p in patterns)
    if (p.startsAfter(day) && shown.any((s) => sameWay(p, s))) p,
];

extension PatternDatesCatalog on Catalog {
  DateTime _today(BusRoute r, DateTime now) => serviceDay(locationOf(operator(r.operatorId)), now);

  /// [positionsOf] with those of today's timetable first, then of upcoming
  /// ones, then of those that are over.
  List<StopPosition> positionsNow(String stopId, DateTime now) {
    final all = positionsOf(stopId);
    bool used(StopPosition p) => p.pattern.usedOn(_today(p.route, now));
    bool over(StopPosition p) => p.pattern.isOverOn(_today(p.route, now));
    return [
      ...all.where(used),
      ...all.where((p) => !used(p) && !over(p)),
      ...all.where((p) => !used(p) && over(p)),
    ];
  }

  /// The routes that stop at [stopId] or will: not those that only did under
  /// a timetable that is over.
  List<BusRoute> routesServing(String stopId, DateTime now) {
    final here = {
      for (final p in positionsOf(stopId))
        if (!p.pattern.isOverOn(_today(p.route, now))) p.route.id,
    };
    return [
      for (final r in routesAt(stopId))
        if (here.contains(r.id)) r,
    ];
  }

  /// The first day buses of the routes in [routeIds] (null: any) stop at
  /// [stopId], where that is still to come; else null.
  DateTime? servedFrom(String stopId, DateTime now, {bool Function(String routeId)? routes, String? tripId}) {
    DateTime? first;
    for (final p in positionsOf(stopId)) {
      if (!(routes?.call(p.route.id) ?? true)) continue;
      if (tripId != null && !p.pattern.trips.any((t) => t.id == tripId)) continue;
      final today = _today(p.route, now);
      if (p.pattern.isOverOn(today)) continue;
      if (!p.pattern.startsAfter(today)) return null;
      if (first == null || p.pattern.validFrom!.isBefore(first)) first = p.pattern.validFrom;
    }
    return first;
  }
}
