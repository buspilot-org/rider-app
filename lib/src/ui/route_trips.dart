import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'find/find_widgets.dart' show SourceBadge;
import 'stop_card.dart' show minutesUntil;
import 'theme.dart';
import 'widgets.dart';

/// The second line under a route's chip (rider-app#86): its name where it
/// says something the chip does not, else the operator. Never the same text
/// twice (imported routes often have the same short and long name).
String? routeSecondLine(BusRoute route, Operator? op, String lang) {
  final chip = routeChipLabel(route, lang);
  final name = route.name.resolve(lang);
  if (!sameText(name, '') && !sameText(name, chip)) return name;
  final operator = op?.name.resolve(lang);
  if (operator == null || sameText(operator, '') || sameText(operator, chip)) return null;
  return operator;
}

/// The route screen's title (rider-app#86): the coloured chip on the first
/// line, [routeSecondLine] smaller on the second. Long names fade out
/// instead of ending in "…" mid-word.
class RouteTitle extends StatelessWidget {
  const RouteTitle({super.key, required this.route, required this.operator});

  final BusRoute route;
  final Operator? operator;

  /// The app bar height for this title at the phone's text size.
  static double toolbarHeight(BuildContext context) =>
      math.max(kToolbarHeight, 18 + MediaQuery.textScalerOf(context).scale(40));

  @override
  Widget build(BuildContext context) {
    final second = routeSecondLine(route, operator, context.lang);
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RouteBadge(route: route),
        if (second != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              second,
              key: const Key('route-title-second'),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// Where a trip of the day stands, for the trip line and the trips sheet.
enum TripState { before, running, finished, cancelled }

/// One trip of the day: [key] picks it, [name] is its start time ([timed])
/// or an extra trip's title, [live] / [timetable] which mark it gets.
typedef TripEntry = ({
  String key,
  bool timed,
  String name,
  DateTime? start,
  TripState state,
  bool live,
  bool timetable,
});

/// The one line about the shown trip (rider-app#87): 「運行中 · 10:00の便」
/// with one live or timetable mark, and the other trips one tap away.
class TripLine extends StatelessWidget {
  const TripLine({super.key, required this.text, required this.live, required this.timetable, this.onOtherTrips});

  final String text;
  final bool live;
  final bool timetable;
  final VoidCallback? onOtherTrips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  text,
                  key: const Key('trip-shown'),
                  // Screen readers hear live or timetable with the trip,
                  // once, before the stops (the badge then explains it).
                  semanticsLabel: live
                      ? '$text, ${context.l10n.liveBadge}'
                      : timetable
                      ? '$text, ${context.l10n.timetableBadge}'
                      : null,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (live)
                  const SourceBadge(key: Key('route-live'), live: true)
                else if (timetable)
                  const SourceBadge(key: Key('route-timetable'), live: false),
              ],
            ),
          ),
          if (onOtherTrips != null)
            TextButton.icon(
              key: const Key('other-trips'),
              onPressed: onOtherTrips,
              // Not the clock: that is the timetable's mark.
              icon: const Icon(Icons.format_list_bulleted, size: 18),
              label: Text(context.l10n.otherTripsShort),
            ),
        ],
      ),
    );
  }
}

