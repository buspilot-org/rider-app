import 'package:material_ui/material_ui.dart';

import '../data/arrivals.dart';
import '../data/models.dart';
import '../data/route_progress.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import 'stop_card.dart' show minutesUntil;
import 'theme.dart';
import 'widgets.dart';

/// The next stop's label counts the minutes to a planned time only up to
/// this long ahead.
const countdownWithinMinutes = 180;

/// The label of the next stop in the list: how soon, by the timetable where
/// nothing live is known, "departs" at the trip's first stop. "Soon" from
/// [soonWithinMinutes] before (D2). A time already past never says
/// "arriving" without live data: until [timetableGoneAfter] it is "soon by
/// the timetable", and a planned trip still waiting for its bus shows just
/// the timetable time.
String nextStopLabel(AppLocalizations l, Visit visit, DateTime time, String t, DateTime now) {
  final origin = visit.origin;
  final minutes = minutesUntil(time, now);
  final planned = visit.timetableOnly || visit.kind == VisitKind.scheduled;
  // Hours ahead (a bus of tomorrow): the time, not "in 630 min".
  if (visit.overdue(now) || planned && minutes > countdownWithinMinutes) return l.stopNextTimetable(t);
  if (visit.timetableOnly) {
    if (minutes <= soonWithinMinutes) return origin ? l.stopNextDepartNowTimetable(t) : l.stopNextNowTimetable(t);
    return origin ? l.stopNextDepartInTimetable(minutes, t) : l.stopNextInTimetable(minutes, t);
  }
  if (visit.kind == VisitKind.scheduled) {
    // A planned trip (its bus has not started): never "soon", as on the
    // card (運行前).
    if (!time.isAfter(now)) return l.stopNextTimetable(t);
    return origin ? l.stopNextDepartIn(minutes, t) : l.stopNextIn(minutes, t);
  }
  if (minutes <= soonWithinMinutes || visit.event?.state == StopState.approaching) {
    return origin ? l.stopNextDepartSoon(t) : l.stopNextDue(t);
  }
  return origin ? l.stopNextDepartIn(minutes, t) : l.stopNextIn(minutes, t);
}

/// The route is a loop: the first and the last stop are the same stop.
bool isLoopRoute(List<String> stopIds) => stopIds.length > 1 && stopIds.first == stopIds.last;

/// One stop of a trip, for [StopTimeline] and [RouteStatusLine]. [paused]:
/// the rider follows it but has paused its alerts.
typedef TimelineStop = ({String name, Visit? visit, bool followed, bool paused});

/// The bus along [stops]: from the live trip, or a whole line for a
/// finished trip; -1 (nothing travelled) before the start.
double travelledPosition(List<TimelineStop> stops, DateTime now) {
  final visits = [for (final s in stops) s.visit];
  final progress = busProgress(visits, now);
  if (progress != null) return progress.position;
  final first = visits.firstWhere((v) => v != null, orElse: () => null);
  if (first?.tripPhase == TripPhase.finished) return stops.length.toDouble();
  // A timetable-only trip whose last stop is gone: over by the timetable.
  final last = visits.lastWhere((v) => v != null, orElse: () => null);
  if (first != null && first.instance == null && last?.kind == VisitKind.passed) return stops.length.toDouble();
  return -1;
}

/// The plain-words status above the stop list (brand voice: calm, with a
/// time): where the bus is, how long to the rider's stop (or the next
/// one), late, no position, before the start, finished, cancelled. Needs no
/// map: arrival-only riders get the same.
class RouteStatusLine extends StatelessWidget {
  const RouteStatusLine({super.key, required this.stops, required this.operator, required this.now});

