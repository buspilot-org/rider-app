import 'package:material_ui/material_ui.dart';

import 'dart:async';

import '../../area/area_trips.dart';
import '../../area/ride_live.dart';
import '../../data/arrivals.dart' show serviceDay;
import '../../data/live_api.dart' show LiveTarget;
import '../../data/models.dart' show BusRoute, Json;
import '../../state/app_state.dart';
import '../../state/later_trips.dart';
import '../publisher_notices.dart';
import '../route_link.dart';
import '../widgets.dart';
import 'find_follow_screen.dart';
import 'find_widgets.dart';
import 'found_route.dart';
import 'open_data_info.dart';
import 'ride_live_status.dart';
import 'stop_departures_screen.dart';

/// One bus from boarding to getting off: every stop in between with its
/// time by the timetable. For an operator that works with Buspilot
/// (server#113) also whether the bus is on time, live while this is open.
class RideDetailScreen extends StatefulWidget {
  const RideDetailScreen({super.key, required this.ride, this.toChosen = true});

  final Ride ride;

  /// The rider chose where to get off; false for a bus from a stop's list,
  /// shown to its last stop.
  final bool toChosen;

  @override
  State<RideDetailScreen> createState() => _RideDetailScreenState();
}

class _RideDetailScreenState extends State<RideDetailScreen> with Ticking {
  /// The live state of the bus's route, while this screen is on top.
  LiveWatch? _watch;
  bool _onTop = true;
  bool _adding = false;

  /// Every trip of the route when this opened. The stream's messages can
  /// leave out the buses that are not due soon or ended a while ago; one
  /// that is cancelled or finished must not look planned.
  List<Json> _day = const [];

  /// When [_day] was asked for; null: ask (again).
  DateTime? _dayAt;

  /// When the answer in [_day] was asked for.
  DateTime? _dayFrom;
  static const _dayMaxAge = Duration(minutes: 5);

  /// A bus of a later day may be cancelled already (#240): neither the stream
  /// nor [_day] has it before its day.
  late final _laterTrips = LaterTrips(() => setState(() {}));

  /// The bus as last seen, for a short break of the connection.
  RideLive? _last;
  DateTime? _lastAt;

  /// When the stream last had the bus.
  DateTime? _seenAt;

  /// Older than this (back from the background) it says nothing any more.
  static const _lastMaxAge = Duration(minutes: 1);

  /// No live state for [_grace]: nothing is known any more.
  Timer? _lost;
  bool _connected = true;
  static const _grace = Duration(seconds: 10);

  /// The bus in the live state there is now.
  RideLive? _live(AppState state, DateTime now) {
    final run = widget.ride.run;
    // A publisher's runs (server#47): there while they are current, else the
    // timetable.
    if (!run.operator.isOffice) return RideLive.find(run, state.routeViews(run.route.id), now);
    if (state.routeGone(run.route.id)) {
      _lost?.cancel();
      _connected = false;
      _day = const [];
      return _last = null;
    }
    final today = serviceDay(run.operator.location, now);
    final later = RideLive.fromRows(run, _laterTrips.rows, now);
    if (run.serviceDate.isAfter(today)) {
      if (_onTop) unawaited(_laterTrips.look(state, run.route.id, run.serviceDate));
      if (later != null) return later;
    } else if (later != null && (_dayFrom?.isBefore(run.midnight) ?? true)) {
      // Its day has begun while this is open: still cancelled until the
      // engine tells of the new day.
      final live = RideLive.find(run, state.routeViews(run.route.id), now);
      if (live == null) {
        if (_dayAt?.isBefore(run.midnight) ?? true) unawaited(_loadDay(now));
        return later;
      }
    }
    if (state.watching(run.route.id)) {
      _lost?.cancel();
      _lost = null;
      if (!_connected) _dayAt = null;
      _connected = true;
      _lastAt = now;
      final live = RideLive.find(run, state.routeViews(run.route.id), now);
      if (live != null) {
        _seenAt = now;
        return _last = live;
      }
      if (_dayAt == null || now.difference(_dayAt!) > _dayMaxAge) unawaited(_loadDay(now));
      final day = RideLive.find(run, _day, now);
      // Does [_day] know more than the stream last said?
      final newer = day != null && (_seenAt == null || _dayFrom!.isAfter(_seenAt!));
      if (newer && day.over) return _last = day;
      // Finished stays finished; a cancelled bus may run after all.
      final last = _last;
      return _last = last != null && (last.finished || last.cancelled && !newer) ? last : null;
    }
    if (_connected) {
      _lost ??= Timer(_grace, () {
        if (mounted) setState(() => _connected = false);
      });
    }
    final before = _last ?? RideLive.find(run, _day, now);
    final at = _last == null ? _dayAt : _lastAt;
    return _connected && at != null && now.difference(at) <= _lastMaxAge || (before?.over ?? false) ? before : null;
  }

  Future<void> _loadDay(DateTime now) async {
    _dayAt = now;
    final trips = await AppScope.read(context).routeDay(widget.ride.run.route.id);
    if (!mounted) return;
    // Not answered: again with the next look at the clock.
    if (trips == null) {
      _dayAt = null;
      return;
    }
    setState(() {
      _day = trips;
      _dayFrom = now;
    });
  }

  @override
  void initState() {
    super.initState();
    final run = widget.ride.run;
    if (!run.operator.canBeLive) return;
    _watch = AppScope.read(context).watch(LiveTarget.route(run.route.id));
    if (!run.operator.isOffice) return;
    unawaited(_loadDay(AppScope.read(context).clock()));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    if (onTop == _onTop) return;
    _onTop = onTop;
    _watch?.covered(!onTop);
  }

