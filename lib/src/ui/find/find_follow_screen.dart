import 'package:material_ui/material_ui.dart';

import '../../area/area_trips.dart';
import '../../data/arrivals.dart';
import '../../data/models.dart';
import '../../data/route_editions.dart';
import '../../state/app_state.dart';
import '../alert_settings_screen.dart';
import '../follow_paused_note.dart';
import '../page_width.dart';
import '../widgets.dart';
import 'find_widgets.dart';
import 'found_route.dart';
import 'open_data_info.dart';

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

  /// The reminder the rider already gets for this bus here on its day (the
  /// same one the timetable's bell shows), as when the screen opened (a
  /// save does not flip the screen under the push question).
  Subscription? _existing;
  bool _checked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checked) return;
    _checked = true;
    _existing = reminderFor(AppScope.read(context), _run, widget.position);
  }

  /// Whether the bus runs on any day Monday to Friday at all.
  bool get _runsOnWeekdays => _run.area.calendars[_run.trip.calendar].weekdays & mondayToFriday != 0;

  /// The route with the timetable editions of its line that stop here and are
  /// not over, so the follow goes on when the next one starts (#233).
  List<String> get _routes {
    final state = AppScope.read(context);
    final today = serviceDay(_run.operator.location, state.clock());
    final here = state.areas.refIndex.routesAt(_stopId);
    return {
      _run.route.id,
      for (final e in state.areas.refIndex.editionsOf(_run.route.id))
        if (here.contains(e.routeId) && !editionIsOver(e.last, today)) e.routeId,
    }.toList();
  }

  Subscription _build() => Subscription(
    operatorId: _run.operator.id,
    stopId: _stopId,
    routeIds: _which == _Which.route ? _routes : const [],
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
    // An operator that works with Buspilot: its route has to be the rider's
    // before one of its stops can be followed (server#113).
    if (_run.operator.isOffice) {
      final added = await addFoundRoute(context, _run.route.id);
      // Went back meanwhile: no alert the rider does not know of.
      if (!mounted) return;
      if (!added) {
        setState(() => _busy = false);
        return;
      }
    }
    try {
      final isNew = await state.follows.save(_build());
      if (!mounted) return;
      if (isNew) await offerPush(context, state);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(state.follows.waiting ? l.followWaitingNew(state.alertsWord) : l.findFollowSaved)),
      );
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
    final state = AppScope.of(context);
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
      appBar: AppBar(title: Text(l.findFollowTitle(state.alertsWord))),
      body: PageListView(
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
          if (state.offersAlerts) ...[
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
          ],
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
          if (!op.isOffice || state.offersAlerts || state.catalog.route(route.id) == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!op.isOffice) ...[const TimetableBadge(), const SizedBox(width: 8)],
                  Expanded(
                    child: Text(
                      !op.isOffice
                          ? (op.publisherRealtime ? l.findFollowPublisher(state.alertsWord) : l.findFollowTimetable(state.alertsWord))
                          : [
                              if (state.offersAlerts) l.findFollowLive,
                              if (state.catalog.route(route.id) == null) l.foundRouteAdds,
                            ].join('\n'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: existing == null
                ? FilledButton.icon(
                    key: const ValueKey('find-follow-save'),
                    onPressed: _busy ? null : _save,
                    icon: Icon(state.offersAlerts ? Icons.notifications_active_outlined : Icons.star_border),
                    label: Text(l.findFollowSave(state.alertsWord)),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (existing.livePausedAt == null)
                        Text(l.findFollowExisting(state.alertsWord))
                      else
                        FollowPausedNote(operator: state.catalog.operator(existing.operatorId)),
                      if (existing.mutedUntil case final until?
                          when state.offersAlerts && existing.isMuted(_run.departureAt(widget.position)))
                        Text(
                          l.alertPausedThrough(areaDate(until.subtract(const Duration(minutes: 1)), op, lang)),
                          style: theme.textTheme.bodySmall,
                        ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('find-follow-settings'),
                        onPressed: () => Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            builder: (_) => AlertSettingsScreen(subscription: existing, routeId: route.id),
                          ),
                        ),
                        icon: Icon(state.offersAlerts ? Icons.notifications_outlined : Icons.tune),
                        label: Text(l.alertSettings(state.alertsWord)),
                      ),
                    ],
                  ),
          ),
          OpenDataInfo.forArea(area: _run.area, operators: [op]),
        ],
      ),
    );
  }
}

/// The rider's follows of the stop where [run] is at [position] that cover
/// this bus (any bus there, its route, or this very trip), not over yet.
List<Subscription> _followsCovering(AppState state, TripRun run, int position) {
  final catalog = state.catalog;
  final now = state.clock();
  return [
    for (final f in catalog.followsAt(run.stopAt(position).id))
      if (!followIsOver(catalog, f, now) &&
          switch (f.scope) {
            FollowScope.anyRoute => true,
            FollowScope.routes => f.routeIds.contains(run.route.id),
            FollowScope.trip => f.tripId == run.trip.id,
            FollowScope.liveTrip || FollowScope.audience => false,
          })
        f,
  ];
}

/// The reminder the rider gets for [run] at [position]: a follow of that
/// stop covering this bus whose days include the bus's service date (a bus
/// after midnight belongs to the day before), one-time follows included.
/// One not paused at the bus's departure comes first. The timetable's bell,
/// the bus detail screen and the follow screen all use this, so they agree.
Subscription? reminderFor(AppState state, TripRun run, int position) {
  final at = run.departureAt(position);
  final covering = [
    for (final f in _followsCovering(state, run, position))
      if (f.schedule.covers(run.serviceDate)) f,
  ];
  return covering.where((f) => !f.isMuted(at)).firstOrNull ?? covering.firstOrNull;
}

/// Whether the rider has a reminder for one bus at one stop on its day.
enum ReminderState {
  none,
  set,

  /// Set, but paused at the bus's departure.
  paused,
}

ReminderState reminderState(AppState state, TripRun run, int position) {
  final r = reminderFor(state, run, position);
  if (r == null) return ReminderState.none;
  return state.offersAlerts && r.isMuted(run.departureAt(position)) ? ReminderState.paused : ReminderState.set;
}

/// The bell for [state]: outlined to add, filled when set, the paused bell
/// (as on home's cards) when paused. A star where the app offers no alerts:
/// there it only puts the bus on home.
Icon reminderIcon(BuildContext context, ReminderState state) => switch (state) {
  ReminderState.none => Icon(AppScope.of(context).offersAlerts ? Icons.notifications_none : Icons.star_border),
  ReminderState.set => Icon(
    AppScope.of(context).offersAlerts ? Icons.notifications_active : Icons.star,
    color: Theme.of(context).colorScheme.primary,
  ),
  ReminderState.paused => const Icon(Icons.notifications_paused_outlined),
};

/// What tapping the bell or the button does, for [state].
String reminderLabel(BuildContext context, ReminderState state) => switch (state) {
  ReminderState.none => context.l10n.findFollow(AppScope.of(context).alertsWord),
  ReminderState.set => context.l10n.findReminderSet(AppScope.of(context).alertsWord),
  ReminderState.paused => context.l10n.findReminderPaused,
};
