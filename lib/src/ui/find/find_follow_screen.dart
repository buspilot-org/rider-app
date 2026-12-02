import 'package:material_ui/material_ui.dart';

import '../../area/area_trips.dart';
import '../../data/arrivals.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../alert_settings_screen.dart';
import '../widgets.dart';
import 'find_widgets.dart';

/// Which buses at the stop: the one found, or every bus of its route.
enum _Which { thisBus, route }

enum _Days { service, weekdays, once }

const _minuteChoices = [3, 5, 10];

/// "Notify me for this bus" from a search result or a stop's timetable
/// (rider-app#68): a follow (`follow_stop`, server#73) of the stop where
/// the rider gets on, with the row ids from the area file. Once followed,
/// the stop's route is on home like any other follow, labelled 時刻表.
class FindFollowScreen extends StatefulWidget {
  const FindFollowScreen({super.key, required this.run, required this.position});

  /// The bus, and where in its pattern the rider gets on.
  final TripRun run;
  final int position;

  @override
  State<FindFollowScreen> createState() => _FindFollowScreenState();
}

class _FindFollowScreenState extends State<FindFollowScreen> {
  _Which _which = _Which.thisBus;
  _Days _days = _Days.service;
  int _minutes = 5;
  bool _busy = false;

  TripRun get _run => widget.run;
  String get _stopId => _run.stopAt(widget.position).id;

  /// A lasting follow of this stop that already covers this bus, as when
  /// the screen opened (a save does not flip the screen under the push
  /// question). A one-time follow does not count: the rider may want more.
  Subscription? _existing;
  bool _checked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checked) return;
    _checked = true;
    _existing = followsCovering(AppScope.read(context), _run, widget.position)
        .where((f) => f.schedule.days != FollowDays.once)
        .firstOrNull;
  }

  /// Whether the bus runs on any day Monday to Friday at all.
  bool get _runsOnWeekdays => _run.area.calendars[_run.trip.calendar].weekdays & mondayToFriday != 0;

  Subscription _build() => Subscription(
    operatorId: _run.operator.id,
    stopId: _stopId,
    routeIds: _which == _Which.route ? [_run.route.id] : const [],
    tripId: _which == _Which.thisBus ? _run.trip.id : null,
    schedule: switch (_days) {
      _Days.service => const FollowSchedule.serviceDays(),
      _Days.weekdays => const FollowSchedule.weekdays(mondayToFriday),
      _Days.once => FollowSchedule.once(_run.serviceDate),
    },
    triggerValue: _minutes,
  );

  Future<void> _save() async {
    setState(() => _busy = true);
    final state = AppScope.read(context);
    final l = context.l10n;
    try {
      final isNew = await state.saveSubscription(_build());
      if (!mounted) return;
      if (isNew) await offerPush(context, state);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.findFollowSaved)));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final theme = Theme.of(context);
    final op = _run.operator;
    final stop = _run.stopAt(widget.position);
    final time = areaTime(_run.departureAt(widget.position), op);
    final route = _run.route;
    final existing = _existing;
    final header = theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary);
    // The day the bus leaves here (after midnight: the next calendar day);
    // the follow itself is for its service date.
    final date = areaDate(_run.departureAt(widget.position), op, lang);

    return Scaffold(
      appBar: AppBar(title: Text(l.findFollowTitle)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AreaRouteChip(route: route),
                Text(op.name.resolve(lang), style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: StopNameText(stop.name, style: theme.textTheme.titleLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(l.followWhichBuses, style: header),
          ),
          RadioGroup<_Which>(
            groupValue: _which,
            onChanged: (v) => setState(() => _which = v!),
            child: Column(
              children: [
                RadioListTile(
                  key: const ValueKey('find-follow-this'),
                  value: _Which.thisBus,
                  title: Text(l.findFollowThisBus(time)),
                ),
                RadioListTile(
                  key: const ValueKey('find-follow-route'),
                  value: _Which.route,
                  title: Text(l.findFollowRoute(route.shortName ?? route.name.resolve(lang))),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(l.findFollowWhen, style: header),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              children: [
                for (final m in _minuteChoices)
                  ChoiceChip(
                    key: ValueKey('find-follow-min-$m'),
                    label: Text(l.followSumMinutes(m)),
                    selected: _minutes == m,
                    onSelected: (_) => setState(() => _minutes = m),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(l.followWhichDays, style: header),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (d, label) in [
                  (_Days.service, l.followDaysService),
                  if (_runsOnWeekdays) (_Days.weekdays, l.findFollowWeekdays),
                  (_Days.once, l.followDaysOnceOn(date)),
                ])
                  ChoiceChip(
                    key: ValueKey('find-follow-days-${d.name}'),
                    label: Text(label),
                    selected: _days == d,
                    onSelected: (_) => setState(() => _days = d),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TimetableBadge(),
                const SizedBox(width: 8),
                Expanded(child: Text(l.findFollowTimetable, style: theme.textTheme.bodySmall)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: existing == null
                ? FilledButton.icon(
                    key: const ValueKey('find-follow-save'),
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: Text(l.findFollowSave),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(l.findFollowExisting),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('find-follow-settings'),
                        onPressed: () => Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            builder: (_) => AlertSettingsScreen(subscription: existing, routeId: route.id),
                          ),
                        ),
                        icon: const Icon(Icons.notifications_outlined),
                        label: Text(l.alertSettings),
                      ),
                    ],
                  ),
          ),
          AttributionBlock(area: _run.area, operators: [op]),
        ],
      ),
    );
  }
}

/// The rider's follows of the stop where [run] is at [position] that cover
/// this bus (any bus there, its route, or this very trip), not over yet.
List<Subscription> followsCovering(AppState state, TripRun run, int position) {
  final catalog = state.catalog;
  final now = state.clock();
  return [
    for (final f in catalog.followsAt(run.stopAt(position).id))
      if (!followIsOver(catalog, f, now) &&
          switch (f.scope) {
            FollowScope.anyRoute => true,
            FollowScope.routes => f.routeIds.contains(run.route.id),
            FollowScope.trip => f.tripId == run.trip.id,
            FollowScope.liveTrip => false,
          })
        f,
  ];
}

/// Whether the rider gets a reminder for [run] at [position] on its day.
bool hasReminder(AppState state, TripRun run, int position) =>
    followsCovering(state, run, position).any((f) => f.schedule.covers(run.serviceDate));
