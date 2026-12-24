import 'package:material_ui/material_ui.dart';

import '../../area/area_trips.dart';
import '../../area/ride_live.dart';
import '../../data/arrivals.dart';
import '../../data/models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'find_widgets.dart';

/// On a bus's page: is it on time? For an operator that works with Buspilot
/// (server#113) from the bus itself, while it is on its way; else by the
/// timetable. [live]: the bus as the engine sees it, null when it does not
/// (yet).
class RideLiveStatus extends StatelessWidget {
  const RideLiveStatus({super.key, required this.ride, required this.live, required this.now, this.toChosen = true});

  final Ride ride;
  final RideLive? live;
  final DateTime now;

  /// The rider chose where to get off: say when the bus is there.
  final bool toChosen;

  /// Whether [live] has times from the bus itself for this ride.
  static bool isLive(RideLive? live, Ride ride, DateTime now) {
    if (live == null) return false;
    final v = live.visitAt(ride.from, now);
    return switch (v.kind) {
      VisitKind.onTheWay || VisitKind.delayed || VisitKind.atStop => live.knows(v),
      _ => false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final theme = Theme.of(context);
    final b = context.brand;
    final live = this.live;
    final visit = live?.visitAt(ride.from, now);
    final office = ride.run.operator.isOffice;

    Widget row(Widget? badge, String text, {Color? color, Key? key}) => Row(
      key: key,
      children: [
        if (badge != null) ...[badge, const SizedBox(width: 8)],
        Flexible(child: Text(text, style: theme.textTheme.titleMedium?.copyWith(color: color))),
      ],
    );
    Widget note(String text) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(text, style: theme.textTheme.bodySmall),
    );

    final List<Widget> lines;
    if (live == null || visit == null || visit.kind == VisitKind.scheduled) {
      final countdown = timetableCountdown(context, ride.departure, now);
      lines = [
        Row(
          children: [
            TimetableBadge(office: office),
            const SizedBox(width: 8),
            if (countdown != null) Flexible(child: Text(countdown)),
          ],
        ),
        note(office ? l.timetableNoteRide : l.timetableNote),
      ];
    } else if (visit.kind == VisitKind.cancelled) {
      lines = [
        row(
          Icon(Icons.cancel_outlined, color: theme.colorScheme.error),
          l.statusCancelled,
          color: theme.colorScheme.error,
          key: const ValueKey('ride-cancelled'),
        ),
      ];
    } else if (visit.kind == VisitKind.passed) {
      lines = [
        row(
          null,
          live.trip.status == TripStatus.completed
              ? l.statusFinished
              : l.statusLeft(ride.fromStop.name.resolve(lang)),
          key: const ValueKey('ride-left'),
        ),
      ];
    } else if (!live.knows(visit)) {
      // On its way, but it sends no position now: the plan is all there is.
      lines = [row(TimetableBadge(office: office), l.statusUnknown, color: b.unknownText), note(l.rideNoSignal)];
    } else {
      final late = visit.kind == VisitKind.delayed;
      final alight = live.visitAt(ride.to, now);
      lines = [
        row(
          const SourceBadge(key: ValueKey('ride-live'), live: true),
          switch (visit.kind) {
            VisitKind.atStop => l.statusAtStop,
            VisitKind.delayed => l.statusLate(visit.delay.inMinutes),
            _ => l.statusOnTime,
          },
          color: late ? b.delayedText : null,
        ),
        const SizedBox(height: 8),
        if (visit.kind != VisitKind.atStop)
          Text(_expected(context, visit, ride.from), style: theme.textTheme.bodyLarge),
        if (toChosen && live.knows(alight) && alight.time != null)
          Text(_expected(context, alight, ride.to), style: theme.textTheme.bodyLarge),
        note(l.rideTimesPlanned),
      ];
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines);
  }

  /// "Arrives at 三宮 at 10:38", with "about 5 min late" when it is.
  String _expected(BuildContext context, Visit v, int position) {
    final l = context.l10n;
    final stop = ride.run.stopAt(position).name.resolve(context.lang);
    final time = areaTime(v.time ?? v.scheduled!, ride.run.operator);
    final minutes = v.delay.inMinutes;
    if (v.delay < delayThreshold) return v.origin ? l.etaDepartsAt(stop, time) : l.etaArrivesAt(stop, time);
    return v.origin ? l.etaDepartsAround(stop, time, minutes) : l.etaArrivesAround(stop, time, minutes);
  }
}