  final List<TimelineStop> stops;
  final Operator? operator;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final bp = context.brand;
    final visits = [for (final s in stops) s.visit];
    final first = visits.firstWhere((v) => v != null, orElse: () => null);
    if (first == null) return const SizedBox.shrink();
    final instance = first.instance;
    String? headline;
    String? detail;
    final notes = <(String, Color)>[];
    switch (first.tripPhase) {
      case TripPhase.cancelled:
        headline = l.statusCancelled;
      case TripPhase.finished:
        headline = l.statusFinished;
      case TripPhase.notStarted when first.instance == null && first.trip != null:
        // Timetable only (rider-app#83): by the clock and the visit's service
        // date, there is no trip state. Before the start, while it runs by
        // the timetable, and once it is over (the last stop is gone,
        // [timetableGoneAfter] after its arrival).
        final start = first.time ?? first.scheduled;
        final last = visits.lastWhere((v) => v != null, orElse: () => null);
        final end = last?.scheduled;
        if (last != null && last.kind == VisitKind.passed && end != null) {
          headline = l.statusTimetableOver(formatTime(end, operator));
        } else if (start != null && start.isAfter(now)) {
          headline = l.statusBeforeStart(formatTime(start, operator));
        } else if (first.tracked?.live?.vehicle != null) {
          // The map shows where the bus is: no guess next to it.
        } else if (timetableProgress(visits, now) case final p?) {
          // Where the bus should be (rider-app#80), as the hollow dot.
          headline = p.atStop
              ? l.statusTimetableAtStop(stops[p.from].name)
              : l.statusTimetableBetween(stops[p.from].name, stops[(p.from + 1).clamp(0, stops.length - 1)].name);
          detail = _timetableDetail(l, visits, now, p);
        }
      // Else nothing more to say: the trip line above already says that
      // it runs, by the timetable (rider-app#87).
      case TripPhase.notStarted when instance?.fromPublisher ?? false:
        // Its publisher tells the expected times before the bus leaves
        // (server#47). It may leave the first stops out.
        final i = visits.indexWhere((v) => v != null && v.kind != VisitKind.skipped);
        final v = i < 0 ? first : visits[i]!;
        final start = v.time ?? v.scheduled;
        headline = start == null
            ? l.phaseNotStarted
            : v.timetableOnly && !start.isAfter(now)
            ? l.statusScheduledNoLive(formatTime(start, operator))
            : start.isAfter(now)
            ? l.statusBeforeStart(formatTime(start, operator))
            : l.statusEtaDepartSoon(stops[i < 0 ? 0 : i].name);
        if (v.kind == VisitKind.delayed) notes.add((l.statusLate(v.delay.inMinutes), bp.delayedText));
      case TripPhase.notStarted:
        // At the first stop the trip starts with the departure (the time a
        // timetable visit shows there), as in nextTripAfterToday.
        final start = first.origin ? (first.time ?? first.scheduled) : (first.scheduled ?? first.time);
        headline = start == null
            ? l.phaseNotStarted
            : !start.isAfter(now)
            // The start time is over but no trip state came (timetable
            // only): not "leaves at".
            ? l.statusScheduledNoLive(formatTime(start, operator))
            : l.statusBeforeStart(formatTime(start, operator));
      case TripPhase.onTheWay:
        final progress = busProgress(visits, now);
        if (progress == null) {
          final next = nextStopIndex(visits);
          headline = l.statusToFirst(stops[next < 0 ? 0 : next].name);
        } else if (progress.atStop) {
          headline = l.statusBusAtStop(stops[progress.from].name);
        } else if (progress.from >= stops.length - 1) {
          final last = visits[progress.from]!;
          headline = last.anyOrder && leftHow(last) == LeftHow.passedBy
              ? l.statusPassed(stops[progress.from].name)
              : l.statusLeftLast(stops[progress.from].name);
        } else if (visits[progress.from + 1]?.orderOpen ?? false) {
          // In any order: between two stops only once the next one is known.
          final next = nextStopIndex(visits);
          headline = next < 0
              ? (leftHow(visits[progress.from]!) == LeftHow.passedBy
                    ? l.statusPassed(stops[progress.from].name)
                    : l.statusLeft(stops[progress.from].name))
              : l.statusBetween(stops[progress.from].name, stops[next].name);
        } else {
          // Between two stops it calls at, not one it leaves out.
          bool calls(Visit? v) => v?.kind != VisitKind.skipped;
          final from = visits.lastIndexWhere(calls, progress.from);
          final to = visits.indexWhere(calls, progress.from + 1);
          headline = to < 0
              ? l.statusLeft(stops[from < 0 ? progress.from : from].name)
              : l.statusBetween(stops[from < 0 ? progress.from : from].name, stops[to].name);
        }
        // The rider's stop ahead, else the next stop.
        final next = nextStopIndex(visits);
        var target = -1;
        for (var i = next < 0 ? stops.length : next; i < stops.length; i++) {
          if (stops[i].followed && !(visits[i]?.awaitsOrder ?? false)) {
            target = i;
            break;
          }
        }
        if (target < 0) target = next;
        final v = target < 0 ? null : visits[target];
        final time = v?.time ?? (v?.noTime ?? false ? null : v?.scheduled);
        if (v == null && visits.any((x) => x?.awaitsOrder ?? false)) {
          detail = l.anyOrderOpen;
        } else if (v?.noTime ?? false) {
          detail = l.arrivalNoTimeYet;
        }
        if (v != null && time != null) {
          final minutes = minutesUntil(time, now);
          final approaching = v.event?.state == StopState.approaching;
          final name = stops[target].name;
          // At the trip's first stop the bus departs. "Soon" from 3 min
          // (D2); a live ETA already past still means the bus is about to
          // come.
          detail = v.timetableOnly
              // Only planned for this stop: said so, and nothing once it is over.
              ? (v.overdue(now)
                    ? null
                    : minutes <= soonWithinMinutes
                    ? (v.origin ? l.statusTimetableDepartSoon(name) : l.statusTimetableDue(name))
                    : l.statusTimetableEtaTo(name, minutes))
              : minutes <= soonWithinMinutes || approaching
              ? (v.origin ? l.statusEtaDepartSoon(name) : l.statusEtaDue(name))
              : (v.origin ? l.statusEtaDepartIn(name, minutes) : l.statusEtaTo(name, minutes));
        }
        final live = instance?.live;
        final late = live?.delay ?? (v?.kind == VisitKind.delayed ? v!.delay : null);
        if (late != null && late >= delayThreshold) {
          notes.add((l.statusLate(late.inMinutes), bp.delayedText));
        }
        if (instance?.offRouteSince != null) {
          notes.add((l.positionUnknownSince(formatTime(instance!.offRouteSince!, operator)), bp.unknownText));
        } else if (live != null && live.stale) {
          final seen = live.lastSeenAt;
          final minutes = seen == null ? null : now.difference(seen).inMinutes;
          if (minutes != null && minutes >= 2) notes.add((l.statusNoPosition(minutes), bp.unknownText));
        }
    }
    if (headline == null && detail == null && notes.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (headline != null)
              Text(headline, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (detail != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  detail,
                  style: theme.textTheme.bodyLarge?.copyWith(color: bp.primaryStrong, fontWeight: FontWeight.w700),
                ),
              ),
            for (final (text, color) in notes)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: color)),
              ),
          ],
        ),
      ),
    );
  }

  /// How long by the timetable to the rider's stop ahead, else the next stop
  /// (past the one the bus is held at, which the headline already names).
  String? _timetableDetail(AppLocalizations l, List<Visit?> visits, DateTime now, BusProgress p) {
    var next = nextStopIndex(visits);
    if (next < 0) return null;
    if (p.atStop && next == p.from && !stops[next].followed) {
      final after = visits.indexWhere((v) => v != null, next + 1);
      if (after >= 0) next = after;
    }
    var target = next;
    for (var i = next; i < stops.length; i++) {
      if (stops[i].followed) {
        target = i;
        break;
      }
    }
    final v = visits[target];
    final time = v?.time ?? v?.scheduled;
    if (v == null || time == null) return null;
    final name = stops[target].name;
    final minutes = minutesUntil(time, now);
    if (minutes <= soonWithinMinutes) {
      return v.origin ? l.statusTimetableDepartSoon(name) : l.statusTimetableDue(name);
    }
    return l.statusTimetableEtaTo(name, minutes);
  }
}

