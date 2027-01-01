import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/arrivals.dart';
import '../data/models.dart';
import '../data/pattern_dates.dart';
import '../data/route_editions.dart';
import '../state/app_state.dart';
import 'departure_choice.dart';
import 'follow_paused_note.dart';
import 'follow_text.dart';
import 'page_width.dart';
import 'route_link.dart';
import 'stop_mini_map.dart';
import 'widgets.dart';

/// Follow a stop and set its alerts (`subscription`, server#73).
///
/// - A stop seen on a route ([stopId], [routeId]): edits the follow of that
///   stop that covers the route, else starts one for "this route, every day
///   the bus runs" (one tap). [another] starts a new one even if there is a
///   follow already (a second departure).
/// - A follow from home ([subscription]).
/// - A planned stop of a live trip ([tripInstanceId], [stopSequence]). If
///   the trip is for one of the rider's teams (audiences), the rider chooses
///   between this trip and every trip of the team that stops there (a team
///   follow, server#122); the team is the default.
/// - A team follow from home ([subscription] with an audience).
///
/// The scope (which buses) and the days are under 「詳しく設定」, like the
/// phone's alarm clock.
class AlertSettingsScreen extends StatefulWidget {
  const AlertSettingsScreen({
    super.key,
    this.stopId,
    this.routeId,
    this.subscription,
    this.tripInstanceId,
    this.stopSequence,
    this.another = false,
    this.linkRoute = true,
  }) : assert(stopId != null || subscription != null || (tripInstanceId != null && stopSequence != null));

  final String? stopId;
  final String? routeId;
  final Subscription? subscription;
  final String? tripInstanceId;
  final int? stopSequence;
  final bool another;

  /// The route at the top opens the route screen (#102); off where this
  /// screen was opened from that route screen.
  final bool linkRoute;

  @override
  State<AlertSettingsScreen> createState() => _AlertSettingsScreenState();
}

enum _Pause { off, today, until }

/// Which buses (see [FollowScope]): the route the rider came from, some
/// routes at the stop, any bus, or one departure.
enum _Buses { thisRoute, someRoutes, anyBus, oneBus }

/// The choices offered: minutes or stops before the bus arrives.
const _minuteChoices = [3, 5, 10];
const _stopChoices = [1, 2];

class _AlertSettingsScreenState extends State<AlertSettingsScreen> {
  Subscription? _existing;
  late Subscription _draft;
  _Pause _pause = _Pause.off;
  DateTime? _pauseUntil;
  bool _busy = false;
  bool _initialised = false;

  // Advanced: which buses, which days.
  bool _expanded = false;
  _Buses _buses = _Buses.thisRoute;
  String? _routeId;
  final Set<String> _someRoutes = {};
  String? _tripId;

  /// The bus the rider chose, while [_tripId] stands in for it: another one
  /// on the chosen date or in today's timetable edition, or none (#246).
  ({Departure bus, int? weekdays})? _picked;

  /// The route the rider came from, unless it is a timetable edition that is
  /// over (#233): not always the edition listed ([_routeId]).
  String? _cameFrom;
  FollowDays _days = FollowDays.serviceDays;
  int _weekdays = mondayToFriday;
  DateTime? _date;

  /// The rider's teams (audiences) this live trip is for, or the team of a
  /// team follow.
  List<String> _teams = const [];

  /// The chosen team: a team follow; null for this trip only.
  String? _team;
  bool get _isTeam => _team != null;

  /// A team follow opened from home (no trip).
  bool get _fromTeamFollow => widget.subscription?.isTeam ?? false;

  /// The followed stop; null for a live trip's planned stop.
  String? get _stopId => _isLive || _fromTeamFollow ? null : (widget.subscription?.stopId ?? widget.stopId);
  String? get _tripInstanceId => widget.subscription?.tripInstanceId ?? widget.tripInstanceId;
  int? get _stopSequence => widget.subscription?.stopSequence ?? widget.stopSequence;
  bool get _isLive => _tripInstanceId != null;

