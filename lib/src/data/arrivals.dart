import 'package:timezone/timezone.dart' as tz;

import 'any_order.dart';
import 'live_api.dart' show overlayLiveTrip;
import 'models.dart';

/// What a rider sees for one visit of a bus at a stop.
enum VisitKind {
  /// Not started yet; [Visit.time] is the scheduled time (or the ETA).
  scheduled,

  /// The bus is on its way; [Visit.time] is the ETA. Also a bus that has not
  /// left yet when its publisher tells what to expect (server#47):
  /// [Visit.tripPhase] says which.
  onTheWay,

  /// On its way and late by [Visit.delay].
  delayed,

  /// The bus is at the stop now.
  atStop,

  /// The bus has left or passed the stop; [Visit.time] is when.
  passed,

  /// This trip is cancelled.
  cancelled,

  /// The trip runs, but the bus does not stop here today (a publisher's live
  /// data, server#47); [Visit.time] is null.
  skipped,
}

/// Status of a whole trip, for the route status line.
enum TripPhase { notStarted, onTheWay, finished, cancelled }

/// One run of the bus past a stop (a trip of the pattern on the service day).
class Visit {
  Visit({
    required this.kind,
    required this.scheduled,
    required this.time,
    this.trip,
    this.instance,
    this.tracked,
    this.event,
    this.terminal = false,
    this.origin = false,
    this.departure,
    this.position,
    this.serviceDay,
    this.anyOrder = false,
    this.orderOpen = false,
    this.due,
  });

  final VisitKind kind;

  /// Where the bus stops: route, pattern and stop sequence (timetable
  /// visits; null for a live trip's planned stop).
  final StopPosition? position;

  /// The service date the visit belongs to (a UTC midnight date): a time
  /// past 24:00 belongs to the day before. Null for a live trip's planned
  /// stop.
  final DateTime? serviceDay;

  /// The trip's last stop: the bus arrives there and does not depart, so a
  /// done visit says "arrived", never "departed".
  final bool terminal;

  /// The trip's first stop: the bus departs there (a loop's first pass; its
  /// last pass at the same stop is [terminal]).
  final bool origin;

  /// Scheduled departure from the stop (timetable visits; null for live
  /// trips without a timetable).
  final DateTime? departure;

  /// Scheduled arrival (null for live trips without a timetable).
  final DateTime? scheduled;

  /// The time to show: ETA, scheduled time, or when it arrived / passed.
  final DateTime? time;
  final Trip? trip;
  final TripInstance? instance;

  /// The run whose position is known: [instance], or a publisher's run that
  /// tells only where its bus is ([TripInstance.positionOnly]). The times of
  /// such a visit are the timetable's, so [instance] is null.
  final TripInstance? tracked;
  final StopEvent? event;

  /// One of the last stops of a live trip, served in any order (server#120).
  final bool anyOrder;

  /// Several stops in any order are still open, this one among them.
  final bool orderOpen;

  /// The latest planned time of the stops in any order: none is late before
  /// it. Null for every other stop.
  final DateTime? due;

  /// No arrival time is known for this stop in any order: [time] is null and
  /// [scheduled] is only where it stands in the plan.
  bool get noTime =>
      anyOrder &&
      time == null &&
      (kind == VisitKind.scheduled || kind == VisitKind.onTheWay || kind == VisitKind.delayed);

  /// The bus may come here next or later: nobody can say yet.
  bool get awaitsOrder => orderOpen && noTime;

  /// The trip is over and the bus was never seen at this stop in any order.
  bool get leftOut => anyOrder && kind == VisitKind.passed && !(event?.reached ?? false);

  /// How late the bus is: against the scheduled departure at the trip's
  /// first stop (the bus leaves there), else the scheduled arrival.
  Duration get delay {
    final base = origin ? (departure ?? scheduled) : (due ?? scheduled);
    return (time != null && base != null) ? time!.difference(base) : Duration.zero;
  }

  /// No trip instance: an open-data timetable without live data (rider-app
  /// #79). Live or timetable is a property of the trip, not the operator.
  /// So is a stop its publisher tells nothing about (server#47).
  bool get timetableOnly {
    final i = instance;
    if (i == null) return true;
    return i.fromPublisher &&
        (kind == VisitKind.scheduled || kind == VisitKind.passed) &&
        i.status != TripStatus.completed &&
        !(event?.reached ?? false);
  }