/// One stop on a route or live trip: the line (travelled part solid in the
/// route colour, the rest light), the bus between or at the stops (the
/// yamabuki dot), the stop's state and time, and the bell to follow it.
/// Tapping opens [onOpen] (alert settings).
class StopTimelineRow extends StatelessWidget {
  const StopTimelineRow({
    super.key,
    required this.index,
    required this.stop,
    required this.operator,
    required this.lineColor,
    required this.isNext,
    required this.isFirst,
    required this.isLast,
    required this.highlighted,
    required this.travelled,
    required this.busStale,
    required this.now,
    required this.onOpen,
    this.loop = false,
    this.destination = true,
    this.estimate = false,
  });

  /// This stop's place in the list (0-based).
  final int index;
  final TimelineStop stop;
  final Operator? operator;
  final Color lineColor;
  final bool isNext;
  final bool isFirst;
  final bool isLast;

  /// Opened from a notification for this stop.
  final bool highlighted;

  /// Where the bus is along the list, in stop units ([BusProgress]); -1
  /// before the start, the number of stops when finished.
  final double travelled;

  /// The bus has not sent a position for a while: drawn grey.
  final bool busStale;
  final DateTime now;
  final VoidCallback onOpen;

  /// The route is a loop (the first and last stop are the same stop): the
  /// first and last row get the "start and end" symbol.
  final bool loop;

