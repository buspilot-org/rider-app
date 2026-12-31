import 'package:material_ui/material_ui.dart';

import '../area/area_data.dart' show AreaData;
import '../data/arrivals.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'alert_settings_screen.dart';
import 'find/find_widgets.dart' show TimetableBadge, timetableCountdown;
import 'find/open_data_info.dart';
import 'follow_paused_note.dart';
import 'publisher_notices.dart';
import 'route_link.dart';
import 'route_screen.dart' show tripKeyOf;
import 'theme.dart';
import 'trip_progress_bar.dart';
import 'widgets.dart';

/// The status chip on a followed stop's card (brand status colours).
/// [departing] is "soon" at the trip's first stop: the bus leaves there.
enum StopStatus { onTime, delayed, arriving, departing, atStop, unknown, cancelled, skipped, notStarted }

/// The chips of a live bus: they carry the live mark, a small filled dot
/// (rider-app#79, D6: static, no pulse).
const liveStatuses = {StopStatus.onTime, StopStatus.delayed, StopStatus.arriving, StopStatus.departing, StopStatus.atStop};

/// Minutes until [time], rounded up.
int minutesUntil(DateTime time, DateTime now) => (time.difference(now).inSeconds / 60).ceil();

/// The chip for [visit], or null when there is nothing to say (no bus today,
/// or the bus has passed).
StopStatus? stopStatus(Visit? visit, DateTime now) {
  if (visit == null) return null;
  final time = visit.time ?? visit.scheduled;
  final soon = time != null && minutesUntil(time, now) <= soonWithinMinutes;
  final offRoute = visit.instance?.offRouteSince != null;
  return switch (visit.kind) {
    VisitKind.cancelled => StopStatus.cancelled,
    VisitKind.skipped => StopStatus.skipped,
    VisitKind.passed => null,
    VisitKind.atStop => StopStatus.atStop,
    // A trip on the timetable only (no live tracking): nothing to say yet.
    VisitKind.scheduled => visit.instance == null ? null : StopStatus.notStarted,
    VisitKind.onTheWay || VisitKind.delayed when offRoute => StopStatus.unknown,
    // In any order, no time yet: neither on time nor late; the card says that
    // the bus is on its way.
    VisitKind.onTheWay || VisitKind.delayed when visit.noTime => null,
    VisitKind.onTheWay || VisitKind.delayed when soon => visit.origin ? StopStatus.departing : StopStatus.arriving,
    VisitKind.delayed => StopStatus.delayed,
    VisitKind.onTheWay => StopStatus.onTime,
  };
}

/// Tint and text colour of [status] in the current theme.
({Color tint, Color text}) stopStatusColors(BuildContext context, StopStatus status) {
  final b = context.brand;
  final scheme = Theme.of(context).colorScheme;
  return switch (status) {
    StopStatus.onTime => (tint: b.onTimeTint, text: b.onTimeText),
    StopStatus.delayed => (tint: b.delayedTint, text: b.delayedText),
    // Yamabuki only as a fill: the text uses arrivingText.
    StopStatus.arriving || StopStatus.departing || StopStatus.atStop => (tint: b.arrivingTint, text: b.arrivingText),
    StopStatus.unknown => (tint: b.unknownTint, text: b.unknownText),
    StopStatus.cancelled ||
    StopStatus.skipped => (tint: scheme.errorContainer, text: scheme.onErrorContainer),
    StopStatus.notStarted => (tint: b.primaryTint, text: b.onPrimaryTint),
  };
}

String stopStatusText(BuildContext context, StopStatus status) {
  final l = context.l10n;
  return switch (status) {
    StopStatus.onTime => l.statusOnTime,
    StopStatus.delayed => l.statusDelayed,
    StopStatus.arriving => l.statusArriving,
    StopStatus.departing => l.statusDeparting,
    StopStatus.atStop => l.statusAtStop,
    StopStatus.unknown => l.statusUnknown,
    StopStatus.cancelled => l.phaseCancelled,
    StopStatus.skipped => l.stopSkipped,
    StopStatus.notStarted => l.statusNotStarted,
  };
}

/// One followed stop (brand App board): operator and status chip, a large
/// ETA, the arrival line, and the bus on its way to the stop.
class StopCard extends StatelessWidget {
  const StopCard({
    super.key,
    required this.subscription,
    required this.operatorId,
    required this.route,
    required this.stopName,
    required this.next,
    required this.now,
    required this.onOpen,
    this.tripTitle,
    this.summary,
    this.position,
    this.onNotice,
  });

