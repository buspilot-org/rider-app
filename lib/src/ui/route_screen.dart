import 'package:material_ui/material_ui.dart';

import '../data/api.dart';
import '../data/arrivals.dart';
import '../data/ewkb.dart';
import '../data/live_api.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'alert_settings_screen.dart';
import 'home_screen.dart';
import 'route_map.dart';
import 'stop_card.dart' show minutesUntil;
import 'theme.dart';
import 'widgets.dart';

/// A route: its stops in order with state and ETA for one trip today, and the
/// map where the audience may see it.
/// The ETA label is shown up to this many minutes before the bus reaches
/// the stop: close enough to matter, and few enough painted marker images
/// (each minute is one image in the map style).
const mapEtaMaxMinutes = 30;

/// The labels of the bus on the map (brand App board): minutes until it
/// reaches the first stop the rider follows that it has not reached ("あと
/// 5分"), and how late it is ("+5分"), taken from that same stop, else from
/// the bus's next stop. [followed] are the visits of the followed stops in
/// route order. Null: no label.
({int? eta, int? delay}) mapBusLabels({required List<Visit?> followed, required Visit? next, required DateTime now}) {
  bool ahead(Visit? v) => v != null && (v.kind == VisitKind.onTheWay || v.kind == VisitKind.delayed);
  final stop = followed.where(ahead).firstOrNull;
  final time = stop == null ? null : stop.time ?? stop.scheduled;
  final minutes = time == null ? null : minutesUntil(time, now);
  final eta = minutes != null && minutes > 0 && minutes <= mapEtaMaxMinutes ? minutes : null;
  final source = stop ?? (ahead(next) ? next : null);
  final late = source != null && source.kind == VisitKind.delayed ? source.delay.inMinutes : 0;
  return (eta: eta, delay: late > 0 ? late : null);
}

/// The bus of [instance] from the engine's live state, if shown.
VehiclePosition? liveVehicle(TripInstance? instance) {
  final v = instance?.live?.vehicle;
  return v == null ? null : VehiclePosition(LngLat(v.lng, v.lat), v.recordedAt);
}

class RouteScreen extends StatefulWidget {
  const RouteScreen({
    super.key,
    required this.routeId,
    this.patternId,
    this.highlightSequence,
    this.tripInstanceId,
  });

  final String routeId;
  final String? patternId;
  final int? highlightSequence;

