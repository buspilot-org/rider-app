import 'package:material_ui/material_ui.dart';

import '../../area/area_trips.dart';
import '../../state/app_state.dart';
import '../route_link.dart';
import '../widgets.dart';
import 'find_follow_screen.dart';
import 'find_widgets.dart';
import 'open_data_info.dart';
import 'stop_departures_screen.dart';

/// One bus from boarding to getting off: every stop in between with its
/// time by the timetable.
class RideDetailScreen extends StatefulWidget {
  const RideDetailScreen({super.key, required this.ride});

  final Ride ride;

  @override
  State<RideDetailScreen> createState() => _RideDetailScreenState();
}

class _RideDetailScreenState extends State<RideDetailScreen> with Ticking {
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
    final countdown = timetableCountdown(context, ride.departure, now);
    final reminder = reminderState(AppScope.of(context), run, ride.from);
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
                  RouteLink(route: r)
                else
                  AreaRouteChip(route: run.route),
                Text(run.route.name.resolve(lang), style: theme.textTheme.titleMedium),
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
            child: Row(
              children: [
                const TimetableBadge(),
                const SizedBox(width: 8),
                if (countdown != null) Flexible(child: Text(countdown)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(l.timetableNote, style: theme.textTheme.bodySmall),
          ),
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
          for (var pos = ride.from; pos <= ride.to; pos++)
            _StopRow(
              key: ValueKey('detail-stop-$pos'),
              time: areaTime(pos == ride.to ? run.arrivalAt(pos) : run.departureAt(pos), op),
              name: run.stopAt(pos).name.resolve(lang),
              label: pos == ride.from ? l.rideBoard : (pos == ride.to ? l.rideAlight : null),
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
