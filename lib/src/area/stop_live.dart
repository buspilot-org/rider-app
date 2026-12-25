// The live times of the buses at a stop of an open timetable, where their bus
// company publishes them (server#47): the timetable on the phone, with the
// engine's arrivals at the stop's poles laid over it.

import '../data/arrivals.dart' show Visit, VisitKind, delayThreshold, visitOfLiveTrip;
import '../data/models.dart';
import '../data/publisher_trip.dart';
import 'area_search.dart';
import 'area_trips.dart';

/// At most this many poles are asked: those with the next buses.
const maxLivePoles = 8;

/// Buses due this long ago may still come, and buses due within this long are
/// worth asking for.
const _around = Duration(hours: 2);

/// A departure of the timetable and what its publisher tells about it: null
/// when nothing ([Visit.time] would be the plan).
class LiveDeparture {
  LiveDeparture(this.departure, this.visit);

  final Departure departure;
  final Visit? visit;

  bool get cancelled => visit?.kind == VisitKind.cancelled;
  bool get skipped => visit?.kind == VisitKind.skipped;

  /// The time is what the publisher expects, not the plan.
  bool get live => const {VisitKind.onTheWay, VisitKind.delayed, VisitKind.atStop}.contains(visit?.kind);

  /// How late it leaves: a planned wait at the stop can make up for a late
  /// arrival.
  Duration get delay => time.difference(departure.time);
  bool get late => live && delay >= delayThreshold;

  /// When the bus is expected to leave the stop, else its planned departure.
  DateTime get time {
    final eta = live ? visit!.time : null;
    if (eta == null) return departure.time;
    final arrival = departure.run.arrivalAt(departure.position);
    // An early bus keeps its planned stay at the stop; a late one leaves when
    // it is there, not before its planned departure.
    if (!eta.isAfter(arrival)) return eta.add(departure.time.difference(arrival));
    return eta.isBefore(departure.time) ? departure.time : eta;
  }
}

/// The poles of [stop] worth asking the engine for at [now] (stop refs): with
/// buses around now of an operator whose publisher has live data.
List<String> livePoles(StopGroup stop, DateTime now) {
  if (!stop.operators.any((o) => o.publisherRealtime)) return const [];
  final ids = <String>{
    for (final d in [
      ...departuresFrom(stop, now, within: _around),
      ...departuresFrom(stop, now.subtract(_around), within: _around),
    ])
      if (d.run.operator.publisherRealtime) d.stop.id,
  };
  return ids.take(maxLivePoles).toList();
}

/// The poles of [stop] to ask for the bus companies' notices: [livePoles]
/// first, then those without a bus around now. A closed pole, or a day without
/// buses, is what notices are about.
List<String> noticePoles(StopGroup stop, DateTime now) => {
  ...livePoles(stop, now),
  for (final i in stop.stopIndexes)
    if (stop.area.stops[i] case final s when stop.area.operators[s.op].publisherRealtime) s.id,
}.take(maxLivePoles).toList();

/// The next [count] buses from [stop] at [now], soonest first, with the live
/// times in [arrivals] (the engine's arrivals by stop ref). Late buses still
/// to come are among them, buses that left early are not.
List<LiveDeparture> liveDeparturesFrom(StopGroup stop, DateTime now, Map<String, List<Json>> arrivals, {int count = 20}) {
  if (arrivals.values.every((a) => a.isEmpty)) {
    return [for (final d in departuresFrom(stop, now).take(count)) LiveDeparture(d, null)];
  }
  final out = <LiveDeparture>[
    for (final d in departuresFrom(stop, now.subtract(_around), within: _around))
      if (LiveDeparture(d, _visitOf(d, arrivals, now)) case final late when late.live) late,
    for (final d in departuresFrom(stop, now))
      if (_visitOf(d, arrivals, now) case final visit when visit?.kind != VisitKind.passed) LiveDeparture(d, visit),
  ];
  // Stable: buses at the same time keep the timetable's order.
  final order = {for (final (i, d) in out.indexed) d: i};
  out.sort((a, b) {
    final byTime = a.time.compareTo(b.time);
    return byTime != 0 ? byTime : order[a]!.compareTo(order[b]!);
  });
  return out.take(count).toList();
}

/// What [arrivals] tell of [d]; null when nothing.
Visit? _visitOf(Departure d, Map<String, List<Json>> arrivals, DateTime now) {
  if (!d.run.operator.publisherRealtime) return null;
  final planned = d.time, arrival = d.run.arrivalAt(d.position);
  for (final a in arrivals[d.stop.id] ?? const <Json>[]) {
    if (a['tripInstanceId'] != d.run.key) continue;
    // A loop comes here twice: the pass at this time.
    final at = tryParseTime(a['scheduledDeparture']), arrives = tryParseTime(a['scheduledArrival']);
    if (at != null ? !at.isAtSameMomentAs(planned) : arrives == null || !arrives.isAtSameMomentAs(arrival)) continue;
    final trip = publisherTrip(
      const {},
      {
        'id': a['tripInstanceId'],
        'tripId': a['tripId'],
        'kind': a['kind'],
        'status': a['tripStatus'],
        'serviceDate': formatDate(d.run.serviceDate),
        'stops': [a],
      },
      receivedAt: now,
    );
    final sequence = a['sequence'];
    if (sequence is! num) return null;
    final visit = visitOfLiveTrip(
      trip,
      sequence.toInt(),
      now,
      scheduled: arrival,
      departure: planned,
      origin: d.position == 0,
    );
    return visit.timetableOnly ? null : visit;
  }
  return null;
}
