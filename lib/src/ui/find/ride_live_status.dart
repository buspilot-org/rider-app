import 'package:material_ui/material_ui.dart';

import '../../area/area_trips.dart';
import '../../area/ride_live.dart';
import '../../data/arrivals.dart';
import '../../data/models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'find_widgets.dart';

/// On a bus's page: is it on time? For an operator that works with Buspilot
/// (server#113) from the bus itself, while it is on its way; from the bus
/// company's own live data (server#47), also before; else by the timetable. [live]: the bus as the engine sees it, null when it does not
/// (yet).
class RideLiveStatus extends StatelessWidget {
  const RideLiveStatus({super.key, required this.ride, required this.live, required this.now, this.connected = true, this.streaming = true, this.toChosen = true});

  final Ride ride;
  final RideLive? live;
  final DateTime now;

  /// False: the live state could not be loaded, so nothing is known.
  final bool connected;

  /// The engine's live state is there now; false also while it is being
  /// loaded (again), when a late bus may still be on its way.
  final bool streaming;

  /// The rider chose where to get off: say when the bus is there.
  final bool toChosen;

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

    // The bus does not stop where the rider wants to get off.
    Widget noStop() => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        l.rideSkipped(ride.toStop.name.resolve(lang)),
        key: const ValueKey('ride-alight-skipped'),
        style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.error),
      ),
    );

    final List<Widget> lines;
    if (live != null && live.cancelled) {
      lines = [
        row(
          Icon(Icons.cancel_outlined, color: theme.colorScheme.error),
          l.statusCancelled,
          color: theme.colorScheme.error,
          key: const ValueKey('ride-cancelled'),
        ),
      ];
    } else if (visit?.kind == VisitKind.skipped) {
      lines = [
        row(
          Icon(Icons.not_interested, color: theme.colorScheme.error),
          l.rideSkipped(ride.fromStop.name.resolve(lang)),
          color: theme.colorScheme.error,
          key: const ValueKey('ride-skipped'),
        ),
      ];
    } else if (live == null ||
        visit == null ||
        visit.timetableOnly ||
        visit.kind == VisitKind.scheduled ||
        (live.trip.status == TripStatus.planned && !live.trip.fromPublisher)) {
      // Overdue and not started: "now" would be a guess.
      final noAlight = toChosen && live?.visitAt(ride.to, now).kind == VisitKind.skipped;
      final countdown = (office && now.isAfter(ride.departure)) || (visit?.overdue(now) ?? false)
          ? null : timetableCountdown(context, ride.departure, now);
      lines = [
        Row(
          children: [
            TimetableBadge(office: office),
            const SizedBox(width: 8),
            if (countdown != null) Flexible(child: Text(countdown)),
          ],
        ),
        // Something is known of this bus: not "no live information".
        if (noAlight) noStop() else note(
          !office
              ? l.timetableNote
              : !connected
              ? l.rideNoConnection
              // Should have left, and nothing came from it.
              : live != null && now.isAfter(ride.departure)
              ? l.rideNoNews
              // Over by the timetable, and the engine does not have it.
              : live == null && now.isAfter(ride.run.arrivalAt(ride.run.pattern.stops.length - 1))
              ? (streaming ? l.rideTimeOver : l.rideTimesPlanned)
              : l.timetableNoteRide,
        ),
      ];
    } else if (live.left(visit)) {
      final alight = live.visitAt(ride.to, now);
      final coming = toChosen && !live.finished && live.knows(alight) && alight.time != null;
      lines = [
        row(
          null,
          live.finished
              ? l.statusFinished
              : l.statusLeft(ride.fromStop.name.resolve(lang)),
          key: const ValueKey('ride-left'),
        ),
        // For a rider who is on it.
        if (coming) ...[
          const SizedBox(height: 8),
          Text(_expected(context, alight, ride.to), style: theme.textTheme.bodyLarge),
        ],
        if (toChosen && alight.kind == VisitKind.skipped) noStop(),
        if (!live.finished) note(l.rideTimesPlanned),
      ];
    } else if (!live.knows(visit)) {
      // On its way, but where is not known (no position, off its route).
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
        if (toChosen && alight.kind == VisitKind.skipped) noStop(),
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