  /// The trip to show first (from a notification), if it is one of today's.
  final String? tripInstanceId;

  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> with Polling {
  String? _patternId;

  /// The chosen trip of the day (trip id or, for live trips, instance id).
  String? _tripKey;

  /// The engine's stream of this route while the screen is open.
  late final LiveWatch _watch;

  @override
  void initState() {
    super.initState();
    _patternId = widget.patternId;
    _watch = AppScope.read(context).watch(LiveTarget.route(widget.routeId));
  }

  @override
  void dispose() {
    _watch.cancel();
    super.dispose();
  }

  static String? _keyOf(Visit v) => v.trip?.id ?? v.instance?.id;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final catalog = state.catalog;
    final route = catalog.route(widget.routeId);
    if (route == null) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text(l.routeGone)));
    }
    final op = catalog.operator(route.operatorId);
    final patterns = route.patterns;
    if (patterns.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(route.name.resolve(context.lang))),
        body: ListTile(leading: const Icon(Icons.event_busy), title: Text(l.arrivalNoBusToday)),
      );
    }
    final pattern = patterns.firstWhere(
      (p) => p.id == _patternId,
      orElse: () => patterns.first,
    );
    final now = state.clock();
    final stops = pattern.stops;

    // Trips of the day, from the visits at the first stop.
    final tripVisits = stops.isEmpty
        ? const <Visit>[]
        : visitsAt(
            catalog: catalog,
            route: route,
            pattern: pattern,
            sequence: stops.first.sequence,
            instances: state.instances,
            now: now,
          );
    final current = currentVisitOfPattern(
      catalog: catalog,
      route: route,
      pattern: pattern,
      instances: state.instances,
      now: now,
    );
    // From a notification: that trip, while it is one of today's.
    String? fromAlert;
    for (final v in tripVisits) {
      if (widget.tripInstanceId != null && v.instance?.id == widget.tripInstanceId) {
        fromAlert = _keyOf(v);
      }
    }
    final selectedKey = _tripKey ?? fromAlert ?? (current == null ? null : _keyOf(current));

    Visit? visitFor(int sequence) {
      for (final v in visitsAt(
        catalog: catalog,
        route: route,
        pattern: pattern,
        sequence: sequence,
        instances: state.instances,
        now: now,
      )) {
        if (_keyOf(v) == selectedKey) return v;
      }
      return null;
    }

    final rows = [for (final s in stops) (stop: s, visit: visitFor(s.sequence))];
    final nextIndex = rows.indexWhere(
      (r) =>
          r.visit != null &&
          r.visit!.kind != VisitKind.passed &&
          r.visit!.kind != VisitKind.atStop,
    );
    final selectedVisit = rows.isEmpty ? null : rows.first.visit;
    final instance = selectedVisit?.instance;
    final active = instance?.status == TripStatus.active;
    final labels = active
        ? mapBusLabels(
            followed: [
              for (final r in rows)
                if (catalog.subscriptionFor(pattern.id, r.stop.sequence) != null) r.visit,
            ],
            next: nextIndex < 0 ? null : rows[nextIndex].visit,
            now: now,
          )
        : (eta: null, delay: null);
    final showMap = catalog.canSeeMap(route) && state.mapStyleUrl.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            RouteBadge(route: route),
            const SizedBox(width: 8),
            Expanded(
              child: Text(route.name.resolve(context.lang), overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: state.refresh,
        child: ListView(
          children: [
            const UpdatedLine(),
            if (showMap)
              SizedBox(
                height: 240,
                child: RouteMap(
                  key: ValueKey(pattern.id),
                  route: route,
                  pattern: pattern,
                  dataVersion: state.fetchedAt,
                  tripInstanceId: active ? instance?.id : null,
                  // From the engine when its live state is there; else the
                  // map polls Supabase (fallback).
                  engineLive: instance?.live != null,
                  vehicle: liveVehicle(instance),
                  // Keep the last position as "no signal" only at map level.
                  stale: (instance?.live?.stale ?? false) && (instance?.live?.mapAccess ?? false),
                  etaMinutes: labels.eta,
                  delayMinutes: labels.delay,
                  // About to reach a stop the rider follows.
                  arriving: active &&
                      rows.any(
                        (r) =>
                            r.visit?.event?.state == StopState.approaching &&
                            catalog.subscriptionFor(pattern.id, r.stop.sequence) != null,
                      ),
                ),
              ),
            if (patterns.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: SegmentedButton<String>(
                  segments: [
                    for (final p in patterns)
                      ButtonSegment(value: p.id, label: Text(p.name)),
                  ],
                  selected: {pattern.id},
                  onSelectionChanged: (s) => setState(() {
                    _patternId = s.first;
                    _tripKey = null;
                  }),
                ),
              ),
            if (tripVisits.isEmpty)
              ListTile(
                leading: const Icon(Icons.event_busy),
                title: Text(l.arrivalNoBusToday),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final v in tripVisits)
                      ChoiceChip(
                        label: Text(
                          v.scheduled == null
                              ? (v.instance?.title.resolve(context.lang) ?? l.liveTrip)
                              : formatTime(v.scheduled!, op),
                        ),
                        avatar: v.kind == VisitKind.cancelled
                            ? const Icon(Icons.cancel_outlined, size: 18)
                            : null,
                        selected: _keyOf(v) == selectedKey,
                        onSelected: (_) => setState(() => _tripKey = _keyOf(v)),
                      ),
                  ],
                ),
              ),
            if (selectedVisit != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  phaseText(context, selectedVisit.tripPhase),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            if (instance?.offRouteSince != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  l.positionUnknownSince(formatTime(instance!.offRouteSince!, op)),
                  style: TextStyle(color: context.brand.unknownText),
                ),
              ),
            const SizedBox(height: 8),
            for (var i = 0; i < rows.length; i++)
              StopTimelineRow(
                key: ValueKey('stop-${rows[i].stop.sequence}'),
                stopName: rows[i].stop.stopName.resolve(context.lang),
                operator: op,
                lineColor: routeColors(route.color, route.textColor, Theme.of(context).colorScheme).background,
                visit: rows[i].visit,
                isNext: i == nextIndex,
                isFirst: i == 0,
                isLast: i == rows.length - 1,
                highlighted: rows[i].stop.sequence == widget.highlightSequence,
                followed: catalog.subscriptionFor(pattern.id, rows[i].stop.sequence) != null,
                onOpen: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AlertSettingsScreen(
                      patternId: pattern.id,
                      stopSequence: rows[i].stop.sequence,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// One stop on a route or live trip: the line, the stop's state and time,
/// and the bell to follow it. Tapping opens [onOpen] (alert settings).
class StopTimelineRow extends StatelessWidget {
  const StopTimelineRow({
    super.key,
    required this.stopName,
    required this.operator,
    required this.lineColor,
    required this.visit,
    required this.isNext,
    required this.isFirst,
    required this.isLast,
    required this.highlighted,
    required this.followed,
    required this.onOpen,
  });

  final String stopName;
  final Operator? operator;
  final Color lineColor;
  final Visit? visit;
  final bool isNext;
  final bool isFirst;
  final bool isLast;
  final bool highlighted;
  final bool followed;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final op = operator;
    final kind = visit?.kind;
    final passed = kind == VisitKind.passed;

    final String stateLabel = switch (kind) {
      VisitKind.passed => l.stopPassed,
      VisitKind.atStop => l.stopAtStop,
      VisitKind.cancelled => l.phaseCancelled,
      null => '',
      _ => isNext ? l.stopNext : l.stopUpcoming,
    };
    final time = visit?.time ?? visit?.scheduled;
    final timeText = time == null ? '' : formatTime(time, op);
    final delayed = kind == VisitKind.delayed;

    return Material(
      color: highlighted ? scheme.primaryContainer.withValues(alpha: 0.4) : null,
      child: InkWell(
        onTap: onOpen,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(width: 16),
              SizedBox(
                width: 24,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Column(
                      children: [
                        Expanded(child: Container(width: 4, color: isFirst ? Colors.transparent : lineColor)),
                        Expanded(child: Container(width: 4, color: isLast ? Colors.transparent : lineColor)),
                      ],
                    ),
                    Container(
                      width: isNext || kind == VisitKind.atStop ? 18 : 12,
                      height: isNext || kind == VisitKind.atStop ? 18 : 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: passed ? scheme.surfaceContainerHighest : scheme.surface,
                        border: Border.all(color: lineColor, width: 3),
                      ),
                      child: kind == VisitKind.atStop
                          ? Icon(Icons.directions_bus, size: 10, color: lineColor)
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stopName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: passed ? scheme.onSurfaceVariant : null,
                          fontWeight: isNext ? FontWeight.bold : null,
                        ),
                      ),
                      if (stateLabel.isNotEmpty)
                        Text(
                          delayed
                              ? '$stateLabel · ${l.delayedBy(visit!.delay.inMinutes)}'
                              : stateLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: kind == VisitKind.cancelled
                                ? scheme.error
                                : delayed
                                ? context.brand.delayedText
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Center(
                child: Text(
                  timeText,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: passed ? scheme.onSurfaceVariant : (delayed ? context.brand.delayedText : null),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              IconButton(
                tooltip: followed ? l.alertSettings : l.followStop,
                icon: Icon(followed ? Icons.notifications_active : Icons.notifications_none),
                color: followed ? scheme.primary : null,
                onPressed: onOpen,
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
