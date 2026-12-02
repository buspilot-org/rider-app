// Departures at a stop and direct buses between two stops, planned on the
// phone from an area file's timetable. Everything here is "timetable":
// area files carry no live data.

import 'package:timezone/timezone.dart' as tz;

import 'area_data.dart';
import 'area_search.dart';

/// The service date [now] falls on in [loc], as a UTC midnight date.
DateTime serviceDateOf(tz.Location loc, DateTime now) {
  final local = tz.TZDateTime.from(now, loc);
  return DateTime.utc(local.year, local.month, local.day);
}

/// Midnight of the service date [day] in [loc], as a UTC instant.
DateTime _midnight(tz.Location loc, DateTime day) =>
    DateTime.fromMicrosecondsSinceEpoch(tz.TZDateTime(loc, day.year, day.month, day.day).microsecondsSinceEpoch, isUtc: true);

/// One trip of the timetable on one service date.
class TripRun {
  TripRun({required this.area, required this.tripIndex, required this.serviceDate, required this.midnight});

  final AreaData area;
  final int tripIndex;

  /// UTC midnight date.
  final DateTime serviceDate;
  final DateTime midnight;

  AreaTrip get trip => area.trips[tripIndex];
  AreaPattern get pattern => area.patterns[trip.pattern];
  AreaRoute get route => area.routes[pattern.route];
  AreaOperator get operator => area.operators[route.op];

  AreaStop stopAt(int position) => area.stops[pattern.stops[position]];

  DateTime arrivalAt(int position) => midnight.add(Duration(seconds: trip.start + pattern.arrival(position)));
  DateTime departureAt(int position) => midnight.add(Duration(seconds: trip.start + pattern.departure(position)));

  /// Stable id of this run, e.g. for widget keys.
  String get key => '${trip.id}@${serviceDate.toIso8601String().substring(0, 10)}';
}

/// A bus leaving a stop.
class Departure {
  Departure(this.run, this.position);

  final TripRun run;

  /// Position in the pattern where the rider boards.
  final int position;

  DateTime get time => run.departureAt(position);
  AreaStop get stop => run.stopAt(position);

  /// The stop after this one: tells riders which side of the road (which
  /// pole) and which direction.
  AreaStop? get nextStop => position + 1 < run.pattern.stops.length ? run.stopAt(position + 1) : null;

  /// Where the bus says it goes here.
  AreaName? get headsign => run.pattern.headsignAt(position, run.trip.headsign);
}

/// A direct bus from one stop to another.
class Ride {
  Ride(this.run, this.from, this.to);

  final TripRun run;

  /// Positions in the pattern: board at [from], get off at [to].
  final int from;
  final int to;

  DateTime get departure => run.departureAt(from);
  DateTime get arrival => run.arrivalAt(to);
  AreaStop get fromStop => run.stopAt(from);
  AreaStop get toStop => run.stopAt(to);
  AreaStop get nextStop => run.stopAt(from + 1);

  /// Where the bus says it goes where the rider gets on.
  AreaName? get headsign => run.pattern.headsignAt(from, run.trip.headsign);

  /// Stops between boarding and getting off.
  int get stopsBetween => to - from - 1;
  Duration get duration => arrival.difference(departure);
}

/// Runs of [area]'s trips whose service date is yesterday, today or
/// tomorrow (a trip after midnight belongs to yesterday's service date).
Iterable<TripRun> _runs(AreaData area, Iterable<int> patterns, DateTime now) sync* {
  for (final p in patterns) {
    for (final t in area.tripsOf[p] ?? const <int>[]) {
      final trip = area.trips[t];
      final op = area.operators[area.routes[area.patterns[p].route].op];
      final loc = op.location;
      final today = serviceDateOf(loc, now);
      for (final offset in const [-1, 0, 1]) {
        final day = DateTime.utc(today.year, today.month, today.day + offset);
        if (!area.calendars[trip.calendar].runsOn(day)) continue;
        yield TripRun(area: area, tripIndex: t, serviceDate: day, midnight: _midnight(loc, day));
      }
    }
  }
}

/// Buses leaving [stop] from [now] on, for [within], soonest first. The
/// last stop of a trip is not a departure (nobody boards there).
List<Departure> departuresFrom(StopGroup stop, DateTime now, {Duration within = const Duration(hours: 30)}) {
  final area = stop.area;
  final end = now.add(within);
  final members = stop.stopIndexes.toSet();
  final patterns = {
    for (final s in stop.stopIndexes)
      for (final v in area.visits[s] ?? const <({int pattern, int position})>[]) v.pattern,
  };
  final out = <Departure>[];
  for (final run in _runs(area, patterns, now)) {
    final stops = run.pattern.stops;
    for (var pos = 0; pos < stops.length - 1; pos++) {
      if (!members.contains(stops[pos]) || !run.pattern.canBoard(pos)) continue;
      final d = Departure(run, pos);
      final t = d.time;
      if (!t.isBefore(now) && t.isBefore(end)) out.add(d);
    }
  }
  out.sort((a, b) => a.time.compareTo(b.time));
  return out;
}

/// Direct buses from [from] to [to] that leave from [now] on, for [within],
/// soonest first. A trip that passes [from] twice (a loop) gives the ride
/// that arrives first, boarding as late as possible.
List<Ride> directRides(StopGroup from, StopGroup to, DateTime now, {Duration within = const Duration(hours: 30)}) {
  if (from.area.id != to.area.id || from.area.version != to.area.version || from.group == to.group) return const [];
  final area = from.area;
  final end = now.add(within);
  final fromSet = from.stopIndexes.toSet();
  final toSet = to.stopIndexes.toSet();
  final patterns = {
    for (final s in from.stopIndexes)
      for (final v in area.visits[s] ?? const <({int pattern, int position})>[]) v.pattern,
  }.where((p) => area.patterns[p].stops.any(toSet.contains));
  final best = <String, Ride>{};
  for (final run in _runs(area, patterns, now)) {
    final stops = run.pattern.stops;
    int? board;
    for (var pos = 0; pos < stops.length; pos++) {
      if (board != null && toSet.contains(stops[pos]) && run.pattern.canAlight(pos)) {
        final ride = Ride(run, board, pos);
        final dep = ride.departure;
        if (!dep.isBefore(now) && dep.isBefore(end)) {
          final old = best[run.key];
          if (old == null ||
              ride.arrival.isBefore(old.arrival) ||
              (ride.arrival == old.arrival && dep.isAfter(old.departure))) {
            best[run.key] = ride;
          }
        }
        board = null;
      }
      // Board at the latest pass of [from] before reaching [to].
      if (fromSet.contains(stops[pos]) && run.pattern.canBoard(pos)) {
        final dep = run.departureAt(pos);
        if (!dep.isBefore(now)) board = pos;
      }
    }
  }
  final out = best.values.toList()..sort((a, b) => a.departure.compareTo(b.departure));
  return out;
}