  /// The followed stop, resolved from the catalog or the live trips.
  ({String operatorId, BusRoute? route, String subtitle, String stopName, String? stopId, List<BusRoute> routes})?
  _target(AppState state) {
    final lang = context.lang;
    if (_fromTeamFollow) {
      final sub = widget.subscription!;
      final team = teamName(sub.audienceId, state.catalog, lang);
      return (
        operatorId: sub.operatorId,
        route: null,
        subtitle: team.isEmpty ? '' : context.l10n.followSumTeam(team),
        stopName: teamStopName(context, state, sub),
        stopId: sub.stopId,
        routes: const [],
      );
    }
    final stopId = _stopId;
    if (stopId != null) {
      final routes = _routesAt(state, stopId);
      final name = state.catalog.stopName(stopId);
      if (routes.isEmpty || name == null) return null;
      return (
        operatorId: routes.first.operatorId,
        route: state.catalog.route(_routeId ?? '') ?? routes.first,
        subtitle: '',
        stopName: name.resolve(lang),
        stopId: stopId,
        routes: routes,
      );
    }
    final trip = state.liveTrip(_tripInstanceId!);
    if (trip == null || trip.operatorId == null) return null;
    final stop = trip.plannedStopAt(_stopSequence!);
    final title = trip.title.resolve(lang);
    return (
      operatorId: trip.operatorId!,
      route: trip.routeId == null ? null : state.catalog.route(trip.routeId!),
      subtitle: title.isEmpty ? context.l10n.liveTrip : title,
      stopName: stop?.stopName.resolve(lang) ?? '',
      stopId: stop?.stopId,
      routes: const [],
    );
  }

  Widget _wholeName(BusRoute route) =>
      Align(alignment: AlignmentDirectional.centerStart, child: RouteBadge(route: route, whole: true));

  /// The routes to choose from at [stopId], each line once (#233); for a
  /// follow of a stop that the new timetable leaves out, those it had.
  List<BusRoute> _routesAt(AppState state, String stopId) {
    final now = state.clock();
    var routes = state.catalog.routesServing(stopId, now, instances: state.instances);
    if (routes.isEmpty && (_existing ?? widget.subscription) != null) routes = state.catalog.routesAt(stopId);
    return state.catalog.eachLineOnce(routes, now);
  }

  /// "Buses stop here from Apr 1", for the routes where only the next
  /// timetable does (rider-app#249).
  Map<String, String> _servedFrom(AppState state) {
    final stopId = _stopId;
    if (stopId == null) return const {};
    return state.catalog
        .servedFrom(stopId, state.clock())
        .map((id, day) => MapEntry(id, context.l10n.stopServedFrom(formatFollowDate(day, context.lang))));
  }

  bool _linksRoute(AppState state, BusRoute route) => widget.linkRoute && canOpenRoute(state.catalog, route.id);

  /// The route at this stop (#102): a live trip's route with that trip,
  /// else the route with this stop marked.
  void _openRoute(AppState state, BusRoute route, String? stopId) {
    if (_isLive) {
      // The trip's own pattern: a return trip is not the first one.
      final trip = state.liveTrip(_tripInstanceId!);
      openRoute(context, route.id, patternId: trip?.patternId, tripInstanceId: _tripInstanceId);
      return;
    }
    final at = stopId == null
        ? null
        : [
            ...state.catalog.positionsServed(stopId, state.clock(), instances: state.instances),
            // A follow of a stop the new timetable leaves out.
            ...state.catalog.positionsNow(stopId, state.clock()),
          ].where((p) => p.route.id == route.id).firstOrNull;
    openRoute(context, route.id, patternId: at?.pattern.id, highlightSequence: at?.sequence);
  }