  /// The bus is on its way and still to come, but only its planned time is
  /// known, and that is over (server#47): late, by how much nobody says.
  bool overdue(DateTime now) =>
      timetableOnly && instance != null && kind == VisitKind.scheduled && time != null && time!.isBefore(now);

  /// The scheduled time the bus leaves the stop: the departure, else the
  /// arrival.
  DateTime? get leaves => departure ?? scheduled;

  TripPhase get tripPhase => switch (instance?.status) {
    TripStatus.cancelled => TripPhase.cancelled,
    TripStatus.completed => TripPhase.finished,
    TripStatus.active => TripPhase.onTheWay,
    _ => TripPhase.notStarted,
  };
}

/// The answer for a followed stop: the next visit today, or why there is none.
class NextArrival {
  NextArrival({required this.next, required this.visits});

  /// The visit to show: the next one that has not passed, else the last one.
  /// Null when there is no bus today.
  final Visit? next;
  final List<Visit> visits;

  bool get noBusToday => visits.isEmpty;
}

/// Within this many minutes (rounded up) a bus is "soon" (まもなく), live or
/// by the timetable, on cards, lists and headlines (D2, rider-app#79).
const soonWithinMinutes = 3;

/// Late by at least this much counts as "delayed".
const delayThreshold = Duration(minutes: 3);

/// A publisher's expected time further past than this counts for nothing: the
/// engine shows a due bus for 3 minutes (server#47).
const _publisherEtaMaxAge = Duration(minutes: 4);

/// A planned trip (a trip instance, no live data yet) counts as passed this
/// long after its time: its bus may still start late.
const _assumePassedAfter = Duration(minutes: 15);

/// A timetable-only visit (no trip instance, e.g. an imported open-data
/// timetable) counts as gone this long after the bus leaves by the
/// timetable (departure, else arrival). Short (rider-app#99): buses are
/// mostly on time, nothing live will come, and a time already past must not
/// look like a bus still to come. A longer stop comes from the data: a
/// departure later than the arrival.
const timetableGoneAfter = Duration(seconds: 15);

tz.Location locationOf(Operator? op) {
  try {
    return tz.getLocation(op?.timezone ?? 'Asia/Tokyo');
  } catch (_) {
    return tz.getLocation('Asia/Tokyo');
  }
}

/// The service date ("today") in the operator's time zone.
DateTime serviceDay(tz.Location loc, DateTime now) {
  final local = tz.TZDateTime.from(now, loc);
  return DateTime.utc(local.year, local.month, local.day);
}

/// Service day + seconds since local midnight, as an instant.
DateTime atOffset(tz.Location loc, DateTime day, int seconds) =>
    tz.TZDateTime(loc, day.year, day.month, day.day).add(Duration(seconds: seconds));

/// A run of the day before is shown at most this long after its bus was
/// due at the last stop (else its time at the stop), whatever its live
/// state: a trip the driver never ended must not stay on today's lists.
const previousDayCap = Duration(hours: 1);

/// The service day before [day] (a UTC midnight date).
DateTime previousDay(DateTime day) => DateTime.utc(day.year, day.month, day.day - 1);

/// A timetable trip on a service day (a UTC midnight date) after today.
typedef LaterTrip = ({String tripId, DateTime day});

/// [later] of [route] as the engine has it in [views] (trip views), as a
/// trip instance: the app reads those of today only, and this bus may be
/// cancelled already. Null when the engine does not list it.
TripInstance? laterInstance(LaterTrip later, BusRoute route, Iterable<Json> views, DateTime now) {
  final date = formatDate(later.day);
  final pattern = route.patterns.where((p) => p.trips.any((t) => t.id == later.tripId)).firstOrNull;
  if (pattern == null) return null;
  for (final v in views) {
    if (v['id'] is! String || v['tripId'] != later.tripId || v['serviceDate'] != date) continue;
    return TripInstance(
      overlayLiveTrip({
        'id': v['id'],
        'kind': v['kind'],
        'trip_id': later.tripId,
        'pattern_id': pattern.id,
        'route_id': route.id,
        'operator_id': route.operatorId,
        'service_date': date,
      }, v, receivedAt: now),
    );
  }
  return null;
}