  @override
  void dispose() {
    _watch?.cancel();
    _lost?.cancel();
    _laterTrips.close();
    super.dispose();
  }

  /// The route's page with its map and this bus; a route the rider does not
  /// have is added first (the button says so).
  Future<void> _openMap() async {
    final run = widget.ride.run;
    setState(() => _adding = true);
    final added = await addFoundRoute(context, run.route.id);
    if (!mounted) return;
    setState(() => _adding = false);
    // The rider went on to another page meanwhile: stay there.
    if (!added || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final at = _onRoute(AppScope.read(context).catalog.route(run.route.id));
    await openRoute(context, run.route.id, patternId: at.patternId, highlightSequence: at.sequence, tripKey: run.key);
  }

  /// The way of [route] this bus runs, and its stop where the rider gets on.
  ({String? patternId, int? sequence}) _onRoute(BusRoute? route) {
    final pattern = route?.patterns.where((p) => p.trips.any((t) => t.id == widget.ride.run.trip.id)).firstOrNull;
    final from = widget.ride.from;
    return (
      patternId: pattern?.id,
      sequence: pattern == null || from >= pattern.stops.length ? null : pattern.stops[from].sequence,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final now = AppScope.of(context).clock();
    final ride = widget.ride;
    final run = ride.run;
    final op = run.operator;
    final theme = Theme.of(context);
    final headsign = ride.headsign;
    // The name once, and whole, where the chip already says it (#86, #235).
    final nameOnce = sameText(areaRouteChipLabel(run.route, lang), run.route.name.resolve(lang));
    final state = AppScope.of(context);
    final reminder = reminderState(state, run, ride.from);
    final live = _live(state, now);
    return Scaffold(
      appBar: AppBar(title: Text(l.rideDetailTitle)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // A route the rider also has (same row id): its chip opens it (#102).
                if (AppScope.of(context).catalog.route(run.route.id) case final r?)
                  // On this bus, not on the first way the route runs (#237).
                  RouteLink(
                    route: r,
                    patternId: _onRoute(r).patternId,
                    highlightSequence: _onRoute(r).sequence,
                    tripKey: run.key,
                    whole: nameOnce,
                  )
                else
                  AreaRouteChip(route: run.route, whole: nameOnce),
                if (!nameOnce) Text(run.route.name.resolve(lang), style: theme.textTheme.titleMedium),
                if (headsign != null) Text(l.rideToward(headsign.resolve(lang))),
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text(op.name.resolve(lang))),
          if (fareText(context, op) case final fare?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(fare, key: const ValueKey('ride-fare'), style: theme.textTheme.titleSmall),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: RideLiveStatus(ride: ride, live: live, now: now, connected: _connected, streaming: state.watching(run.route.id), toChosen: widget.toChosen),
          ),
          PublisherNotices(
            notices: [
              // Over before this bus leaves (one of tomorrow): not about it.
              for (final n in state.routeNotices(run.route.id))
                if (n.concerns(run.trip.id) && n.shownAt(ride.departure)) n,
            ],
            markSomeBuses: false,
          ),
          const SizedBox(height: 8),
          // A reminder needs alerts.
          if (state.offersAlerts)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: FilledButton.tonalIcon(
                key: const ValueKey('ride-follow'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => FindFollowScreen(run: run, position: ride.from),
                  ),
                ),
                icon: reminderIcon(context, reminder),
                label: Text(reminderLabel(context, reminder)),
              ),
            ),
          if (op.isOffice)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('ride-map'),
                    onPressed: _adding ? null : _openMap,
                    icon: const Icon(Icons.map_outlined),
                    label: Text(l.rideMap),
                  ),
                  if (state.catalog.route(run.route.id) == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(l.foundRouteAdds, style: theme.textTheme.bodySmall),
                    ),
                ],
              ),
            ),
          for (var pos = ride.from; pos <= ride.to; pos++)
            _StopRow(
              key: ValueKey('detail-stop-$pos'),
              time: areaTime(pos == ride.to ? run.arrivalAt(pos) : run.departureAt(pos), op),
              name: run.stopAt(pos).name.resolve(lang),
              label: pos == ride.from ? l.rideBoard : (pos == ride.to && widget.toChosen ? l.rideAlight : null),
              first: pos == ride.from,
              last: pos == ride.to,
            ),
          OpenDataInfo.forArea(area: run.area, operators: [op]),
        ],
      ),
    );
  }
}

/// A stop on the timeline; boarding and getting off stand out.
class _StopRow extends StatelessWidget {
  const _StopRow({
    super.key,
    required this.time,
    required this.name,
    this.label,
    this.first = false,
    this.last = false,
  });

  final String time;
  final String name;
  final String? label;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strong = label != null;
    final line = theme.colorScheme.primary;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 76,
            child: Padding(
              padding: const EdgeInsets.only(left: 16, top: 10),
              child: Text(
                time,
                softWrap: false,
                style: strong ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium,
              ),
            ),
          ),
          SizedBox(
            width: 32,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  children: [
                    Expanded(child: Container(width: 4, color: first ? Colors.transparent : line)),
                    Expanded(child: Container(width: 4, color: last ? Colors.transparent : line)),
                  ],
                ),
                Container(
                  width: strong ? 16 : 10,
                  height: strong ? 16 : 10,
                  decoration: BoxDecoration(
                    color: strong ? line : theme.colorScheme.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: line, width: 3),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              child: Row(
                children: [
                  Flexible(child: Text(name, style: strong ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium)),
                  if (label != null) ...[
                    const SizedBox(width: 8),
                    Text(label!, style: theme.textTheme.labelLarge?.copyWith(color: line)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