  Subscription? _find(AppState state) {
    final catalog = state.catalog;
    if (widget.another) return null;
    if (widget.subscription case Subscription(id: final id?)) {
      // The latest copy (it may have changed since home was built).
      for (final f in catalog.subscriptions) {
        if (f.id == id) return f;
      }
      return widget.subscription;
    }
    if (_isLive) {
      // A team follow of this stop comes first: it covers this trip too.
      final stop = state.liveTrip(_tripInstanceId!)?.plannedStopAt(_stopSequence!);
      return (stop == null ? null : catalog.teamFollowAt(stop.stopId, _teams)) ??
          catalog.liveSubscriptionFor(_tripInstanceId!, _stopSequence!);
    }
    // Not a one-time follow whose day is over: that starts afresh.
    final now = state.clock();
    return catalog
        .followsAt(_stopId!, routeId: widget.routeId)
        .where((f) => !followIsOver(catalog, f, now))
        .firstOrNull;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    final state = AppScope.read(context);
    final catalog = state.catalog;
    if (_fromTeamFollow) {
      _teams = [widget.subscription!.audienceId!];
    } else if (_isLive) {
      final mine = catalog.memberAudienceIds;
      _teams = [
        for (final a in state.liveTrip(_tripInstanceId!)?.audienceIds ?? const <String>[])
          if (mine.contains(a)) a,
      ];
    }
    _existing = _find(state);
    // The team by default: what a parent wants for their child's team.
    _team = (_existing?.isTeam ?? false) ? _existing!.audienceId : (_existing == null ? _teams.firstOrNull : null);
    final stopId = _stopId;
    final routesHere = stopId == null ? const <BusRoute>[] : _routesAt(state, stopId);
    // The timetable edition of its line that is listed here (#233).
    String listed(String id) =>
        routesHere.where((r) => catalog.lineOf(r.id) == catalog.lineOf(id)).firstOrNull?.id ?? id;
    final given = widget.routeId ?? _existing?.routeIds.firstOrNull;
    bool isOver(BusRoute? r) =>
        r?.lastDay != null &&
        editionIsOver(r!.lastDay!, serviceDay(locationOf(catalog.operator(r.operatorId)), state.clock()));
    _cameFrom = isOver(catalog.route(widget.routeId ?? '')) ? null : widget.routeId;
    final followed = {for (final id in _existing?.routeIds ?? const <String>[]) listed(id)};
    // One followed bus: its own edition, but the one listed when that is over.
    final tripRoute = _existing?.tripId == null ? null : catalog.routeOfTrip(_existing!.tripId!);
    final tripRouteIsOver = isOver(tripRoute);
    _routeId =
        (tripRouteIsOver
            ? listed(tripRoute!.id)
            : given == null || _existing?.tripId != null
            ? given
            : listed(given)) ??
        tripRoute?.id ??
        routesHere.firstOrNull?.id;
    _draft =
        _existing ??
        Subscription(
          operatorId: _target(state)?.operatorId ?? '',
          stopId: stopId,
          routeIds: [?_routeId],
          tripInstanceId: _isLive ? _tripInstanceId : null,
          stopSequence: _isLive ? _stopSequence : null,
        );
    final e = _existing;
    if (e != null && !e.isLive) {
      switch (e.scope) {
        case FollowScope.anyRoute:
          _buses = _Buses.anyBus;
        case FollowScope.trip:
          _buses = _Buses.oneBus;
          _tripId = e.tripId;
        case FollowScope.routes:
          if (followed.length == 1 && followed.first == _routeId) {
            _buses = _Buses.thisRoute;
          } else {
            _buses = _Buses.someRoutes;
          }
        case FollowScope.liveTrip || FollowScope.audience:
          break;
      }
      _someRoutes.addAll(followed);
      _days = e.schedule.days;
      if (e.schedule.days == FollowDays.weekdays) _weekdays = e.schedule.weekdays;
      _date = e.schedule.date;
      // Open the details when the follow is not the simple default.
      _expanded = _buses != _Buses.thisRoute || _days != FollowDays.serviceDays;
    }
    if (tripRouteIsOver && stopId != null) {
      _pick(catalog, departuresAt(catalog, stopId, routeIds: [tripRoute!.id]));
      _standIn(catalog);
    }
    if (_someRoutes.isEmpty && _routeId != null) _someRoutes.add(_routeId!);
    final muted = _draft.mutedUntil;
    if (muted != null && muted.isAfter(state.clock())) {
      _pause = _Pause.until;
      _pauseUntil = muted;
    }
  }

  Operator? get _operator {
    final state = AppScope.read(context);
    return state.catalog.operator(_target(state)?.operatorId ?? '');
  }

  tz.Location get _loc => locationOf(_operator);

  /// End of the service day of [day] in the operator's time zone.
  DateTime _endOf(DateTime day) => tz.TZDateTime(_loc, day.year, day.month, day.day).add(const Duration(days: 1));

  DateTime get _today => serviceDay(_loc, AppScope.read(context).clock());

  /// What still has to be chosen before saving, or null.
  String? _missing(List<BusRoute> routesHere) {
    final l = context.l10n;
    if (_isLive && !_isTeam) return null;
    if (_isTeam) {
      if (_days == FollowDays.weekdays && _weekdays == 0) return l.followPickWeekday;
      if (_days == FollowDays.once && _date == null) return l.followPickDate;
      return null;
    }
    if (_buses == _Buses.someRoutes && !_someRoutes.any((id) => routesHere.any((r) => r.id == id))) {
      return l.followPickRoute;
    }
    if (_buses == _Buses.oneBus) {
      if (_tripId == null) return l.followPickDeparture;
      // An alert for a bus that does not run (then) would never come.
      if (!_choice(AppScope.of(context).catalog).offers(_tripId)) return l.followPickDeparture;
    }
    if (_days == FollowDays.weekdays && _weekdays == 0) return l.followPickWeekday;
    if (_days == FollowDays.once && _date == null) return l.followPickDate;
    return null;
  }