/// All visits of [pattern] at [sequence] on the service day of [now], from the
/// timetable (trips whose calendar runs today) and the live trip instances,
/// by time. Times past 24:00 belong to the service day before: the previous
/// day's trips that are still on (the visit has not passed, or the bus has
/// not reached the last stop yet) come too, each on its own service date.
/// [later]: also this one trip on a later service day, if it runs then.
List<Visit> visitsAt({
  required Catalog catalog,
  required BusRoute route,
  required TripPattern pattern,
  required int sequence,
  required List<TripInstance> instances,
  required DateTime now,
  LaterTrip? later,
}) {
  final loc = locationOf(catalog.operator(route.operatorId));
  final day = serviceDay(loc, now);
  final stop = pattern.stopAt(sequence);
  if (stop == null) return const [];
  final last = pattern.stops.last.sequence;
  final terminal = last == sequence;
  final origin = !terminal && pattern.stops.first.sequence == sequence;
  final position = (route: route, pattern: pattern, sequence: sequence);

  List<({Visit visit, Trip? trip, TripInstance? instance})> runsOn(DateTime day, {bool previous = false}) {
    final dayKey = formatDate(day);
    final ofDay = instances.where((i) => i.serviceDate == dayKey && i.patternId == pattern.id).toList();
    final out = <({Visit visit, Trip? trip, TripInstance? instance})>[];
    final used = <String>{};
    for (final trip in pattern.trips) {
      TripInstance? instance;
      for (final i in ofDay) {
        if (i.tripId == trip.id) instance = i;
      }
      final calendar = catalog.calendar(trip.calendarId);
      final runs = calendar != null && catalog.runsOn(calendar, day);
      if (!runs && instance == null) continue;
      if (instance != null) used.add(instance.id);
      // The day before: only runs still due around now.
      if (previous &&
          now.isAfter(atOffset(loc, day, trip.startTime + pattern.stops.last.arrivalOffset).add(previousDayCap))) {
        continue;
      }
      final scheduled = atOffset(loc, day, trip.startTime + stop.arrivalOffset);
      final departure = atOffset(loc, day, trip.startTime + stop.departureOffset);
      out.add((
        visit: _visit(
          scheduled,
          trip,
          instance,
          sequence,
          now,
          terminal: terminal,
          origin: origin,
          departure: departure,
          position: position,
          serviceDay: day,
        ),
        trip: trip,
        instance: instance,
      ));
    }
    // Live trips started by a driver, without a timetable entry.
    for (final i in ofDay) {
      if (used.contains(i.id) || i.tripId != null) continue;
      out.add((
        visit: _visit(
          null,
          null,
          i,
          sequence,
          now,
          terminal: terminal,
          origin: origin,
          position: position,
          serviceDay: day,
        ),
        trip: null,
        instance: i,
      ));
    }
    return out;
  }

  /// A run of the day before is still on while its visit here has not
  /// passed or its bus has not reached the last stop. A live trip without
  /// a timetable entry needs a time here, at most [previousDayCap] ago.
  bool stillOn(({Visit visit, Trip? trip, TripInstance? instance}) r, DateTime day) {
    if (r.trip == null) {
      final at = r.visit.scheduled ?? r.visit.time;
      if (at == null || now.isAfter(at.add(previousDayCap))) return false;
    }
    if (!_over(r.visit, now)) return true;
    if (terminal) return false;
    final trip = r.trip;
    final lastStop = pattern.stops.last;
    final atLast = trip == null
        ? _visit(null, null, r.instance, last, now, terminal: true)
        : _visit(
            atOffset(loc, day, trip.startTime + lastStop.arrivalOffset),
            trip,
            r.instance,
            last,
            now,
            terminal: true,
            departure: atOffset(loc, day, trip.startTime + lastStop.departureOffset),
          );
    return !_over(atLast, now);
  }

  final yesterday = previousDay(day);
  final visits = <Visit>[
    for (final r in runsOn(yesterday, previous: true))
      if (stillOn(r, yesterday)) r.visit,
    for (final r in runsOn(day)) r.visit,
    if (later != null && later.day.isAfter(day))
      for (final r in runsOn(later.day))
        if (r.trip?.id == later.tripId) r.visit,
  ];
  visits.sort(_byTime);
  return visits;
}

/// The visit of a bus that is not in the catalog (found in search,
/// server#113) at the stop with [sequence] of its live [trip].
Visit visitOfLiveTrip(
  TripInstance trip,
  int sequence,
  DateTime now, {
  required DateTime scheduled,
  required DateTime departure,
  bool origin = false,
  bool terminal = false,
}) => _visit(scheduled, null, trip, sequence, now, departure: departure, origin: origin, terminal: terminal);