  final Subscription subscription;
  final String operatorId;
  final BusRoute? route;
  final String stopName;

  /// For a stop of a live trip: the trip's title.
  final String? tripTitle;

  /// The follow in one plain line (which buses, days, alert time).
  final String? summary;

  /// Where the followed stop is on [route]: the chip marks it when no bus
  /// is shown (#102).
  final StopPosition? position;
  final NextArrival next;
  final DateTime now;
  final VoidCallback onOpen;

  /// Shows the bus company's notice on this ride (server#91); null: none.
  final VoidCallback? onNotice;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final op = state.catalog.operator(operatorId);
    final visit = next.next;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    // A trip without a trip instance (an open timetable, server#46) has no
    // live data: no status, no bus on its way, only the 時刻表 badge. Decided
    // per trip, not per operator (rider-app#79); with no bus today, by the
    // operator.
    final timetableOnly = visit?.timetableOnly ?? op?.isImported ?? false;
    final status = timetableOnly ? null : stopStatus(visit, now);
    final colors = status == null ? null : stopStatusColors(context, status);
    final progress = visit == null || timetableOnly ? null : tripProgress(visit, op, now);
    final offRoute = visit?.instance?.offRouteSince;
    // Where an open timetable comes from: behind a small ⓘ (rider-app#134),
    // also while its publisher's live times are shown.
    final openData = timetableOnly || (op?.isImported ?? false) ? _openDataOf(state.areas.importedAreas, operatorId) : const <OpenDataEntry>[];

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    OperatorAvatar(operator: op, radius: 12),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        [op?.name.resolve(context.lang) ?? '', ?tripTitle].where((t) => t.isNotEmpty).join(' · '),
                        style: muted,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (timetableOnly) ...[
                      const SizedBox(width: 8),
                      const TimetableBadge(key: ValueKey('card-timetable')),
                    ] else if (status != null) ...[
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        // Long labels (large text) ellipsize instead of overflowing.
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: _StatusChip(
                          text: stopStatusText(context, status),
                          tint: colors!.tint,
                          color: colors.text,
                          // Not for times from the cache or an old refresh
                          // (rider-app#183, as on the route screen).
                          live: liveStatuses.contains(status) && state.liveFresh,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _Arrival(
                visit: visit,
                status: status,
                stopName: stopName,
                op: op,
                now: now,
                timetableOnly: timetableOnly,
              ),
              // No signal: no bus dot moving on a guess (like the no-signal map marker).
              if (progress != null && status != StopStatus.unknown) ...[
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TripProgressBar(value: progress),
                ),
              ],
              if (offRoute != null) ...[
                const SizedBox(height: 8),
                Text(
                  l.positionUnknownSince(formatTime(offRoute, op)),
                  style: theme.textTheme.bodySmall?.copyWith(color: context.brand.unknownText),
                ),
              ],
              if (summary case final text? when text.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(text, key: const ValueKey('follow-summary'), style: muted),
              ],
              if (onNotice case final onNotice?)
                PublisherNoticeHint(key: const ValueKey('card-notice'), onOpen: onNotice),
              // Made without signal: say so, no alert comes yet (rider-app#174).
              if (state.follows.queue.stateOf(subscription.id) case (waiting: true, :final isNew)) ...[
                const SizedBox(height: 6),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    isNew ? l.followWaitingNew(state.alertsWord) : l.followWaitingChange,
                    key: const ValueKey('follow-waiting'),
                    style: theme.textTheme.bodySmall?.copyWith(color: context.brand.unknownText),
                  ),
                ),
              ],
              // The server takes it off while a bus is shown live, so also
              // beside the last bus of the day, once that is over.
              if (subscription.livePausedAt != null) ...[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FollowPausedNote(operator: op),
                ),
              ],
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        // Times from an earlier update: how old they are, next
                        // to them (rider-app#174).
                        if (!state.liveFresh && status != null && liveStatuses.contains(status))
                          if (state.updatedAt case final at?) l.asOf(formatLocalTime(at)),
                        if (visit != null &&
                            status == null &&
                            !timetableOnly &&
                            !visit.leftOut &&
                            visit.kind != VisitKind.scheduled)
                          phaseText(context, visit.tripPhase),
                        if (visit case Visit(:final trip?, :final instance))
                          l.tripAt(formatTime(scheduledStart(trip, instance, op, now, day: visit.serviceDay), op)),
                        if (state.offersAlerts && subscription.isMuted(now))
                          l.alertPausedThrough(formatPausedThrough(subscription.mutedUntil!, op, context.lang)),
                      ].join(' · '),
                      style: muted,
                    ),
                  ),
                  if (openData.isNotEmpty) OpenDataInfoButton(entries: openData),
                  // The route with this trip (#102): its own tap target
                  // next to the bell, since the card itself may open the
                  // live trip or the stop's timetable instead.
                  if (route case final r?)
                    if ([visit?.position, position].firstWhere((p) => p?.route.id == r.id, orElse: () => null)
                        case final at)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 148),
                        child: RouteLink(
                          route: r,
                          patternId: at?.pattern.id,
                          highlightSequence: at?.sequence,
                          tripInstanceId: visit?.instance?.id,
                          tripKey: visit == null ? null : tripKeyOf(visit),
                        ),
                      ),
                  IconButton(
                    // From a stop's QR code: not followed yet.
                    tooltip: !state.offersAlerts && subscription.id == null
                        ? l.followStop
                        : l.alertSettings(state.alertsWord),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      !state.offersAlerts
                          ? (subscription.id == null ? Icons.star_border : Icons.tune)
                          : subscription.isMuted(now)
                          ? Icons.notifications_paused_outlined
                          : Icons.notifications_outlined,
                    ),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AlertSettingsScreen(subscription: subscription, routeId: route?.id),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The large ETA ("あと 5分") and the arrival line, or what happened instead.