  FollowSchedule get _schedule => switch (_days) {
    FollowDays.serviceDays => const FollowSchedule.serviceDays(),
    FollowDays.weekdays => FollowSchedule.weekdays(_weekdays),
    FollowDays.once => FollowSchedule.once(_date!),
  };

  /// A follow of [target]'s kind with the alert settings chosen here; the id
  /// of [_existing] when it follows the same thing.
  Subscription _fresh({String? stopId, String? tripInstanceId, int? stopSequence, String? audienceId}) {
    final s = Subscription(
      operatorId: _draft.operatorId,
      stopId: stopId,
      tripInstanceId: tripInstanceId,
      stopSequence: stopSequence,
      audienceId: audienceId,
      stopNameJson: _existing?.stopNameJson,
      schedule: audienceId == null ? const FollowSchedule.serviceDays() : _schedule,
      trigger: _draft.trigger,
      triggerValue: _draft.triggerValue,
      notifyPassed: _draft.notifyPassed,
      mutedUntil: _draft.mutedUntil,
    );
    final e = _existing;
    return e != null && e.sameTarget(s) ? s.copyWith(id: e.id) : s;
  }

  Subscription _build(List<BusRoute> routesHere) {
    var s = _draft;
    if (_isTeam) {
      final stopId = _fromTeamFollow
          ? widget.subscription!.stopId
          : AppScope.read(context).liveTrip(_tripInstanceId!)?.plannedStopAt(_stopSequence!)?.stopId;
      s = _fresh(stopId: stopId, audienceId: _team);
    } else if (_isLive) {
      s = _fresh(tripInstanceId: _tripInstanceId, stopSequence: _stopSequence);
    } else {
      final chosen = switch (_buses) {
        _Buses.thisRoute => [?_routeId],
        // In the stop's route order.
        _Buses.someRoutes => [
          for (final r in routesHere)
            if (_someRoutes.contains(r.id)) r.id,
        ],
        _Buses.anyBus || _Buses.oneBus => <String>[],
      };
      final state = AppScope.read(context);
      final catalog = state.catalog;
      final before = _existing?.routeIds ?? const <String>[];
      final covered = catalog.routesToFollow(chosen, _stopId!, state.clock());
      // The same lines as before, with every edition: the follow stays as it is.
      final same =
          before.toSet().containsAll(covered) &&
          setEquals({for (final id in before) catalog.lineOf(id)}, {for (final id in chosen) catalog.lineOf(id)});
      s = s.copyWith(
        routeIds: same ? before : covered,
        tripId: _buses == _Buses.oneBus ? _tripId : null,
        clearTrip: _buses != _Buses.oneBus,
        schedule: _schedule,
      );
    }
    final now = AppScope.read(context).clock();
    // A one-time follow has no pause; nor has the follow of one live trip.
    if (_isLive && !_isTeam) return s.copyWith(clearMute: true);
    if (_days == FollowDays.once) return s.copyWith(clearMute: true);
    return switch (_pause) {
      _Pause.off => s.copyWith(clearMute: true),
      _Pause.today => s.copyWith(mutedUntil: _endOf(serviceDay(_loc, now))),
      _Pause.until => _pauseUntil == null ? s.copyWith(clearMute: true) : s.copyWith(mutedUntil: _pauseUntil),
    };
  }