/// Whether [v] is done for the rider: passed, or cancelled (or the stop is
/// left out) and its time is over (as on the home card).
bool _over(Visit v, DateTime now) {
  if (v.kind == VisitKind.passed) return true;
  if (v.kind != VisitKind.cancelled && v.kind != VisitKind.skipped) return false;
  final at = v.scheduled ?? v.time;
  return at == null || now.isAfter(at.add(_assumePassedAfter));
}

/// By time; visits without one (a live trip without times) after the
/// others, in a fixed order.
int _byTime(Visit a, Visit b) {
  final ta = a.scheduled ?? a.time;
  final tb = b.scheduled ?? b.time;
  if (ta != null && tb != null) return ta.compareTo(tb);
  if (ta != null) return -1;
  if (tb != null) return 1;
  return (a.instance?.id ?? '').compareTo(b.instance?.id ?? '');
}

Visit _visit(
  DateTime? scheduled,
  Trip? trip,
  TripInstance? tracked,
  int sequence,
  DateTime now, {
  bool terminal = false,
  bool origin = false,
  DateTime? departure,
  StopPosition? position,
  DateTime? serviceDay,
  bool anyOrder = false,
  bool orderOpen = false,
  DateTime? due,
}) {
  // A publisher that tells only where the bus is: the timetable's times.
  final instance = (tracked?.positionOnly ?? false) ? null : tracked;
  final event = instance?.eventAt(sequence);
  Visit v(VisitKind kind, DateTime? time) => Visit(
    kind: kind,
    scheduled: scheduled,
    time: time,
    trip: trip,
    instance: instance,
    tracked: tracked,
    event: event,
    terminal: terminal,
    origin: origin,
    departure: departure,
    position: position,
    serviceDay: serviceDay,
    anyOrder: anyOrder,
    orderOpen: orderOpen,
    due: due,
  );

  if (instance?.status == TripStatus.cancelled) {
    return v(VisitKind.cancelled, scheduled);
  }
  if (event?.skipped ?? false) return v(VisitKind.skipped, null);

  /// By the timetable: gone shortly after the bus leaves by it. At the first
  /// stop the time to show is the departure; at the last stop the bus only
  /// arrives.
  Visit byTimetable(DateTime scheduled) {
    final leaves = terminal ? scheduled : (departure ?? scheduled);
    final shown = origin ? leaves : scheduled;
    return v(now.isAfter(leaves.add(timetableGoneAfter)) ? VisitKind.passed : VisitKind.scheduled, shown);
  }

  final state = event?.state;
  if (instance != null && instance.fromPublisher) {
    // When the bus was at a stop its publisher does not say: no time.
    if (state == StopState.arrived && instance.status != TripStatus.completed) {
      return v(VisitKind.atStop, event!.arrivedAt);
    }
    if (instance.status == TripStatus.completed || (event?.reached ?? false)) {
      return v(VisitKind.passed, event?.departedAt ?? event?.passedAt ?? event?.arrivedAt);
    }
    var eta = event?.eta;
    // The engine keeps no time this long past: nothing new came from it.
    if (eta != null && now.difference(eta) > _publisherEtaMaxAge) eta = null;
    if (eta == null) {
      if (scheduled == null) return v(VisitKind.scheduled, null);
      final planned = byTimetable(scheduled);
      // On its way and still to come here: late, not gone by the clock.
      final ahead = instance.status == TripStatus.active && event != null;
      return ahead && planned.kind == VisitKind.passed ? v(VisitKind.scheduled, planned.time) : planned;
    }
    final base = origin ? (departure ?? scheduled) : scheduled;
    // An early bus waits for its departure at the first stop.
    if (origin && base != null && eta.isBefore(base)) eta = base;
    // The bus is due but has not been here: it comes now, not in the past.
    if (eta.isBefore(now)) eta = now;
    final late = base != null && eta.difference(base) >= delayThreshold;
    return v(late ? VisitKind.delayed : VisitKind.onTheWay, eta);
  }
  // At the last stop the bus arrives: done once it got there (the engine
  // may still mark it departed), shown with the arrival time.
  if (terminal &&
      (state == StopState.departed ||
          state == StopState.passed ||
          (state == StopState.arrived && instance?.status == TripStatus.completed))) {
    return v(VisitKind.passed, event!.arrivedAt ?? event.departedAt ?? event.passedAt ?? scheduled);
  }
  if (state == StopState.departed || state == StopState.passed) {
    return v(
      VisitKind.passed,
      event!.departedAt ?? event.passedAt ?? event.arrivedAt ?? scheduled,
    );
  }
  // A finished trip is at no stop any more. Its stop states can be older
  // than its status: outside the engine's window around now, route views
  // carry no stops (server#298), so a stop caught as arrived while the trip
  // ran stays arrived.
  if (state == StopState.arrived && instance?.status == TripStatus.completed) {
    return v(VisitKind.passed, event!.arrivedAt ?? scheduled);
  }
  if (state == StopState.arrived) {
    return v(VisitKind.atStop, event!.arrivedAt);
  }
  if (instance?.status == TripStatus.completed) {
    return v(VisitKind.passed, anyOrder ? null : event?.eta ?? scheduled);
  }
  // In any order: only the engine knows a time; the planned one is no guess
  // at it, and the bus may come at any time until the last one is due.
  if (anyOrder && event?.eta == null) {
    if (instance?.status == TripStatus.active) return v(VisitKind.onTheWay, null);
    final over = due != null && now.isAfter(due.add(_assumePassedAfter));
    return v(over ? VisitKind.passed : VisitKind.scheduled, null);
  }
  var eta = event?.eta ?? scheduled;
  if (instance?.status == TripStatus.active) {
    // At the first stop the bus leaves: an early bus waits for the
    // departure, a late one leaves when it gets there.
    final base = origin ? (departure ?? scheduled) : (due ?? scheduled);
    if (origin && base != null && eta != null && eta.isBefore(base)) eta = base;
    final late = base != null &&
        eta != null &&
        eta.difference(base) >= delayThreshold;
    return v(late ? VisitKind.delayed : VisitKind.onTheWay, eta);
  }
  if (instance == null && scheduled != null) return byTimetable(scheduled);
  // A planned trip without live data yet: after its time, assume it has
  // gone (later: the bus may still start late).
  if (eta != null && now.isAfter(eta.add(_assumePassedAfter))) {
    return v(VisitKind.passed, eta);
  }
  return v(VisitKind.scheduled, eta);
}