class _Arrival extends StatelessWidget {
  const _Arrival({
    required this.visit,
    required this.status,
    required this.stopName,
    required this.op,
    required this.now,
    this.timetableOnly = false,
  });

  final Visit? visit;
  final StopStatus? status;
  final String stopName;
  final Operator? op;
  final DateTime now;

  /// Times are the plan only: say so with the countdown ("時刻表では あと5分").
  final bool timetableOnly;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final b = context.brand;
    final visit = this.visit;
    final time = visit?.time ?? visit?.scheduled;
    final lineStyle = theme.textTheme.bodyLarge;
    final etaColor = switch (status) {
      StopStatus.delayed => b.delayedText,
      StopStatus.arriving || StopStatus.departing || StopStatus.atStop => b.arrivingText,
      StopStatus.unknown => b.unknownText,
      _ => b.primary,
    };
    // A clock time without live data (timetable only, or a planned trip
    // whose bus has not started) in the text colour: the large ETA colour
    // and countdown mean live (rider-app#79, D11).
    final planStyle = theme.textTheme.displaySmall?.copyWith(
      fontSize: 44,
      fontWeight: FontWeight.w800,
      height: 1.0,
      color: theme.colorScheme.onSurface,
    );
    // Brand `eta` style: 44 sp, weight 800, line height 1.0.
    final eta = theme.textTheme.displaySmall?.copyWith(
      fontSize: 44,
      fontWeight: FontWeight.w800,
      height: 1.0,
      color: etaColor,
    );
    final etaUnit = theme.textTheme.titleLarge?.copyWith(color: etaColor);

