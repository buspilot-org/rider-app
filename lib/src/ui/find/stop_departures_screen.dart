import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../area/area_search.dart';
import '../../area/area_trips.dart';
import '../../state/app_state.dart';
import '../widgets.dart';
import 'find_follow_screen.dart';
import 'find_search_screen.dart';
import 'find_widgets.dart';
import 'open_data_info.dart';
import 'ride_detail_screen.dart';

/// Rebuilds every 30 seconds so countdowns stay right (the timetable itself
/// is on the phone; nothing is fetched).
mixin Ticking<T extends StatefulWidget> on State<T> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }
}

/// The next buses from one stop (all its poles), each with where it goes
/// and its next stop, so riders know which pole and which direction.
class StopDeparturesScreen extends StatefulWidget {
  const StopDeparturesScreen({super.key, required this.stop});

  final StopGroup stop;

  @override
  State<StopDeparturesScreen> createState() => _StopDeparturesScreenState();
}

class _StopDeparturesScreenState extends State<StopDeparturesScreen> with Ticking {
  @override
  void initState() {
    super.initState();
    // A new timetable may have started (04:00 JST): check, at most every
    // five minutes. The screen keeps the stops it was opened with.
    final state = AppScope.read(context);
    state.areas.sync();
    // This screen shows the 時刻表 note itself (D5): the route screen need
    // not show it again.
    if (!state.store.timetableNoteSeen) state.store.setTimetableNoteSeen();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final now = AppScope.of(context).clock();
    final stop = widget.stop;
    final departures = departuresFrom(stop, now).take(20).toList();
    final oneFare = sameFare(stop.operators);
    final office = stop.operators.any((o) => o.isOffice);
    final theme = Theme.of(context);
    final today = serviceDateOf(stop.operator.location, now);
    final firstTomorrow = departures.indexWhere((d) => _isAfterToday(d, today));
    return Scaffold(
      appBar: AppBar(title: Text(stop.name.resolve(lang))),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: StopNameText(stop.name, style: theme.textTheme.headlineSmall),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              [
                for (final op in stop.operators) op.name.resolve(lang),
                stop.area.name.resolve(lang),
                if (stop.poles > 1) l.findPoles(stop.poles),
              ].join(' · '),
            ),
          ),
          if (oneFare)
            if (fareText(context, stop.operator) case final fare?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(fare, key: const ValueKey('stop-fare'), style: theme.textTheme.titleSmall),
              ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TimetableBadge(office: office),
                const SizedBox(width: 8),
                Expanded(child: Text(office ? l.timetableNoteTap : l.timetableNote, style: theme.textTheme.bodySmall)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: FilledButton.tonalIcon(
              key: const ValueKey('find-from-here'),
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => FindSearchScreen(from: stop))),
              icon: const Icon(Icons.search),
              label: Text(l.stopFindFromHere),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              l.stopDepartures,
              style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary),
            ),
          ),
          if (departures.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(l.stopNoDepartures)),
          for (final (i, d) in departures.indexed) ...[
            if (i == firstTomorrow)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(l.rideTomorrow, style: theme.textTheme.labelLarge),
              ),
            _DepartureTile(key: ValueKey('dep-${d.run.key}-${d.position}'), departure: d, now: now, showFare: !oneFare),
          ],
          OpenDataInfo.forArea(
            area: stop.area,
            operators: [for (final d in departures) d.run.operator, ...stop.operators],
          ),
        ],
      ),
    );
  }

  /// By service day: tonight's bus after midnight is still today's.
  static bool _isAfterToday(Departure d, DateTime today) => d.run.serviceDate.isAfter(today);
}

class _DepartureTile extends StatelessWidget {
  const _DepartureTile({super.key, required this.departure, required this.now, required this.showFare});

  final Departure departure;
  final DateTime now;

  /// The buses at this stop don't all cost the same.
  final bool showFare;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final d = departure;
    final op = d.run.operator;
    final theme = Theme.of(context);
    final headsign = d.headsign;
    final next = d.nextStop;
    final reminder = reminderState(AppScope.of(context), d.run, d.position);
    final last = d.run.pattern.stops.length - 1;
    return ListTile(
      onTap: d.position >= last
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => RideDetailScreen(ride: Ride(d.run, d.position, last), toChosen: false),
              ),
            ),
      leading: SizedBox(
        width: 80,
        child: Text(areaTime(d.time, op), style: theme.textTheme.titleLarge, softWrap: false),
      ),
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AreaRouteChip(route: d.run.route),
          if (headsign != null) Text(l.rideToward(headsign.resolve(lang))),
        ],
      ),
      subtitle: Text(
        [
          if (next != null) l.rideNextStop(next.name.resolve(lang)),
          ?timetableCountdown(context, d.time, now),
          if (showFare) ?fareText(context, op),
        ].join(' · '),
      ),
      trailing: IconButton(
        key: ValueKey('dep-follow-${d.run.key}-${d.position}'),
        // Filled when a reminder is already set for this bus on its day; a
        // plain button either way (a tap opens the reminder, not a toggle).
        tooltip: reminderLabel(context, reminder),
        icon: reminderIcon(context, reminder),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => FindFollowScreen(run: d.run, position: d.position),
          ),
        ),
      ),
    );
  }
}