  /// The last row is where the trip ends; false while that is not known
  /// (stops in any order, server#120).
  final bool destination;

  /// [travelled] is where the bus should be by the timetable, not where it
  /// is (rider-app#80): the bus is a hollow ring and the travelled line
  /// dashed, never the live look.
  final bool estimate;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bp = context.brand;
    final op = operator;
    final state = AppScope.of(context);
    final alerts = state.offersAlerts;
    final visit = stop.visit;
    final kind = visit?.kind;
    final passed = kind == VisitKind.passed;
    final delayed = kind == VisitKind.delayed;
    // A stop in any order without an arrival time (server#120): the planned
    // time only as the plan, in words.
    final planOnly = visit != null && (visit.noTime || visit.leftOut);
    // Left out, or the bus was here but nobody says when: no time.
    final skipped = kind == VisitKind.skipped;
    final untimed = planOnly || skipped || (passed && !(visit?.timetableOnly ?? true));
    final time = visit?.time ?? (untimed ? null : visit?.scheduled);
    final offLine = visit != null && (visit.orderOpen || visit.leftOut);

    String? label;
    Color? labelColor;
    switch (kind) {
      case _ when planOnly:
        final planned = visit.scheduled;
        label = planned == null ? null : l.anyOrderPlanned(formatTime(planned, op));
      case VisitKind.passed:
        label = switch (leftHow(visit!)) {
          LeftHow.departed => l.stopDeparted,
          LeftHow.passedBy => l.stopPassed,
          LeftHow.arrived => l.stopArrived,
          // Timetable only: the first stop says it left by the plan (the
          // trip's 時刻表 badge says so, rider-app#87); other stops are grey
          // without a label (we cannot know).
          LeftHow.unknown => visit.origin && visit.timetableOnly ? l.stopDeparted : null,
        };
      case VisitKind.skipped:
        label = l.stopSkipped;
        labelColor = scheme.error;
      case VisitKind.atStop:
        label = l.stopAtStop;
        labelColor = bp.arrivingText;
      case VisitKind.cancelled:
        label = l.phaseCancelled;
        labelColor = scheme.error;
      case VisitKind.onTheWay || VisitKind.delayed || VisitKind.scheduled when isNext && time != null:
        label = nextStopLabel(l, visit!, time, formatTime(time, op), now);
        labelColor = bp.primaryStrong;
      default:
        break;
    }
    final late = delayed ? l.delayedBy(visit!.delay.inMinutes) : null;
    // The first and last row: the map's start and destination symbols on the
    // rail and a tag next to the name (brand README, "Stop list").
    final end = isFirst
        ? (loop ? _End.loop : _End.start)
        : isLast && destination
        ? (loop ? _End.loop : _End.destination)
        : null;
    final endTag = isFirst ? l.routeStart : (isLast && destination ? l.routeDestination : null);

