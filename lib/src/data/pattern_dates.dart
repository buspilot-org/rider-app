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

/// Whether two patterns of a route go the same way: in the same direction;
/// where the data has none, from one stop both have to the next in the same
/// order more often than in the other (a loop has the same first and last
/// stop either way).
bool sameWay(TripPattern a, TripPattern b) {
  if (a.direction != null && b.direction != null) return a.direction == b.direction;
  final both = {for (final s in a.stops) s.stopId}.intersection({for (final s in b.stops) s.stopId});
  Set<(String, String)> steps(TripPattern p) {
    final stops = [
      for (final s in p.stops)
        if (both.contains(s.stopId)) s.stopId,
    ];
    return {for (var i = 1; i < stops.length; i++) (stops[i - 1], stops[i])};
  }

  final (ofA, ofB) = (steps(a), steps(b));
  final along = ofA.where(ofB.contains).length;
  final against = ofA.where((s) => ofB.contains((s.$2, s.$1))).length;
  if (along != against) return along > against;
  return a.stops.lastOrNull?.stopId == b.stops.lastOrNull?.stopId;
}

/// How much of [old]'s way [p] keeps: stops both have count for it, others
/// against it.
int _likeness(TripPattern old, TripPattern p) {
  final before = {for (final s in old.stops) s.stopId};
  return p.stops.fold(0, (n, s) => n + (before.contains(s.stopId) ? 1 : -1));
}

/// The one of [patterns] that comes in the place of [old]: the same way, if
/// possible past [stopId], and most like it.
TripPattern? successorOf(TripPattern old, Iterable<TripPattern> patterns, {String? stopId}) {
  final same = patterns.where((p) => sameWay(old, p)).toList();
  final there = same.where((p) => p.stops.any((s) => s.stopId == stopId)).toList();
  TripPattern? best;
  for (final p in there.isEmpty ? same : there) {
    if (best == null || _likeness(old, p) > _likeness(old, best)) best = p;
  }
  return best;
}

/// The patterns that take over from [shown] after [day]: of the upcoming ones
/// of [patterns], for each first day, those most like it; all that go its way
/// where it is the only one that does so on [day].
List<TripPattern> patternsAfter(List<TripPattern> patterns, List<TripPattern> shown, DateTime day) {
  final upcoming = <DateTime, List<TripPattern>>{};
  for (final p in patterns) {
    if (p.startsAfter(day)) (upcoming[p.validFrom!] ??= []).add(p);
  }
  final out = <TripPattern>{};
  for (final group in upcoming.values) {
    for (final s in shown) {
      final best = successorOf(s, group);
      if (best == null) continue;
      final like = _likeness(s, best);
      final only = !patterns.any((p) => p.usedOn(day) && !shown.contains(p) && sameWay(s, p));
      out.addAll(group.where((p) => sameWay(s, p) && (only || _likeness(s, p) == like)));
    }
  }
  return out.toList();
}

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

  /// The places in [positionsNow] that are not over: a bus stops there, will,
  /// or (last night's, by [instances]; first) is still on its way.
  List<StopPosition> positionsServed(String stopId, DateTime now, {List<TripInstance> instances = const []}) {
    final night = <StopPosition>[], others = <StopPosition>[];
    for (final p in positionsNow(stopId, now)) {
      final today = _today(p.route, now);
      if (!p.pattern.isOverOn(today)) {
        others.add(p);
      } else if (p.pattern.validUntil == today &&
          stillOnTheWay(catalog: this, route: p.route, pattern: p.pattern, instances: instances, now: now)) {
        night.add(p);
      }
    }
    return [...night, ...others];
  }

  /// The routes that stop at [stopId] or will: not those that only did under
  /// a timetable that is over.
  List<BusRoute> routesServing(String stopId, DateTime now, {List<TripInstance> instances = const []}) {
    final here = {for (final p in positionsServed(stopId, now, instances: instances)) p.route.id};
    return [
      for (final r in routesAt(stopId))
        if (here.contains(r.id)) r,
    ];
  }

  /// For the routes that stop at [stopId] only from a later day on: that day.
  /// With [tripId]: of the route of this trip.
  Map<String, DateTime> servedFrom(String stopId, DateTime now, {String? tripId}) {
    final first = <String, DateTime?>{};
    for (final p in positionsOf(stopId)) {
      if (tripId != null && !p.pattern.trips.any((t) => t.id == tripId)) continue;
      final today = _today(p.route, now);
      if (p.pattern.isOverOn(today)) continue;
      final id = p.route.id;
      final from = p.pattern.startsAfter(today) ? p.pattern.validFrom : null;
      final known = first[id];
      first[id] = from == null || (first.containsKey(id) && known == null)
          ? null
          : known == null || from.isBefore(known)
          ? from
          : known;
    }
    return {for (final MapEntry(:key, :value) in first.entries) key: ?value};
  }
}
