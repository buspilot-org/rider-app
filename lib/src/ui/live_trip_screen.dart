import 'package:material_ui/material_ui.dart';

import '../data/any_order.dart';
import '../data/arrivals.dart';
import '../data/live_api.dart';
import '../data/models.dart';
import '../data/route_progress.dart';
import '../state/app_state.dart';
import 'alert_settings_screen.dart';
import 'home_screen.dart';
import 'page_width.dart';
import 'route_link.dart';
import 'stop_timeline.dart';
import 'theme.dart';
import 'widgets.dart';

/// A live trip with its own planned stops (an extra trip, a tour): the stops
/// in order with planned time, state and ETA; the last ones as a group while
/// their order is open (server#120). Riders follow a stop of this
/// one trip.
class LiveTripScreen extends StatefulWidget {
  const LiveTripScreen({super.key, required this.tripInstanceId, this.highlightSequence});

  final String tripInstanceId;
  final int? highlightSequence;

  @override
  State<LiveTripScreen> createState() => _LiveTripScreenState();
}

class _LiveTripScreenState extends State<LiveTripScreen> with Polling {
  late final LiveWatch _watch;

  @override
  void initState() {
    super.initState();
    _watch = AppScope.read(context).watch(LiveTarget.trip(widget.tripInstanceId));
  }

  @override
  void coveredChanged(bool covered) => _watch.covered(covered);

  @override
  void dispose() {
    _watch.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final trip = state.liveTrip(widget.tripInstanceId);
    if (trip == null) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text(l.liveTripGone)));
    }
    final catalog = state.catalog;
    final op = catalog.operator(trip.operatorId ?? '');
    final route = trip.routeId == null ? null : catalog.route(trip.routeId!);
    final now = state.clock();
    final title = liveTripTitle(context, trip);
    final scheme = Theme.of(context).colorScheme;
    final lineColor = route == null
        ? scheme.primary
        : routeColors(route.color, route.textColor, scheme).background;
    final stops = stopsAsServed(trip);
    final lang = context.lang;
    final rows = <TimelineStop>[
      for (final s in stops)
        (
          name: s.stopName.resolve(lang),
          visit: liveVisitAt(trip, s.sequence, now),
          // Of this trip, or every trip of the rider's team at the stop.
          followed: catalog.followOfLiveStop(trip, s.sequence) != null,
          paused: catalog.followOfLiveStop(trip, s.sequence)?.isMuted(now) ?? false,
        ),
    ];
    // Open stops in any order stand below the line, which ends before them.
    final undecided = rows.indexWhere((r) => r.visit?.orderOpen ?? false);
    final lastOnLine = rows.lastIndexWhere((r) => !(r.visit?.orderOpen ?? false) && !(r.visit?.leftOut ?? false));
    // Where the trip ends: with stops in any order only once it is known.
    final ordered = trip.anyOrderStops.isEmpty;
    bool endsAt(int i) => ordered || (rows[i].visit?.terminal ?? false);
    final loop = rows.isNotEmpty && endsAt(rows.length - 1) && isLoopRoute([for (final s in stops) s.stopId]);
    final nextIndex = nextStopIndex([for (final r in rows) r.visit]);
    final travelled = travelledPosition(rows, now);
    final busStale = (trip.live?.stale ?? false) || trip.offRouteSince != null;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            // The route's screen with this trip, where its map is (#102).
            if (route != null) ...[
              BadgeBeside(child: RouteLink(route: route, patternId: trip.patternId, tripInstanceId: trip.id)),
              const SizedBox(width: 4),
            ],
            Expanded(child: Text(title, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: state.refresh,
        child: PageListView(
          children: [
            const UpdatedLine(),
            ListTile(
              leading: OperatorAvatar(operator: op),
              title: Text(op?.name.resolve(context.lang) ?? ''),
              subtitle: trip.visibleUntil == null
                  ? null
                  : Text(l.liveTripVisibleUntil(formatTime(trip.visibleUntil!, op))),
            ),
            if (rows.isNotEmpty) RouteStatusLine(stops: rows, operator: op, now: now),
            const Divider(height: 1),
            for (var i = 0; i < rows.length; i++) ...[
              if (i == undecided) AnyOrderHeader(lineColor: lineColor),
              StopTimelineRow(
                key: ValueKey('live-stop-${stops[i].sequence}'),
                index: i,
                stop: rows[i],
                operator: op,
                lineColor: lineColor,
                isNext: i == nextIndex,
                isFirst: i == 0,
                isLast: undecided < 0 && i == lastOnLine,
                loop: loop,
                destination: endsAt(i),
                highlighted: stops[i].sequence == widget.highlightSequence,
                travelled: travelled,
                busStale: busStale,
                now: now,
                onOpen: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AlertSettingsScreen(
                      tripInstanceId: trip.id,
                      stopSequence: stops[i].sequence,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// The live trip's title in the reader's language, or "Extra trip".
String liveTripTitle(BuildContext context, TripInstance trip) {
  final t = trip.title.resolve(context.lang);
  return t.isEmpty ? context.l10n.liveTrip : t;
}