/// [visitsAt] of several [patterns] with the same stops, by time.
List<Visit> visitsOfPatterns({
  required Catalog catalog,
  required BusRoute route,
  required Iterable<TripPattern> patterns,
  required int sequence,
  required List<TripInstance> instances,
  required DateTime now,
  LaterTrip? later,
}) => [
  for (final p in patterns)
    ...visitsAt(catalog: catalog, route: route, pattern: p, sequence: sequence, instances: instances, now: now, later: later),
]..sort(_byTime);

/// The visit to show on the home card.
NextArrival nextArrival({
  required Catalog catalog,
  required BusRoute route,
  required TripPattern pattern,
  required int sequence,
  required List<TripInstance> instances,
  required DateTime now,
}) => nextArrivalOfPatterns(
  catalog: catalog,
  route: route,
  patterns: [pattern],
  sequence: sequence,
  instances: instances,
  now: now,
);

/// [nextArrival] of several [patterns] with the same stops.
NextArrival nextArrivalOfPatterns({
  required Catalog catalog,
  required BusRoute route,
  required Iterable<TripPattern> patterns,
  required int sequence,
  required List<TripInstance> instances,
  required DateTime now,
}) => _pickNext(
  _withoutDoneTail(
    visitsOfPatterns(
      catalog: catalog,
      route: route,
      patterns: patterns,
      sequence: sequence,
      instances: instances,
      now: now,
    ),
    serviceDay(locationOf(catalog.operator(route.operatorId)), now),
    now,
  ),
  now,
);

/// [visits] without the day before's runs that are done at this stop: on a
/// card they are not news (a day without service still says "no bus
/// today"). The route screen keeps them while the bus is on its way.
List<Visit> _withoutDoneTail(List<Visit> visits, DateTime today, DateTime now) => [
  for (final v in visits)
    if (!(v.serviceDay != null && v.serviceDay!.isBefore(today) && _over(v, now))) v,
];