  Future<DateTime?> _askDate({DateTime? initial}) {
    final today = _today;
    final first = DateTime(today.year, today.month, today.day);
    // A date in the past (a one-time follow whose day is over) starts on
    // tomorrow.
    if (initial != null && DateTime(initial.year, initial.month, initial.day).isBefore(first)) initial = null;
    return showDatePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime(today.year + 1, today.month, today.day),
      initialDate: initial == null
          ? first.add(const Duration(days: 1))
          : DateTime(initial.year, initial.month, initial.day),
    );
  }

  Future<void> _pickPauseDate() async {
    final picked = await _askDate();
    if (picked != null) {
      setState(() {
        _pause = _Pause.until;
        // Paused through the end of the chosen day.
        _pauseUntil = _endOf(picked);
      });
    }
  }

  Future<void> _pickOnceDate() async {
    final picked = await _askDate(initial: _date);
    if (picked != null) {
      _setDays(FollowDays.once, date: dateOnly(picked));
    }
  }

  void _setDays(FollowDays days, {DateTime? date}) {
    final catalog = AppScope.read(context).catalog;
    final before = _stopId == null ? null : _choice(catalog).all;
    setState(() {
      if (before != null) _pick(catalog, before);
      _days = days;
      _date = date ?? _date;
      if (before != null) _standIn(catalog);
    });
  }

  /// Remembers [_tripId], one of [departures], as the bus the rider chose.
  void _pick(Catalog catalog, List<Departure> departures) {
    final bus = departures.where((d) => d.trip.id == _tripId).firstOrNull;
    if (bus == null) return;
    _picked ??= (bus: bus, weekdays: catalog.calendar(bus.trip.calendarId)?.weekdays);
  }

  /// The bus the rider chose or, where it is not offered (another timetable
  /// edition, not on the chosen day), the one at the same time on the same
  /// days (on that day), if it is the only one; else choose again.
  void _standIn(Catalog catalog) {
    final picked = _picked;
    if (picked == null) return;
    final now = _choice(catalog);
    if (now.offers(picked.bus.trip.id)) {
      _tripId = picked.bus.trip.id;
      return;
    }
    final same = now.offered.where((d) {
      if (d.secondsAtStop != picked.bus.secondsAtStop) return false;
      return _onlyDay != null || catalog.calendar(d.trip.calendarId)?.weekdays == picked.weekdays;
    }).toList();
    _tripId = same.length == 1 ? same.single.trip.id : null;
  }

  /// The one date the follow is for, if one is chosen.
  DateTime? get _onlyDay => _days == FollowDays.once ? _date : null;

  ({Catalog catalog, String? route, DateTime? day, DateTime today})? _choiceOf;
  DepartureChoice? _lastChoice;

  /// The departures of the route the rider came from (all routes when there
  /// is none); kept until something it depends on changes.
  DepartureChoice _choice(Catalog catalog) {
    final key = (catalog: catalog, route: _departuresOf(catalog), day: _onlyDay, today: dateOnly(_today));
    if (_lastChoice case final last? when _choiceOf == key) return last;
    _choiceOf = key;
    return _lastChoice = DepartureChoice(
      catalog,
      departuresAt(catalog, _stopId!, routeIds: [?key.route]),
      today: key.today,
      day: key.day,
    );
  }

  /// The route whose departures are offered: the one the rider came from;
  /// for one day, the timetable edition of that day.
  String? _departuresOf(Catalog catalog) {
    final id = _cameFrom ?? _routeId;
    final day = _onlyDay;
    if (id == null || day == null) return id;
    return catalog
            .route(id)
            ?.editions
            .where((e) => !day.isBefore(e.first) && !day.isAfter(e.last) && catalog.route(e.routeId) != null)
            .firstOrNull
            ?.routeId ??
        id;
  }

  Future<void> _save(List<BusRoute> routesHere) async {
    setState(() => _busy = true);
    final state = AppScope.read(context);
    final l = context.l10n;
    try {
      // [previous]: switching between this trip and the team replaces the
      // follow (new one first).
      final isNew = await state.follows.save(_build(routesHere), previous: _existing);
      if (!mounted) return;
      if (isNew) await offerPush(context, state);
      if (!mounted) return;
      final waiting = state.follows.waiting;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch ((isNew, waiting)) {
            (true, false) => l.followSaved,
            (false, false) => l.alertSaved(state.alertsWord),
            (true, true) => l.followWaitingNew(state.alertsWord),
            (false, true) => l.followWaitingChange,
          }),
        ),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _unfollow() async {
    setState(() => _busy = true);
    try {
      final follows = AppScope.read(context).follows;
      await follows.unfollow(_existing!);
      if (!mounted) return;
      if (follows.waiting) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.followStoppedWaiting(AppScope.read(context).alertsWord))));
      }
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => _busy = false);
      }
    }
  }

  void _addAnother() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => AlertSettingsScreen(stopId: _stopId, routeId: _routeId, another: true, linkRoute: widget.linkRoute),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final state = AppScope.of(context);
    final target = _target(state);
    final stopName = target?.stopName ?? '';
    final theme = Theme.of(context);
    final choices = _draft.trigger == AlertTrigger.minutes ? _minuteChoices : _stopChoices;
    final until = _pauseUntil;
    final routesHere = target?.routes ?? const <BusRoute>[];
    final missing = target == null ? null : _missing(routesHere);
    final servedFrom = _servedFrom(state);

    return Scaffold(
      appBar: AppBar(title: Text(stopName)),
      // Always in reach: following stays one tap, however long the options.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8) +
              EdgeInsets.symmetric(horizontal: pageMargin(MediaQuery.sizeOf(context).width)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (missing != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(missing, key: const Key('follow-missing'), style: theme.textTheme.bodyMedium),
                ),
              FilledButton(
                key: const Key('save-alert'),
                onPressed: _busy || target == null || missing != null ? null : () => _save(routesHere),
                child: Text(_existing == null ? l.followStop : l.save),
              ),
            ],
          ),
        ),
      ),
      body: PageListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          // As it is now, not as it was when the screen opened.
          if (state.catalog.subscriptions.where((s) => s.id == _existing?.id).firstOrNull
              case Subscription(livePausedAt: _?, :final operatorId))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: FollowPausedNote(operator: state.catalog.operator(operatorId)),
            ),
          if (target == null)
            ListTile(leading: const Icon(Icons.info_outline), title: Text(_isLive ? l.liveTripGone : l.routeGone))
          else if (target.route case final route?)
            ListTile(
              key: const Key('alert-route'),
              // The name once (rider-app#86), and whole: riders check here
              // which route it is (rider-app#235).
              leading: badgeSaysName(route, context.lang) ? null : BadgeBeside(child: RouteBadge(route: route)),
              title: badgeSaysName(route, context.lang) ? _wholeName(route) : Text(route.name.resolve(context.lang)),
              subtitle: target.subtitle.isNotEmpty
                  ? Text(target.subtitle)
                  : switch (servedFrom[route.id]) {
                      null => null,
                      final text => Text(text, key: const Key('served-from')),
                    },
              trailing: _linksRoute(state, route)
                  // Decorative: the tile already says the route.
                  ? const ExcludeSemantics(child: Icon(Icons.chevron_right))
                  : null,
              onTap: _linksRoute(state, route) ? () => _openRoute(state, route, target.stopId) : null,
            )
          else
            ListTile(
              leading: Icon(_fromTeamFollow ? Icons.groups_outlined : Icons.directions_bus_outlined),
              title: Text(target.subtitle),
            ),
          // Only this stop, where the server returns its location; else a
          // short note why there is no map.
          if (target?.stopId != null) StopMiniMap(stopId: target!.stopId!, followed: _existing != null),
          const Divider(),
          if (_isLive && _teams.isNotEmpty && target != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(l.followWhichTrips, style: theme.textTheme.titleSmall),
            ),
            RadioGroup<String>(
              groupValue: _team ?? '',
              onChanged: (v) => setState(() => _team = v == null || v.isEmpty ? null : v),
              child: Column(
                children: [
                  for (final a in _teams)
                    RadioListTile(
                      key: Key('trips-team-$a'),
                      value: a,
                      title: Text(l.followTeamTrips(teamName(a, state.catalog, context.lang))),
                    ),
                  RadioListTile(key: const Key('trips-this'), value: '', title: Text(l.followThisTripOnly)),
                ],
              ),
            ),
            const Divider(),
          ],
          if (_isTeam)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                l.followTeamNote(teamName(_team, state.catalog, context.lang), state.alertsWord),
                key: const Key('team-note'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
          if (state.offersAlerts) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(l.alertWhen, style: theme.textTheme.titleSmall),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<AlertTrigger>(
                segments: [
                  ButtonSegment(value: AlertTrigger.minutes, label: Text(l.alertByMinutes)),
                  ButtonSegment(value: AlertTrigger.stops, label: Text(l.alertByStops)),
                ],
                selected: {_draft.trigger},
                onSelectionChanged: (s) => setState(() {
                  final t = s.first;
                  _draft = _draft.copyWith(trigger: t, triggerValue: t == AlertTrigger.minutes ? 5 : 1);
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final v in choices)
                    ChoiceChip(
                      label: Text(_draft.trigger == AlertTrigger.minutes ? l.alertMinutesAway(v) : l.alertStopsAway(v)),
                      selected: _draft.triggerValue == v,
                      onSelected: (_) => setState(() => _draft = _draft.copyWith(triggerValue: v)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              title: Text(l.alertNotifyPassed),
              value: _draft.notifyPassed,
              onChanged: (v) => setState(() => _draft = _draft.copyWith(notifyPassed: v)),
            ),
            const Divider(),
          ],
          ...[
            if (target != null && !_isLive && !_isTeam) _details(target.route, routesHere, servedFrom),
            if (target != null && _isTeam) ...[..._daysChoice(), const Divider()],
            if (state.offersAlerts && (!_isLive || _isTeam) && _days != FollowDays.once) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(l.alertPause, style: theme.textTheme.titleSmall),
              ),
              RadioGroup<_Pause>(
                groupValue: _pause,
                onChanged: (v) {
                  if (v == _Pause.until) {
                    _pickPauseDate();
                  } else if (v != null) {
                    setState(() => _pause = v);
                  }
                },
                child: Column(
                  children: [
                    RadioListTile(value: _Pause.off, title: Text(l.alertPauseOff)),
                    RadioListTile(value: _Pause.today, title: Text(l.alertPauseToday)),
                    RadioListTile(
                      value: _Pause.until,
                      title: Text(
                        until == null
                            ? l.alertPauseUntilDate
                            : l.alertPausedThrough(formatPausedThrough(until, _operator, context.lang)),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),
            ],
          ],
          if (state.offersAlerts && !state.push.available)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(l.pushNotReady, style: theme.textTheme.bodySmall),
            ),
          if (_existing != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OutlinedButton(onPressed: _busy ? null : _unfollow, child: Text(l.unfollow)),
            ),
          if (_existing != null && !_isLive && !_isTeam && target != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: TextButton.icon(
                key: const Key('follow-another'),
                onPressed: _busy ? null : _addAnother,
                icon: Icon(state.offersAlerts ? Icons.add_alert_outlined : Icons.add),
                label: Text(l.followAddAnother(state.alertsWord)),
              ),
            ),
        ],
      ),
    );
  }

  /// 「詳しく設定」: which buses and which days, folded by default.
  Widget _details(BusRoute? route, List<BusRoute> routesHere, Map<String, String> servedFrom) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final lang = context.lang;
    final catalog = AppScope.of(context).catalog;
    final choice = _choice(catalog);
    final departures = choice.all;
    final severalRoutes = routesHere.length > 1;
    // Several buses at the same time: say which is which.
    final notes = _expanded && _buses == _Buses.oneBus ? choice.notes(context) : const <String, String>{};
    Widget title(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(text, style: theme.textTheme.titleSmall),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: const Key('follow-more'),
          title: Text(l.followMore),
          // Closed: what is set now, in one line.
          subtitle: _expanded
              ? null
              : Text(
                  [
                    _busesShort(route, routesHere, departures),
                    _daysShort(),
                  ].where((p) => p.isNotEmpty).join(l.followSumSep),
                ),
          trailing: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
          onTap: () => setState(() => _expanded = !_expanded),
        ),
        if (_expanded) ...[
          title(l.followWhichBuses),
          RadioGroup<_Buses>(
            groupValue: _buses,
            onChanged: (v) => setState(() {
              if (v == null) return;
              _buses = v;
              if (v == _Buses.oneBus && _tripId == null) {
                _tripId = _nextDeparture(choice);
              }
            }),
            child: Column(
              children: [
                if (route != null)
                  RadioListTile(
                    key: const Key('buses-route'),
                    value: _Buses.thisRoute,
                    title: Text(l.followBusesRoute(route.name.resolve(lang))),
                  ),
                if (severalRoutes)
                  RadioListTile(
                    key: const Key('buses-some'),
                    value: _Buses.someRoutes,
                    title: Text(l.followBusesSeveral),
                  ),
                if (severalRoutes && _buses == _Buses.someRoutes)
                  for (final r in routesHere)
                    CheckboxListTile(
                      key: Key('route-${r.id}'),
                      contentPadding: const EdgeInsets.only(left: 56, right: 16),
                      value: _someRoutes.contains(r.id),
                      // The badge above the name: beside it and the box,
                      // little room is left on a small phone.
                      title: _wholeName(r),
                      subtitle: switch ([
                        if (!badgeSaysName(r, lang)) r.name.resolve(lang),
                        ?servedFrom[r.id],
                      ]) {
                        [] => null,
                        final lines => Text(lines.join('\n')),
                      },
                      onChanged: (v) => setState(() => v == true ? _someRoutes.add(r.id) : _someRoutes.remove(r.id)),
                    ),
                RadioListTile(key: const Key('buses-any'), value: _Buses.anyBus, title: Text(l.followBusesAny)),
                if (choice.offered.isNotEmpty || _buses == _Buses.oneBus || (_onlyDay != null && departures.isNotEmpty))
                  RadioListTile(
                    key: const Key('buses-one'),
                    value: _Buses.oneBus,
                    title: Text(l.followBusesOne),
                    subtitle: _buses == _Buses.oneBus && !choice.offers(_tripId)
                        ? Text(
                            choice.offered.isEmpty && _onlyDay != null
                                ? (choice.endsBeforeDay ? l.followNoTimetableYet : l.followNoBusThatDay)
                                // The followed bus is no longer on the timetable, or that is over.
                                : _tripId != null && (_onlyDay == null || !departures.any((d) => d.trip.id == _tripId))
                                ? l.followTripGone
                                : l.followPickDeparture,
                          )
                        : null,
                  ),
                if (_buses == _Buses.oneBus)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(56, 0, 16, 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final d in choice.offered)
                          ChoiceChip(
                            key: Key('departure-${d.trip.id}'),
                            label: Text(
                              [
                                formatSeconds(d.secondsAtStop),
                                if (_routeId == null && severalRoutes) d.route.shortName ?? d.route.name.resolve(lang),
                                ?notes[d.trip.id],
                              ].where((p) => p.isNotEmpty).join(' '),
                            ),
                            selected: _tripId == d.trip.id,
                            onSelected: (_) => setState(() {
                              _tripId = d.trip.id;
                              _picked = null;
                            }),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          ..._daysChoice(),
        ],
        const Divider(),
      ],
    );
  }

  /// Which days: every day the bus runs, some weekdays, or once.
  List<Widget> _daysChoice() {
    final l = context.l10n;
    final theme = Theme.of(context);
    final lang = context.lang;
    final names = l.weekdayNames.split(',');
    Widget title(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    return [
      title(l.followWhichDays),
      RadioGroup<FollowDays>(
        groupValue: _days,
        onChanged: (v) {
          if (v == FollowDays.once) {
            _pickOnceDate();
          } else if (v != null) {
            _setDays(v);
          }
        },
        child: Column(
          children: [
            RadioListTile(
              key: const Key('days-service'),
              value: FollowDays.serviceDays,
              title: Text(l.followDaysService),
            ),
            RadioListTile(
              key: const Key('days-weekdays'),
              value: FollowDays.weekdays,
              title: Text(l.followDaysWeekdays),
            ),
            if (_days == FollowDays.weekdays)
              Padding(
                padding: const EdgeInsets.fromLTRB(56, 0, 16, 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < 7; i++)
                      FilterChip(
                        key: Key('weekday-$i'),
                        label: Text(names[i]),
                        selected: _weekdays & (1 << i) != 0,
                        onSelected: (on) =>
                            setState(() => _weekdays = on ? _weekdays | (1 << i) : _weekdays & ~(1 << i)),
                      ),
                  ],
                ),
              ),
            RadioListTile(
              key: const Key('days-once'),
              value: FollowDays.once,
              title: Text(
                _days == FollowDays.once && _date != null
                    ? l.followDaysOnceOn(formatFollowDate(_date!, lang))
                    : l.followDaysOnce,
              ),
              // Change the date of a one-time follow.
              secondary: _days == FollowDays.once
                  ? IconButton(
                      tooltip: l.followPickDate,
                      icon: const Icon(Icons.edit_calendar_outlined),
                      onPressed: _pickOnceDate,
                    )
                  : null,
            ),
          ],
        ),
      ),
    ];
  }

  String? _nextDeparture(DepartureChoice choice) {
    final now = tz.TZDateTime.from(AppScope.read(context).clock(), _loc);
    return choice.first(now.hour * 3600 + now.minute * 60);
  }

  String _busesShort(BusRoute? route, List<BusRoute> routesHere, List<Departure> departures) {
    final l = context.l10n;
    final lang = context.lang;
    return switch (_buses) {
      _Buses.thisRoute => route?.name.resolve(lang) ?? '',
      _Buses.someRoutes => [
        for (final r in routesHere)
          if (_someRoutes.contains(r.id)) r.name.resolve(lang),
      ].join(lang == 'ja' ? '、' : ', '),
      _Buses.anyBus => l.followSumAny,
      _Buses.oneBus => [
        for (final d in departures)
          if (d.trip.id == _tripId) l.followSumTrip(formatSeconds(d.secondsAtStop)),
      ].join(),
    };
  }

  String _daysShort() => switch (_days) {
    FollowDays.serviceDays => context.l10n.followSumDaily,
    FollowDays.weekdays => weekdaysText(context, _weekdays),
    FollowDays.once => _date == null ? '' : context.l10n.followSumOnce(formatFollowDate(_date!, context.lang)),
  };
}

/// After a first follow: say why before the system asks for notification
/// permission (concept: rider-app.md). Nothing when push is off in this
/// build or the rider already agreed.
Future<void> offerPush(BuildContext context, AppState state) async {
  if (!state.shouldOfferPush) return;
  final l = context.l10n;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.notifications_active_outlined),
      title: Text(l.pushAskTitle),
      content: Text(l.pushAskBody),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.notNow)),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.continueButton)),
      ],
    ),
  );
  if (ok == true) await state.enablePush();
}