    // The bus in this row: -1 at the top edge, 0 at the stop, 1 at the
    // bottom edge.
    final offset = (travelled - index) * 2;
    final busHere = travelled >= 0 && offset >= -1 && offset < 1 && !(isLast && offset > 0);
    final topDone = isFirst ? 0.0 : ((travelled - (index - 0.5)) / 0.5).clamp(0.0, 1.0);
    final bottomDone = isLast ? 0.0 : ((travelled - index) / 0.5).clamp(0.0, 1.0);
    final muted = scheme.onSurfaceVariant;
    final rowTint = stop.followed || highlighted ? bp.primaryTint.withValues(alpha: highlighted ? 0.9 : 0.6) : null;
    final semantics = [
      stop.name,
      ?endTag,
      if (visit?.orderOpen ?? false) l.anyOrderHeader,
      if (stop.followed) stop.paused && alerts ? l.stopFollowedPaused : l.stopFollowed(state.alertsWord),
      ?label,
      ?late,
      if (!isNext && time != null) formatTime(time, op),
    ].join(', ');

    return Material(
      color: rowTint,
      child: InkWell(
        onTap: onOpen,
        child: Semantics(
          label: semantics,
          excludeSemantics: true,
          button: true,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(width: 12),
                SizedBox(
                  width: 32,
                  child: CustomPaint(
                    painter: _LinePainter(
                      color: lineColor,
                      rest: lineColor.withValues(alpha: 0.28),
                      surface: scheme.surface,
                      passedFill: bp.border,
                      showTop: !isFirst && !offLine,
                      showBottom: !isLast && !offLine,
                      topDone: topDone,
                      bottomDone: bottomDone,
                      dot: passed
                          ? _Dot.passed
                          : stop.followed
                          ? _Dot.followed
                          : isNext
                          ? _Dot.next
                          : _Dot.upcoming,
                      followedFill: bp.primary,
                      end: end,
                      endFill: bp.text,
                      endPassed: passed,
                      followed: stop.followed,
                      bus: busHere ? offset : null,
                      busColor: busStale ? bp.unknown : bp.accent,
                      busRing: bp.text.withValues(alpha: 0.25),
                      estimate: estimate,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: isNext ? 14 : 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                stop.name,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: passed || skipped ? muted : null,
                                  fontWeight: isNext ? FontWeight.w800 : null,
                                ),
                              ),
                            ),
                            if (endTag != null) ...[
                              const SizedBox(width: 8),
                              _Chip(text: endTag, color: bp.onPrimaryTint, background: bp.primaryTint),
                            ],
                          ],
                        ),
                        if (label != null || late != null)
                          Text(
                            [?label, ?late].join(' · '),
                            style: (isNext ? theme.textTheme.bodyLarge : theme.textTheme.bodySmall)?.copyWith(
                              color: late != null ? bp.delayedText : (labelColor ?? muted),
                              fontWeight: isNext ? FontWeight.w700 : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (!isNext)
                  Center(
                    child: Text(
                      time == null ? '' : formatTime(time, op),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: passed ? muted : (delayed ? bp.delayedText : null),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                // The filled bell and the row's tint mark a followed stop
                // (no "my stop" chip, rider-app#88); a paused alert shows
                // the paused bell, as in find-a-bus.
                IconButton(
                  tooltip: stop.followed ? l.alertSettings(state.alertsWord) : l.followStop,
                  icon: Icon(
                    !alerts
                        ? (stop.followed ? Icons.star : Icons.star_border)
                        : !stop.followed
                        ? Icons.notifications_none
                        : stop.paused
                        ? Icons.notifications_paused_outlined
                        : Icons.notifications_active,
                  ),
                  color: stop.followed && !(alerts && stop.paused) ? scheme.primary : null,
                  onPressed: onOpen,
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.color, required this.background});
  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700),
    ),
  );
}

enum _Dot { passed, next, upcoming, followed }

/// The first or last row's symbol, as on the map.
enum _End { start, destination, loop }

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.color,
    required this.rest,
    required this.surface,
    required this.passedFill,
    required this.showTop,
    required this.showBottom,
    required this.topDone,
    required this.bottomDone,
    required this.dot,
    required this.followedFill,
    required this.end,
    required this.endFill,
    required this.endPassed,
    required this.followed,
    required this.bus,
    required this.busColor,
    required this.busRing,
    this.estimate = false,
  });

  final Color color;
  final Color rest;
  final Color surface;
  final Color passedFill;
  final bool showTop;
  final bool showBottom;
  final double topDone;
  final double bottomDone;
  final _Dot dot;
  final Color followedFill;
  final _End? end;
  final Color endFill;
  final bool endPassed;
  final bool followed;
  final double? bus;
  final Color busColor;
  final Color busRing;
  final bool estimate;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final mid = size.height / 2;
    final line = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.butt;
    void segment(double from, double to, double done) {
      final split = from + (to - from) * done;
      if (estimate) {
        // By the timetable: the light line below, dashes on it.
        canvas.drawLine(Offset(x, from), Offset(x, to), line..color = rest);
        for (var y = from; y < split; y += 8) {
          canvas.drawLine(Offset(x, y), Offset(x, (y + 5).clamp(from, split)), line..color = color);
        }
        return;
      }
      canvas.drawLine(Offset(x, from), Offset(x, split), line..color = color);
      canvas.drawLine(Offset(x, split), Offset(x, to), line..color = rest);
    }

    if (showTop) segment(0, mid, topDone);
    if (showBottom) segment(mid, size.height, bottomDone);

    final center = Offset(x, mid);
    final e = end;
    if (e != null) {
      _paintEnd(canvas, center, e);
    } else {
      _paintDot(canvas, center);
    }

    final b = bus;
    if (b != null) {
      final y = mid + b * mid;
      final c = Offset(x, y);
      canvas.drawCircle(c, 10, Paint()..color = busRing);
      canvas.drawCircle(c, 9, Paint()..color = surface);
      if (estimate) {
        // Hollow: where the bus should be, not where it is.
        canvas.drawCircle(
          c,
          5,
          Paint()
            ..color = busColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
      } else {
        canvas.drawCircle(c, 6, Paint()..color = busColor);
      }
    }
  }

  /// The start, destination or loop symbol (brand `markers/list/`): in the
  /// text colour with the glyph in the surface colour; with the "my stop"
  /// ring when followed; faded once the bus has left it. It stays in place of
  /// the larger "next" ring.
  void _paintEnd(Canvas canvas, Offset center, _End e) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    final shape = switch (e) {
      _End.start => RRect.fromRectAndRadius(Rect.fromCircle(center: Offset.zero, radius: 10), const Radius.circular(10)),
      _End.destination => RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 20, height: 20),
        const Radius.circular(5.5),
      ),
      _End.loop => RRect.fromLTRBAndCorners(
        -16.4,
        -10,
        16.4,
        10,
        topLeft: const Radius.circular(10),
        bottomLeft: const Radius.circular(10),
        topRight: const Radius.circular(5.5),
        bottomRight: const Radius.circular(5.5),
      ),
    };
    if (endPassed) {
      // Faded, but the rail must not show through it.
      canvas.drawRRect(followed ? shape.inflate(1.8 + 2.7) : shape, Paint()..color = surface);
      canvas.saveLayer(null, Paint()..color = const Color(0x80000000));
    }
    if (followed) {
      // "My stop": a primary ring 2.7 wide, 1.8 outside the symbol.
      canvas.drawRRect(shape.inflate(1.8 + 2.7), Paint()..color = followedFill);
      canvas.drawRRect(shape.inflate(1.8), Paint()..color = surface);
    }
    canvas.drawRRect(shape, Paint()..color = endFill);
    final glyph = Paint()..color = surface;
    final outline = Paint()
      ..color = surface
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    void triangle(Offset a, Offset b, Offset c, double stroke) {
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..close();
      canvas.drawPath(path, glyph);
      canvas.drawPath(path, outline..strokeWidth = stroke);
    }

    void square(Rect r, double radius) => canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)), glyph);
    switch (e) {
      case _End.start:
        triangle(const Offset(-2.7, -4.5), const Offset(5, 0), const Offset(-2.7, 4.5), 1.4);
      case _End.destination:
        square(Rect.fromCenter(center: Offset.zero, width: 7.3, height: 7.3), 1);
      case _End.loop:
        triangle(const Offset(-8.6, -3.6), const Offset(-2.3, 0), const Offset(-8.6, 3.6), 1.1);
        square(const Rect.fromLTRB(3.6, -3.2, 10, 3.2), 0.9);
    }
    if (endPassed) canvas.restore();
    canvas.restore();
  }

  void _paintDot(Canvas canvas, Offset center) {
    switch (dot) {
      case _Dot.passed:
        canvas.drawCircle(center, 5, Paint()..color = passedFill);
        canvas.drawCircle(center, 5, Paint()
          ..color = color.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
      case _Dot.upcoming:
        canvas.drawCircle(center, 6, Paint()..color = surface);
        canvas.drawCircle(center, 6, Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
      case _Dot.next:
        canvas.drawCircle(center, 9, Paint()..color = surface);
        canvas.drawCircle(center, 9, Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4);
      case _Dot.followed:
        // The brand's "my stop": asagi with a white ring and centre.
        canvas.drawCircle(center, 10, Paint()..color = followedFill);
        canvas.drawCircle(center, 7, Paint()
          ..color = surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
        canvas.drawCircle(center, 3, Paint()..color = surface);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.color != color ||
      old.rest != rest ||
      old.topDone != topDone ||
      old.bottomDone != bottomDone ||
      old.dot != dot ||
      old.bus != bus ||
      old.busColor != busColor ||
      old.busRing != busRing ||
      old.estimate != estimate ||
      old.passedFill != passedFill ||
      old.followedFill != followedFill ||
      old.end != end ||
      old.endFill != endFill ||
      old.endPassed != endPassed ||
      old.followed != followed ||
      old.surface != surface ||
      old.showTop != showTop ||
      old.showBottom != showBottom;
}

/// Before the stops whose order is still open (server#120): the line ends
/// here in dots, the stops below stand on their own.
class AnyOrderHeader extends StatelessWidget {
  const AnyOrderHeader({super.key, required this.lineColor});

  final Color lineColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: 12),
          SizedBox(
            width: 32,
            child: CustomPaint(painter: _GapPainter(color: lineColor.withValues(alpha: 0.28))),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
              child: Semantics(
                header: true,
                child: Text(
                  context.l10n.anyOrderHeader,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Hidden stops of the compact list (「… 他3停留所 …」): the line passes
/// through, dotted, solid where the bus has already gone. Tap shows them.
class StopGapRow extends StatelessWidget {
  const StopGapRow({
    super.key,
    required this.count,
    required this.travelledPast,
    required this.lineColor,
    required this.onExpand,
  });

  final int count;

  /// The bus has passed all these stops.
  final bool travelledPast;
  final Color lineColor;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = context.l10n.stopsHidden(count);
    // One node with a clean label (no ellipses read out) and the tap.
    return Semantics(
      button: true,
      label: context.l10n.stopsHiddenShow(count),
      excludeSemantics: true,
      onTap: onExpand,
      child: InkWell(
        onTap: onExpand,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              const SizedBox(width: 12),
              SizedBox(
                width: 32,
                child: CustomPaint(
                  painter: _GapPainter(color: travelledPast ? lineColor : lineColor.withValues(alpha: 0.28)),
                  child: const SizedBox.expand(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Icon(Icons.unfold_more)),
            ],
          ),
        ),
      ),
    );
  }
}

class _GapPainter extends CustomPainter {
  _GapPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    // Dots instead of a line: stops left out here.
    for (var y = 4.0; y < size.height; y += 10) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 3), paint);
    }
  }

  @override
  bool shouldRepaint(_GapPainter old) => old.color != color;
}