    final upcoming =
        visit != null &&
        time != null &&
        (visit.kind == VisitKind.scheduled || visit.kind == VisitKind.onTheWay || visit.kind == VisitKind.delayed);
    if (visit != null && visit.kind == VisitKind.atStop && visit.origin && visit.leaves != null) {
      // Waiting at the first stop: when it leaves (the scheduled departure),
      // then "departing now"; never a time already past.
      final leaves = visit.leaves!;
      final waiting = leaves.isAfter(now);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (waiting)
            Text(formatTime(leaves, op), style: eta)
          else
            Text(l.etaDepartDue, style: theme.textTheme.titleLarge?.copyWith(color: etaColor)),
          const SizedBox(height: 6),
          Text(waiting ? l.etaDepartsAt(stopName, formatTime(leaves, op)) : stopName, style: lineStyle),
        ],
      );
    }
    if (visit != null && visit.noTime) {
      // One of the last stops in any order (server#120): calm words where the
      // time would be, the planned time only as the plan.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(visit.orderOpen ? l.anyOrderOpen : l.arrivalNoTimeYet, style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(stopName, style: lineStyle),
          if (visit.scheduled case final planned?) Text(l.anyOrderPlanned(formatTime(planned, op)), style: lineStyle),
          if (visit.orderOpen) ...[
            const SizedBox(height: 4),
            Text(
              l.anyOrderHint,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      );
    }
    if (!upcoming) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            visit?.kind == VisitKind.atStop ? l.arrivalAtStop : visitText(context, visit, op, now),
            style: theme.textTheme.titleLarge?.copyWith(color: visit?.kind == VisitKind.atStop ? etaColor : null),
          ),
          const SizedBox(height: 2),
          Text(stopName, style: lineStyle),
        ],
      );
    }

    final t = formatTime(time, op);
    final minutes = minutesUntil(time, now);
    // At the trip's first stop the bus departs.
    final line = visit.origin ? l.etaDepartsAt(stopName, t) : l.etaArrivesAt(stopName, t);
    if (timetableOnly) {
      final countdown = visit.overdue(now) ? null : timetableCountdown(context, time, now);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t, style: planStyle),
          const SizedBox(height: 6),
          Text(line, style: lineStyle),
          if (countdown != null) Text(countdown, key: const ValueKey('card-countdown'), style: lineStyle),
        ],
      );
    }
    final Widget big;
    if (visit.kind == VisitKind.scheduled) {
      // A planned trip (its bus has not started): the clock time with the
      // chip 運行前, never a countdown and never "arriving now" (D11).
      big = Text(t, style: planStyle);
    } else if (minutes <= 0) {
      big = Text(
        visit.origin ? l.etaDepartDue : l.etaDue,
        style: theme.textTheme.titleLarge?.copyWith(color: etaColor),
      );
    } else {
      big = _EtaMinutes(text: l.etaInMinutes(minutes), minutes: minutes, numberStyle: eta, unitStyle: etaUnit);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        big,
        const SizedBox(height: 6),
        Text(
          visit.kind == VisitKind.delayed
              ? (visit.origin
                    ? l.etaDepartsAround(stopName, t, visit.delay.inMinutes)
                    : l.etaArrivesAround(stopName, t, visit.delay.inMinutes))
              : line,
          style: lineStyle,
        ),
      ],
    );
  }
}

/// "あと 5分" / "in 5 min" with the number in the large `eta` style.
class _EtaMinutes extends StatelessWidget {
  const _EtaMinutes({required this.text, required this.minutes, required this.numberStyle, required this.unitStyle});

  final String text;
  final int minutes;
  final TextStyle? numberStyle;
  final TextStyle? unitStyle;

  @override
  Widget build(BuildContext context) {
    final n = '$minutes';
    final prefixStyle = unitStyle?.copyWith(color: Theme.of(context).colorScheme.onSurface);
    final at = text.indexOf(n);
    final spans = at < 0
        ? [TextSpan(text: text, style: unitStyle)]
        : [
            // "あと" / "in" in the text colour, as on the App board; "5分" in the ETA colour.
            if (at > 0) TextSpan(text: text.substring(0, at), style: prefixStyle),
            TextSpan(text: n, style: numberStyle),
            if (at + n.length < text.length) TextSpan(text: text.substring(at + n.length)),
          ];
    return Text.rich(
      TextSpan(style: unitStyle, children: spans),
      textHeightBehavior: const TextHeightBehavior(applyHeightToFirstAscent: false),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.text, required this.tint, required this.color, this.live = false});

  final String text;
  final Color tint;
  final Color color;

  /// A live bus: a small filled dot before the text (the live mark).
  final bool live;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('stop-status'),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(999)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (live) ...[
          LiveDot(color: color),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
          ),
        ),
      ],
    ),
  );
}

/// The live mark: a small static filled dot (no pulse, D6). Decorative: the
/// chip's words say the same.
class LiveDot extends StatelessWidget {
  const LiveDot({super.key, required this.color, this.size = 7});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      key: const ValueKey('live-dot'),
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}

/// The open-data entry of the imported operator [operatorId], if an area
/// file on the phone has it.
List<OpenDataEntry> _openDataOf(List<AreaData> areas, String operatorId) {
  for (final a in areas) {
    for (final o in a.operators) {
      if (o.id == operatorId) return [(op: o, credit: a.credit)];
    }
  }
  return const [];
}