/// Today's visits of a followed stop: the buses its scope covers, each pass
/// of a loop on its own, on the days of its schedule (a bus after midnight
/// counts on the service day before). Empty when the follow is off today.
List<Visit> followVisits({
  required Catalog catalog,
  required Subscription follow,
  required List<TripInstance> instances,
  required DateTime now,
}) {
  final stopId = follow.stopId;
  if (stopId == null || follow.isLive) return const [];
  final visits = <Visit>[
    for (final p in catalog.positionsOf(stopId))
      if (follow.coversRoute(p.route.id, catalog))
        for (final v in visitsAt(
          catalog: catalog,
          route: p.route,
          pattern: p.pattern,
          sequence: p.sequence,
          instances: instances,
          now: now,
        ))
          if ((follow.tripId == null || v.trip?.id == follow.tripId) &&
              v.serviceDay != null &&
              follow.schedule.covers(v.serviceDay!))
            v,
  ];
  visits.sort(_byTime);
  return visits;
}

/// A one-time follow after its day (the server deletes it a little later).
/// A follow of yesterday lasts while yesterday's buses after midnight
/// (times past 24:00) still come to its stop.
bool followIsOver(Catalog catalog, Subscription follow, DateTime now, {List<TripInstance> instances = const []}) {
  final today = serviceDay(locationOf(catalog.operator(follow.operatorId)), now);
  if (!follow.schedule.isOver(today)) return false;
  if (follow.schedule.date != previousDay(today)) return true;
  return !followVisits(catalog: catalog, follow: follow, instances: instances, now: now).any((v) => !_over(v, now));
}

/// The visit to show on the home card of a followed stop.
NextArrival nextArrivalOfFollow({
  required Catalog catalog,
  required Subscription follow,
  required List<TripInstance> instances,
  required DateTime now,
}) => _pickNext(
  _withoutDoneTail(
    followVisits(catalog: catalog, follow: follow, instances: instances, now: now),
    serviceDay(locationOf(catalog.operator(follow.operatorId)), now),
    now,
  ),
  now,
);

NextArrival _pickNext(List<Visit> visits, DateTime now) {
  Visit? next;
  for (final v in visits) {
    final at = v.scheduled ?? v.time;
    // A cancelled trip (or one that leaves the stop out) is news until its
    // time is over, then the next one counts.
    final offAndOver = (v.kind == VisitKind.cancelled || v.kind == VisitKind.skipped) &&
        at != null &&
        now.isAfter(at.add(_assumePassedAfter));
    if (v.kind != VisitKind.passed && !offAndOver) {
      next = v;
      break;
    }
  }
  next ??= visits.isEmpty ? null : visits.last;
  return NextArrival(next: next, visits: visits);
}

/// The visit of a live trip with planned stops at its stop [sequence]: the
/// planned time is the "scheduled" time, the stop event gives state and ETA.
Visit? liveVisitAt(TripInstance trip, int sequence, DateTime now) {
  final stop = trip.plannedStopAt(sequence);
  if (stop == null) return null;
  final stops = trip.plannedStops;
  final order = AnyOrder.of(trip);
  final last = order.stops.isEmpty ? stops.last.sequence : order.lastSequence;
  final terminal = last == sequence;
  final anyOrder = order.contains(sequence);
  final origin = !terminal && stops.first.sequence == sequence;
  return _visit(
    stop.planned,
    null,
    trip,
    sequence,
    now,
    terminal: terminal,
    origin: origin,
    departure: stop.plannedDeparture,
    anyOrder: anyOrder,
    orderOpen: order.undecided(sequence),
    due: anyOrder ? order.due : null,
  );
}

/// The trip instance to show on the route screen by default: an active one,
/// else the next one to start, else the last of the day.
Visit? currentVisitOfPattern({
  required Catalog catalog,
  required BusRoute route,
  required TripPattern pattern,
  required List<TripInstance> instances,
  required DateTime now,
}) {
  final last = pattern.stops.isEmpty ? null : pattern.stops.last.sequence;
  if (last == null) return null;
  // Visits at the last stop: a trip is over once the bus has passed it.
  return nextArrival(
    catalog: catalog,
    route: route,
    pattern: pattern,
    sequence: last,
    instances: instances,
    now: now,
  ).next;
}