/// The day's trips to pick another one (rider-app#88): trips that are over
/// folded into one grey line, the running one with its live or timetable
/// mark, the next ones with how soon they leave (the very next one
/// stronger), the shown one tinted. Returns the picked trip's key.
Future<String?> showTripsSheet(
  BuildContext context, {
  required List<TripEntry> trips,
  required String? selectedKey,
  required DateTime now,
}) {
  // Only trips that ran: a cancelled one stays in its place (運休).
  bool past(TripEntry t) => t.state == TripState.finished;
  final over = [
    for (final t in trips)
      if (past(t)) t,
  ];
  final rest = [
    for (final t in trips)
      if (!past(t)) t,
  ];
  final nextKey = rest
      .where((t) => t.state == TripState.before && t.start != null && t.start!.isAfter(now))
      .firstOrNull
      ?.key;
  // Open where the shown trip is: unfolded when it is one that is over, or
  // when nothing else is left today.
  var showOver = rest.isEmpty || over.any((t) => t.key == selectedKey);
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final l = context.l10n;
      final theme = Theme.of(context);
      final muted = theme.colorScheme.onSurfaceVariant;
      return StatefulBuilder(
        builder: (context, setState) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: SafeArea(
            child: ListView(
              key: const Key('trips-sheet'),
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(l.tripsToday, style: theme.textTheme.titleMedium),
                ),
                if (over.isNotEmpty)
                  Semantics(
                    expanded: showOver,
                    child: ListTile(
                      key: const Key('trips-over'),
                      dense: true,
                      leading: Icon(showOver ? Icons.expand_less : Icons.expand_more, color: muted),
                      title: Text(
                        l.tripsFinished(over.length),
                        style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                      ),
                      onTap: () => setState(() => showOver = !showOver),
                    ),
                  ),
                if (showOver)
                  for (final t in over) _TripRow(trip: t, selected: t.key == selectedKey, next: false, now: now),
                for (final t in rest)
                  _TripRow(trip: t, selected: t.key == selectedKey, next: t.key == nextKey, now: now),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.trip, required this.selected, required this.next, required this.now});

  final TripEntry trip;
  final bool selected;

  /// The next trip to leave: its countdown stands out.
  final bool next;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final bp = context.brand;
    final muted = theme.colorScheme.onSurfaceVariant;
    final over = trip.state == TripState.finished;
    final start = trip.start;
    final minutes = start == null ? null : minutesUntil(start, now);
    final (String? status, Color? color) = switch (trip.state) {
      TripState.running => (l.tripStateRunning, bp.primaryStrong),
      TripState.finished => (l.phaseFinished, muted),
      TripState.cancelled => (l.phaseCancelled, theme.colorScheme.error),
      // Within the hour: how soon it leaves; later ones only by their time.
      TripState.before when minutes != null && minutes > 0 && minutes <= 60 => (
        l.tripStartsIn(minutes),
        next ? bp.primaryStrong : muted,
      ),
      TripState.before => (null, null),
    };
    final strong = selected || next || trip.state == TripState.running;
    final semantics = [
      trip.timed ? l.tripOf(trip.name) : trip.name,
      ?status,
      if (trip.state == TripState.running && trip.live) l.liveBadge,
      if (trip.state == TripState.running && !trip.live && trip.timetable) l.timetableBadge,
      if (selected) l.tripShown,
    ].join(', ');
    return Semantics(
      label: semantics,
      selected: selected,
      button: true,
      excludeSemantics: true,
      child: Material(
        color: selected ? bp.primaryTint.withValues(alpha: 0.8) : Colors.transparent,
        child: InkWell(
          key: ValueKey('trip-${trip.key}'),
          onTap: () => Navigator.of(context).pop(trip.key),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: 64,
                    maxWidth: math.max(160, MediaQuery.textScalerOf(context).scale(110)),
                  ),
                  child: Text(
                    trip.name,
                    // A day goes above its time where they do not fit.
                    maxLines: 2,
                    overflow: TextOverflow.fade,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: over ? muted : null,
                      fontWeight: strong ? FontWeight.w800 : null,
                      decoration: trip.state == TripState.cancelled ? TextDecoration.lineThrough : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                if (status != null)
                  Flexible(
                    child: Text(
                      status,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: color,
                        fontWeight: next || trip.state == TripState.running ? FontWeight.w700 : null,
                      ),
                    ),
                  ),
                if (trip.state == TripState.running && (trip.live || trip.timetable)) ...[
                  const SizedBox(width: 6),
                  SourceBadge(live: trip.live, compact: true, explain: false),
                ],
                const Spacer(),
                if (selected) Icon(Icons.check, color: theme.colorScheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