/// How far the bus of [visit] has come on its way to the stop, from 0 (trip
/// start) to 1 (at the stop), by time: from when the trip started (or was
/// due to start) to [Visit.time]. Null when the bus is not on its way to the
/// stop (not started, passed, cancelled, left out) or the start is not known.
double? tripProgress(Visit visit, Operator? op, DateTime now) {
  switch (visit.kind) {
    case VisitKind.atStop:
      return 1;
    case VisitKind.onTheWay:
    case VisitKind.delayed:
      break;
    case VisitKind.scheduled:
    case VisitKind.passed:
    case VisitKind.cancelled:
    case VisitKind.skipped:
      return null;
  }
  // Expected, but not on its way yet (only publishers tell that).
  if ((visit.instance?.fromPublisher ?? false) && visit.tripPhase != TripPhase.onTheWay) return null;
  final arrival = visit.time;
  final start = tripStart(visit, op, now);
  if (arrival == null || start == null) return null;
  final total = arrival.difference(start).inSeconds;
  if (total <= 0) return null;
  final done = now.difference(start).inSeconds;
  return (done / total).clamp(0.0, 1.0);
}

/// When the trip of [visit] started: the first recorded departure, else the
/// timetable start, else the first planned stop of a live trip.
DateTime? tripStart(Visit visit, Operator? op, DateTime now) {
  final instance = visit.instance;
  DateTime? first;
  for (final e in instance?.events ?? const <StopEvent>[]) {
    final t = e.departedAt ?? e.passedAt ?? e.arrivedAt;
    if (t != null && (first == null || t.isBefore(first))) first = t;
  }
  if (first != null) return first;
  if (visit.trip case final trip?) return scheduledStart(trip, instance, op, now, day: visit.serviceDay);
  final planned = instance?.plannedStops;
  return (planned == null || planned.isEmpty) ? null : planned.first.planned;
}

/// When [trip] starts by the timetable: on the service date [day] (a
/// visit's), else [instance]'s, else today's service day.
DateTime scheduledStart(Trip trip, TripInstance? instance, Operator? op, DateTime now, {DateTime? day}) {
  final loc = locationOf(op);
  final date = day ?? (instance == null ? serviceDay(loc, now) : parseDate(instance.serviceDate));
  return atOffset(loc, date, trip.startTime);
}

/// The first timetable trip of any of [patterns] on a later service day than
/// [now]'s (up to [maxDays] ahead), at its first stop: service days from
/// the server (`service_days`: calendars, exceptions, national holidays),
/// else the calendar's own rules. Null when none runs (or the patterns have no
/// timetable). Live trips are not known in advance.
DateTime? nextTripAfterToday({
  required Catalog catalog,
  required BusRoute route,
  required Iterable<TripPattern> patterns,
  required DateTime now,
  int maxDays = 60,
}) {
  final loc = locationOf(catalog.operator(route.operatorId));
  final today = serviceDay(loc, now);
  final trips = [
    for (final p in patterns)
      if (p.stops.firstOrNull case final first?)
        for (final t in p.trips) (calendarId: t.calendarId, leaves: t.startTime + first.departureOffset),
  ];
  if (trips.isEmpty) return null;
  for (var n = 1; n <= maxDays; n++) {
    final day = DateTime.utc(today.year, today.month, today.day + n);
    DateTime? best;
    for (final trip in trips) {
      final calendar = catalog.calendar(trip.calendarId);
      if (calendar == null || !catalog.runsOn(calendar, day)) continue;
      final t = atOffset(loc, day, trip.leaves);
      if (best == null || t.isBefore(best)) best = t;
    }
    if (best != null) return best;
  }
  return null;
}

/// One departure that stops at a stop, for "only this bus": the timetable
/// trip and its first time at the stop (seconds after midnight).
typedef Departure = ({Trip trip, BusRoute route, int secondsAtStop});

/// The timetable departures that stop at [stopId] on the routes in
/// [routeIds] (all routes when empty), by time at the stop. A trip that
/// passes twice (a loop) is listed once, at its first pass.
List<Departure> departuresAt(Catalog catalog, String stopId, {List<String> routeIds = const []}) {
  final byTrip = <String, Departure>{};
  for (final p in catalog.positionsOf(stopId)) {
    if (routeIds.isNotEmpty && !routeIds.contains(p.route.id)) continue;
    final offset = p.pattern.stopAt(p.sequence)!.arrivalOffset;
    for (final t in p.pattern.trips) {
      final at = t.startTime + offset;
      final known = byTrip[t.id];
      if (known == null || at < known.secondsAtStop) {
        byTrip[t.id] = (trip: t, route: p.route, secondsAtStop: at);
      }
    }
  }
  return byTrip.values.toList()..sort((a, b) => a.secondsAtStop.compareTo(b.secondsAtStop));
}
