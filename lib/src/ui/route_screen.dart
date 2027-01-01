import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/api.dart';
import '../data/arrivals.dart';
import '../data/ewkb.dart';
import '../data/live_api.dart';
import '../data/models.dart';
import '../data/pattern_choices.dart';
import '../data/pattern_dates.dart';
import '../data/route_progress.dart';
import '../state/app_state.dart';
import '../state/later_trips.dart';
import 'alert_settings_screen.dart';
import 'find/find_widgets.dart' show showTimetableNote;
import 'follow_text.dart' show formatFollowDate;
import 'home_screen.dart';
import 'page_width.dart';
import 'pattern_picker.dart';
import 'publisher_notices.dart';
import 'route_map.dart';
import 'route_trips.dart';
import 'stop_timeline.dart';
import 'stop_card.dart' show StopCard, minutesUntil;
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

/// How long the last trip of the day stays shown as 「運行終了」 after it
/// reached its last stop, before the line switches to the next trip.
const finishedShownFor = Duration(minutes: 30);

/// 「明日」, a weekday (「月曜」 / "Mon") within a week, else the date, for a
/// trip at [t] on a later day than [now] (operator's time zone).
String dayLabel(BuildContext context, DateTime t, DateTime now, Operator? op) {
  final loc = locationOf(op);
  final day = serviceDay(loc, t);
  final today = serviceDay(loc, now);
  final days = day.difference(today).inDays;
  final lang = context.lang;
  if (days == 1) return context.l10n.dayTomorrow;
  final local = tz.TZDateTime.from(t, loc);
  if (days < 7) return lang == 'ja' ? '${DateFormat.E('ja').format(local)}曜' : DateFormat.E(lang).format(local);
  return DateFormat.MMMd(lang).format(local);
}

/// The key of a visit's trip on the route screen: a timetable trip on its
/// service date (a trip after midnight of the day before can be on the list
/// with today's run of it), else the instance.
String? tripKeyOf(Visit v) => switch (v) {
  Visit(:final trip?, :final serviceDay?) => '${trip.id}@${formatDate(serviceDay)}',
  _ => v.trip?.id ?? v.instance?.id,
};

/// The trip of [key] ([tripKeyOf]) if its service day is after today's: the
/// route screen shows it besides today's trips (rider-app#238).
LaterTrip? laterTripOf(String? key, Operator? op, DateTime now) {
  final at = key?.lastIndexOf('@') ?? -1;
  if (key == null || at < 0) return null;
  final date = DateTime.tryParse(key.substring(at + 1));
  if (date == null) return null;
  final day = DateTime.utc(date.year, date.month, date.day);
  return day.isAfter(serviceDay(locationOf(op), now)) ? (tripId: key.substring(0, at), day: day) : null;
}

class RouteScreen extends StatefulWidget {
  const RouteScreen({
    super.key,
    required this.routeId,
    this.patternId,
    this.highlightSequence,
    this.tripInstanceId,
    this.tripKey,
    this.tripId,
    this.showStopFirst = false,
  });

  final String routeId;
  final String? patternId;
  final int? highlightSequence;

  /// The trip to show first (from a notification), if it is one of today's.
  final String? tripInstanceId;

  /// The trip to show first, as [tripKeyOf] of one of its visits (a
  /// timetable trip from a stop card, #102): one of today's, or a bus of a
  /// later day the rider came from (#238).
  final String? tripKey;

  /// The timetable trip to show first when its day is not known (an imported
  /// route's alert): its run that is on or comes next today.
  final String? tripId;

  /// Opened from a stop's QR code: the next bus at [highlightSequence]
  /// comes first, above the map and the list.
  final bool showStopFirst;

  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> with Polling {
  String? _patternId;

  /// The route's patterns as choices, worked out again only for new data or
  /// another language: the page builds often, and a route can have dozens.
  (Catalog, String, String, List<PatternChoice>)? _choices;

  /// The pattern and the stop number the page was opened at; when the
  /// timetable changed since, the same stop in [choice].
  ({String? opened, int? openedSeq}) _openedAt(Catalog catalog, List<PatternChoice> choices, PatternChoice choice) {
    final id = widget.patternId;
    final seq = widget.highlightSequence;
    if (id == null || seq == null || choices.any((c) => c.has(id))) return (opened: id, openedSeq: seq);
    final old = catalog.pattern(id)?.$2;
    if (old == null) return (opened: id, openedSeq: seq);
    final stopId = old.stopAt(seq)?.stopId;
    for (final p in choice.patterns) {
      final stop = p.stops.where((s) => s.stopId == stopId).firstOrNull;
      if (stop != null) return (opened: p.id, openedSeq: stop.sequence);
    }
    return (opened: id, openedSeq: null);
  }

  /// The ways the route runs on [day]: of its timetable then, and of the one
  /// before while its last night bus is on its way (rider-app#249).
  List<PatternChoice> _choicesOf(Catalog catalog, BusRoute route, String lang, DateTime day, DateTime now, {bool later = false}) {
    final all = route.patterns;
    final today = patternsOn(all, day);
    // Last night's first: a page opened for no way in particular stays with
    // the bus on the road.
    final night = <TripPattern>[], opened = <TripPattern>[];
    for (final p in all) {
      if (today.contains(p)) continue;
      // Opened for a stop that only the next timetable has.
      if (p.id == widget.patternId && widget.highlightSequence != null && p.startsAfter(day)) {
        opened.add(p);
      } else if (!later &&
          p.validUntil == day &&
              stillOnTheWay(
                catalog: catalog,
                route: route,
                pattern: p,
                instances: AppScope.read(context).instances,
                now: now,
              )) {
        night.add(p);
      }
    }
    final shown = [...night, ...today, ...opened];
    final ids = [for (final p in shown) p.id].join(' ');
    if (_choices case (final c, final l, final i, final choices) when identical(c, catalog) && l == lang && i == ids) {
      return choices;
    }
    final choices = patternChoices(shown, lang);
    _choices = (catalog, lang, ids, choices);
    return choices;
  }

  /// The chosen trip of the day (trip id or, for live trips, instance id).
  String? _tripKey;

  /// The engine's stream of this route while the screen is open.
  late final LiveWatch _watch;

  @override
  void initState() {
    super.initState();
    _patternId = widget.patternId;
    // An imported route whose publisher has no live data: nothing to stream.
    final state = AppScope.read(context);
    final operatorId = state.catalog.route(widget.routeId)?.operatorId;
    final publisher = operatorId != null && (state.catalog.operator(operatorId)?.publisherRealtime ?? false);
    _watch = isImportedId(widget.routeId) && !publisher
        ? LiveWatch.none()
        : state.watch(LiveTarget.route(widget.routeId));
  }

  @override
  void coveredChanged(bool covered) => _watch.covered(covered);

  @override
  void dispose() {
    _watch.cancel();
    _laterTrips.close();
    super.dispose();
  }

  /// The bus of a later day may be cancelled already.
  late final _laterTrips = LaterTrips(() => setState(() {}));

  static String? _keyOf(Visit v) => tripKeyOf(v);

  /// Leaves on a later date though its service day is today (after 24:00),
  /// and not in the coming night: seen in the small hours, the time alone
  /// would read as this night's.
  static bool _nextNight(DateTime leaves, DateTime now, Operator? op) {
    final loc = locationOf(op);
    return serviceDay(loc, leaves).isAfter(serviceDay(loc, now)) && leaves.difference(now) > const Duration(hours: 18);
  }

  static bool _isLater(Visit v, LaterTrip? later) => later != null && v.serviceDay == later.day;

  /// The map fills the screen (until closed or back); not remembered.
  bool _fullscreen = false;

  /// Follow mode, one switch for the map and the list (null: the default,
  /// on without a visible map, so arrival-only riders get the compact
  /// list; off with a map until the rider turns it on).
  bool? _follow;

  /// The map shows a bus (live or estimated) and with it its follow
  /// control; else the list has its own switch.
  bool _mapShowsBus = false;

  /// Stops the rider opened in the compact list (indices); they stay shown
  /// while the bus moves on.
  final Set<int> _expandedGaps = {};

  void _setFollow(bool on) => setState(() {
    _follow = on;
    _expandedGaps.clear();
  });

  /// The 時刻表 note is shown by itself once, the first time a
  /// timetable-only trip is on screen (D5).
  bool _noteAsked = false;

  void _maybeShowTimetableNote(AppState state) {
    if (_noteAsked || state.store.timetableNoteSeen) return;
    _noteAsked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await state.store.setTimetableNoteSeen();
      if (mounted) await showTimetableNote(context);
    });
  }

  /// Keeps the map (and its loaded style) when it moves between the fixed
  /// and the full-screen place.
  final _mapKey = GlobalKey();

  Future<void> _setMapHidden(AppState state, bool hidden) async {
    setState(() {
      _fullscreen = false;
      // The default follow mode depends on whether the map is visible.
      _expandedGaps.clear();
    });
    await state.store.setRouteMapHidden(hidden);
    if (mounted) setState(() {});
  }

  /// Today's trips, finished and cancelled ones too, to show another one.
  Future<void> _pickTrip(BuildContext context, List<TripEntry> trips, String? selectedKey, DateTime now) async {
    final picked = await showTripsSheet(context, trips: trips, selectedKey: selectedKey, now: now);
    if (picked != null && mounted) {
      setState(() {
        _tripKey = picked;
        _expandedGaps.clear();
      });
    }
  }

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
    final now = state.clock();
    // The bus of a later day the page was opened for: that day's timetable.
    final later = laterTripOf(widget.tripKey, op, now);
    final day = later?.day ?? serviceDay(locationOf(op), now);
    final choices = _choicesOf(catalog, route, context.lang, day, now, later: later != null);
    if (choices.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(route.name.resolve(context.lang))),
        body: ListTile(leading: const Icon(Icons.event_busy), title: Text(l.arrivalNoBusToday)),
      );
    }
    // Of a timetable that is over by now: the same way in today's.
    final picked = choices.where((c) => c.has(_patternId)).firstOrNull;
    final before = picked != null || _patternId == null ? null : catalog.pattern(_patternId!)?.$2;
    // Where the page was opened for a stop: a way past it.
    final beforeStop = _patternId == widget.patternId && widget.highlightSequence != null
        ? before?.stopAt(widget.highlightSequence!)?.stopId
        : null;
    final choice =
        picked ??
        switch (before == null ? null : successorOf(before, [for (final c in choices) ...c.patterns], stopId: beforeStop)) {
          null => null,
          final p => choices.where((c) => c.has(p.id)).firstOrNull,
        } ??
        choices.first;
    final (:opened, :openedSeq) = _openedAt(catalog, choices, choice);
    // The patterns of a choice have the same stop numbers.
    final sequences = [for (final s in choice.patterns.first.stops) s.sequence];
    // Shown before its first day: says from when.
    final from = choice.patterns.every((p) => p.startsAfter(day)) ? choice.patterns.first.validFrom : null;

    // Trips of the day, from the visits at the first stop.
    // Imported runs of any day are in the instances already (server#47).
    final laterDay = isImportedId(route.id) ? null : later?.day;
    if (laterDay != null && (ModalRoute.of(context)?.isCurrent ?? true)) {
      unawaited(_laterTrips.look(state, route.id, laterDay));
    }
    final known = {for (final i in state.instances) i.id};
    final instances = [
      ...state.instances,
      for (final row in _laterTrips.rows)
        if (!known.contains(row['id'])) TripInstance(row),
    ];
    final tripVisits = sequences.isEmpty
        ? const <Visit>[]
        : visitsOfPatterns(
            catalog: catalog,
            route: route,
            patterns: choice.patterns,
            sequence: sequences.first,
            instances: instances,
            now: now,
            later: later,
          );
    // From a notification or a stop card (#102): that trip, while it is
    // one of today's.
    String? fromAlert;
    for (final v in tripVisits) {
      if ((widget.tripInstanceId != null && v.instance?.id == widget.tripInstanceId) ||
          (widget.tripKey != null && _keyOf(v) == widget.tripKey)) {
        fromAlert = _keyOf(v);
      }
    }
    if (widget.tripId case final id?) {
      fromAlert ??= tripVisits.where((v) => v.trip?.id == id).map(_keyOf).firstOrNull;
    }

    // Trips that are over: the bus is done at the last stop (or stands
    // there: it has arrived, even if the driver has not ended the trip).
    final doneKeys = sequences.isEmpty
        ? const <String?>{}
        : {
            for (final v in visitsOfPatterns(
              catalog: catalog,
              route: route,
              patterns: choice.patterns,
              sequence: sequences.last,
              instances: instances,
              now: now,
            ))
              if (v.kind == VisitKind.passed || v.kind == VisitKind.atStop || v.tripPhase == TripPhase.finished) _keyOf(v),
          };
    // The trip to show by default: the running one, else the next one that
    // is not cancelled, else the last one that is over, else the first.
    // Opened for a stop: first of all a bus that stops at that pole.
    final openedPole = openedSeq == null
        ? null
        : choice.patterns.where((p) => p.id == opened).firstOrNull?.stopAt(openedSeq)?.stopId;
    final toCome = tripVisits.where((v) => v.kind != VisitKind.cancelled && !doneKeys.contains(_keyOf(v)));
    Visit? runningOrNext(Iterable<Visit> visits) =>
        visits.where((v) => v.instance?.status == TripStatus.active).firstOrNull ?? visits.firstOrNull;
    var current = openedPole == null
        ? null
        : runningOrNext(toCome.where((v) => v.position?.pattern.stopAt(openedSeq!)?.stopId == openedPole));
    current ??= runningOrNext(toCome);
    current ??= tripVisits.where((v) => doneKeys.contains(_keyOf(v))).lastOrNull;
    current ??= tripVisits.firstOrNull;
    // A picked trip that is no longer today's (dropped, or after midnight)
    // falls back to the default, so the trip line never disappears.
    bool ofDay(String? key) => key != null && tripVisits.any((v) => _keyOf(v) == key);
    final selectedKey = ofDay(_tripKey)
        ? _tripKey
        : ofDay(fromAlert)
        ? fromAlert
        : (current == null ? null : _keyOf(current));
    // The shown trip's own pattern: its times, and the poles it stops at.
    final pattern =
        tripVisits.where((v) => _keyOf(v) == selectedKey).firstOrNull?.position?.pattern ??
        choice.patterns.firstWhere((p) => p.id == _patternId, orElse: () => choice.patterns.first);
    final stops = pattern.stops;
    final stopIds = [for (final s in stops) s.stopId];
    final loop = isLoopRoute(stopIds);
    // The map loads and frames itself anew for another pattern: the same one
    // for all trips along the same line and poles.
    final mapPattern = choice.patterns.firstWhere(
      (p) =>
          p.shapeId == pattern.shapeId &&
          p.direction == pattern.direction &&
          listEquals([for (final s in p.stops) s.stopId], stopIds),
    );
    // Each trip of the day: where it stands and its live or timetable mark
    // (rider-app#87, #88).
    // A live bus that has not sent a position for a while, or data that may
    // be old: no ライブ mark, the notes and "as of" say why.
    final liveFresh = state.liveFresh;
    TripEntry entryOf(Visit v) {
      // At the trip's first stop the trip starts with its departure (#78),
      // as in the status line.
      final start = v.time ?? v.leaves;
      final title = v.instance?.title.resolve(context.lang);
      final stale = (v.instance?.live?.stale ?? false) || v.instance?.offRouteSince != null;
      final state = v.kind == VisitKind.cancelled
          ? TripState.cancelled
          : doneKeys.contains(_keyOf(v))
          ? TripState.finished
          : v.tripPhase == TripPhase.onTheWay ||
                // Timetable only, its time has come: running by the
                // timetable (its badge says so).
                (v.instance == null && start != null && !start.isAfter(now))
          ? TripState.running
          : TripState.before;
      return (
        key: _keyOf(v)!,
        // An extra trip has no timetable time: its title, not "… trip".
        timed: v.scheduled != null,
        name: v.scheduled == null
            ? (title == null || title.isEmpty ? l.liveTrip : title)
            : _isLater(v, later) || _nextNight(v.leaves ?? v.scheduled!, now, op)
            ? '${dayLabel(context, v.leaves ?? v.scheduled!, now, op)} ${formatTime(v.leaves ?? v.scheduled!, op)}'
            : formatTime(v.leaves ?? v.scheduled!, op),
        start: start,
        state: state,
        live:
            liveFresh &&
            !stale &&
            (state == TripState.running && v.instance?.status == TripStatus.active ||
                // Its publisher tells the expected times before it leaves.
                state == TripState.before && (v.instance?.fromPublisher ?? false)),
        timetable: v.instance == null,
      );
    }

    final tripEntries = [
      for (final v in tripVisits)
        if (_keyOf(v) != null) entryOf(v),
    ];

    Visit? visitFor(int sequence) {
      for (final v in visitsAt(
        catalog: catalog,
        route: route,
        pattern: pattern,
        sequence: sequence,
        instances: instances,
        now: now,
        later: later,
      )) {
        if (_keyOf(v) == selectedKey) return v;
      }
      return null;
    }

    final lang = context.lang;
    final rows = <TimelineStop>[
      for (final s in stops)
        if (catalog.followsAt(s.stopId, routeId: route.id).where((f) => !followIsOver(catalog, f, now)).toList()
            case final follows)
          (
            name: s.stopName.resolve(lang),
            visit: visitFor(s.sequence),
            followed: follows.isNotEmpty,
            // Every alert for this stop is paused: the paused bell.
            paused: follows.isNotEmpty && follows.every((f) => f.isMuted(now)),
          ),
    ];
    final visits = [for (final r in rows) r.visit];
    final nextIndex = nextStopIndex(visits);
    final selectedVisit = rows.isEmpty ? null : rows.first.visit;
    // Nothing left today (all over or cancelled, or no service): the next
    // trip on a later day, from the timetable. The last finished one stays
    // for a short while after it ended, as 「運行終了」.
    final nothingLeft = tripVisits.every((v) => doneKeys.contains(_keyOf(v)) || v.kind == VisitKind.cancelled);
    final nextDay = nothingLeft && _tripKey == null && fromAlert == null
        ? nextTripAfterToday(
            catalog: catalog,
            route: route,
            // On its last day the next bus is one of the next timetable.
            patterns: [...choice.patterns, ...patternsAfter(route.patterns, choice.patterns, day)],
            now: now,
          )
        : null;
    final lastVisit = tripVisits.isEmpty ? null : visitFor(stops.last.sequence);
    final lastEnd = lastVisit?.time ?? lastVisit?.scheduled;
    final justEnded = selectedVisit != null &&
        doneKeys.contains(_keyOf(selectedVisit)) &&
        lastEnd != null &&
        now.difference(lastEnd) < finishedShownFor;
    final String? nextDayText = nextDay == null || justEnded
        ? null
        : l.tripNextOn(dayLabel(context, nextDay, now, op), formatTime(nextDay, op));
    final instance = selectedVisit?.instance;
    // The trip as a whole: a single stop without a live time does not count.
    final timetableOnly = selectedVisit != null && instance == null;
    // Its bus is on the map also when its publisher tells only where it is.
    final tracked = selectedVisit?.tracked;
    final onMap = tracked != null &&
            tracked.status == TripStatus.active &&
            (!tracked.positionOnly || liveVehicle(tracked) != null)
        ? tracked
        : null;
    // Not on data that may only be missing (offline, or the server did not
    // answer): a live operator's trips must not be explained as timetable.
    if (timetableOnly && !_isLater(selectedVisit, later) && onMap == null && !state.offline && !state.serverError) _maybeShowTimetableNote(state);
    final active = instance?.status == TripStatus.active;
    // No guess in the list next to the real bus on the map.
    final travelled = timetableOnly && onMap != null ? -1.0 : travelledPosition(rows, now);
    // A timetable-only trip: where its bus should be by the timetable
    // (rider-app#80), on the map and in the list, hollow and dashed (also
    // once it is over: nothing is known to be travelled).
    final estimate = timetableOnly;
    // A bus on its way, live or by the timetable: follow mode applies.
    final running = active || (timetableOnly && busProgress(visits, now) != null);
    final busStale = (instance?.live?.stale ?? false) || instance?.offRouteSince != null;
    final labels = active
        ? mapBusLabels(
            followed: [for (final r in rows) if (r.followed) r.visit],
            next: nextIndex < 0 ? null : rows[nextIndex].visit,
            now: now,
          )
        : (eta: null, delay: null);
    final showMap = catalog.canSeeMap(route) && state.maps.url.isNotEmpty;
    final mapHidden = state.store.routeMapHidden;
    final fullscreen = showMap && !mapHidden && _fullscreen;
    final scheme = Theme.of(context).colorScheme;
    final lineColor = routeColors(route.color, route.textColor, scheme).background;
    final mapVisible = showMap && !mapHidden;
    final follow = _follow ?? !mapVisible;
    // Compact only while the bus is on its way and has stops ahead.
    final compact = follow && running && nextIndex >= 0;
    final listRows = compact
        ? compactStops(
            count: rows.length,
            travelled: travelled,
            next: nextIndex,
            // And the stop the page was opened for, which is marked.
            followed: {
              for (var i = 0; i < rows.length; i++)
                if (rows[i].followed || stops[i].sequence == openedSeq) i,
            },
            revealed: _expandedGaps,
          )
        : [for (var i = 0; i < rows.length; i++) (stop: i, from: i, to: i)];

    final map = RouteMap(
      key: _mapKey,
      route: route,
      pattern: mapPattern,
      // Fresh data: a map without geometry tries again (a map permission
      // given meanwhile shows without a restart, #17).
      dataVersion: state.fetchedAt,
      tripInstanceId: onMap?.id,
      // From the engine when its live state is there; else the map polls
      // Supabase (fallback).
      engineLive: tracked?.live != null,
      vehicle: liveVehicle(tracked),
      vehicleMaxAge: tracked?.fromPublisher ?? false ? stalePublisherVehicleAfter : staleVehicleAfter,
      // Keep the last position as "no signal" only at map level.
      stale: (instance?.live?.stale ?? false) && (instance?.live?.mapAccess ?? false),
      etaMinutes: labels.eta,
      delayMinutes: labels.delay,
      followedSequences: {
        for (var i = 0; i < rows.length; i++)
          if (rows[i].followed) stops[i].sequence,
      },
      // Passed stops muted on the map, as in the list (#101): live, or gone
      // by the timetable.
      passedSequences: {
        for (var i = 0; i < rows.length; i++)
          if (rows[i].visit?.kind == VisitKind.passed) stops[i].sequence,
      },
      travelled: travelled,
      estimate: estimate,
      follow: follow,
      onFollowChanged: _setFollow,
      onBusShown: (shown) {
        if (mounted && shown != _mapShowsBus) setState(() => _mapShowsBus = shown);
      },
      // About to reach a stop the rider follows.
      arriving: active && rows.any((r) => r.visit?.event?.state == StopState.approaching && r.followed),
    );
    final mapControls = Positioned(
      top: 8,
      right: 8,
      child: Column(
        children: [
          IconButton.filledTonal(
            key: const Key('map-fullscreen'),
            tooltip: fullscreen ? l.mapExitFullscreen : l.mapFullscreen,
            icon: Icon(fullscreen ? Icons.fullscreen_exit : Icons.fullscreen),
            onPressed: () => setState(() => _fullscreen = !fullscreen),
          ),
          if (!fullscreen)
            IconButton.filledTonal(
              key: const Key('map-hide'),
              tooltip: l.mapHide,
              icon: const Icon(Icons.expand_less),
              onPressed: () => _setMapHidden(state, true),
            ),
        ],
      ),
    );
    Widget? mapArea;
    if (showMap && mapHidden) {
      // Folded away: a slim bar to bring it back.
      mapArea = Material(
        color: scheme.surfaceContainerLow,
        child: InkWell(
          key: const Key('map-show'),
          onTap: () => _setMapHidden(state, false),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                SizedBox(width: 16 + pageMargin(MediaQuery.sizeOf(context).width)),
                Icon(Icons.map_outlined, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text(l.mapShow, style: Theme.of(context).textTheme.titleSmall)),
                const Icon(Icons.expand_more),
                SizedBox(width: 16 + pageMargin(MediaQuery.sizeOf(context).width)),
              ],
            ),
          ),
        ),
      );
    }
    final mapStack = Stack(children: [Positioned.fill(child: map), mapControls]);

    // From a stop's QR code: that stop's next bus, as on home.
    final linkSeq = widget.showStopFirst ? openedSeq : null;
    final linkStop = linkSeq == null
        ? null
        : choice.patterns.where((p) => p.id == opened).firstOrNull?.stopAt(linkSeq);
    void openAlerts() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AlertSettingsScreen(stopId: linkStop!.stopId, routeId: route.id, linkRoute: false),
      ),
    );
    final stopFirst = linkStop == null
        ? null
        : StopCard(
            key: const Key('link-stop'),
            subscription:
                catalog.followsAt(linkStop.stopId, routeId: route.id).where((f) => !followIsOver(catalog, f, now)).firstOrNull ??
                Subscription(operatorId: route.operatorId, stopId: linkStop.stopId, routeIds: [route.id]),
            operatorId: route.operatorId,
            route: null,
            stopName: linkStop.stopName.resolve(context.lang),
            next: nextArrivalOfPatterns(
              catalog: catalog,
              route: route,
              // Only buses that stop at the scanned pole.
              patterns: choice.patterns.where((p) => p.stopAt(linkSeq!)?.stopId == linkStop.stopId),
              sequence: linkSeq!,
              instances: instances,
              now: now,
            ),
            now: now,
            onOpen: openAlerts,
          );

    final list = RefreshIndicator(
      onRefresh: () => Future.wait([
        state.refresh(),
        if (laterDay != null) _laterTrips.look(state, route.id, laterDay, now: true),
      ]),
      child: PageListView(
        // Keeps the scroll position while the map is full screen.
        key: const PageStorageKey('route-stops'),
        children: [
          // "As of" only when the data is old (offline, not updated).
          const UpdatedLine(onlyWhenOld: true),
          PublisherNotices(notices: state.routeNotices(route.id)),
          if (choices.length > 1)
            PatternPicker(
              choices: choices,
              selected: choice,
              onSelected: (c) => setState(() {
                _patternId = c.patterns.first.id;
                _tripKey = null;
                _expandedGaps.clear();
              }),
            ),
          if (from != null)
            ListTile(
              key: const Key('timetable-from'),
              leading: const Icon(Icons.event_outlined),
              title: Text(l.timetableFrom(formatFollowDate(from, context.lang))),
            ),
          if (tripVisits.isEmpty)
            ListTile(
              leading: const Icon(Icons.event_busy),
              title: Text(l.arrivalNoBusToday),
              // A day without service: when the next trip runs.
              subtitle: nextDayText == null ? null : Text(nextDayText, key: const Key('trip-shown')),
            ),
          // The list has its own follow switch wherever the map's control
          // is not there (no visible map, or no bus on it), so a compact
          // list can always be opened.
          if (running && nextIndex >= 0 && (!mapVisible || !_mapShowsBus))
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Semantics(
                  toggled: follow,
                  child: TextButton.icon(
                    key: const Key('list-follow'),
                    onPressed: () => _setFollow(!follow),
                    icon: Icon(follow ? Icons.unfold_more : Icons.unfold_less),
                    label: Text(follow ? l.listAllStops : l.listNearBus),
                  ),
                ),
              ),
            ),
          for (final r in listRows)
            if (r.stop case final i?)
              StopTimelineRow(
                key: ValueKey('stop-${stops[i].sequence}'),
                index: i,
                stop: rows[i],
                operator: op,
                lineColor: lineColor,
                isNext: i == nextIndex,
                isFirst: i == 0,
                isLast: i == rows.length - 1,
                loop: loop,
                highlighted: stops[i].sequence == openedSeq,
                travelled: travelled,
                estimate: estimate,
                busStale: busStale,
                now: now,
                onOpen: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AlertSettingsScreen(stopId: stops[i].stopId, routeId: route.id, linkRoute: false),
                  ),
                ),
              )
            else
              StopGapRow(
                key: ValueKey('gap-${r.from}'),
                count: r.to - r.from + 1,
                travelledPast: travelled >= r.to,
                lineColor: lineColor,
                onExpand: () => setState(() => _expandedGaps.addAll([for (var k = r.from; k <= r.to; k++) k])),
              ),
          const SizedBox(height: 24),
        ],
      ),
    );

    return PopScope(
      // Back closes the full-screen map first.
      canPop: !fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && fullscreen) setState(() => _fullscreen = false);
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: RouteTitle.toolbarHeight(context),
          title: RouteTitle(route: route, operator: op),
        ),
        // The map stays at the top (fixed or full screen); only the list
        // scrolls.
        body: LayoutBuilder(
          builder: (context, box) {
            // Landscape or large text: a smaller map, a status line that
            // scrolls on its own, and room left for the list.
            final mapHeight = routeMapHeight(box.biggest, stopFirst: stopFirst != null);
            // One trip: the running one, else the next, else the last of
            // the day; the others are one tap away, so a shuttle with many
            // trips does not fill the screen. Its line first, with the one
            // live or timetable mark, then where the bus is (rider-app#87).
            final selectedEntry = tripEntries.where((t) => t.key == selectedKey).firstOrNull;
            final tripLine = selectedEntry == null
                ? null
                : TripLine(
                    text:
                        nextDayText ??
                        l.tripLine(switch (selectedEntry.state) {
                          TripState.running => l.tripStateRunning,
                          TripState.before => l.phaseNotStarted,
                          TripState.finished => l.phaseFinished,
                          TripState.cancelled => l.phaseCancelled,
                        }, selectedEntry.timed ? l.tripOf(selectedEntry.name) : selectedEntry.name),
                    live: nextDayText == null && selectedEntry.live,
                    timetable: nextDayText == null && selectedEntry.timetable,
                    onOtherTrips: tripEntries.length > 1
                        ? () => _pickTrip(context, tripEntries, selectedKey, now)
                        : null,
                  );
            final status = selectedVisit == null
                ? null
                : ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: box.maxHeight * (fullscreen ? 0.4 : 0.3)),
                    child: SingleChildScrollView(
                      // In line with the list below.
                      padding: EdgeInsets.symmetric(horizontal: pageMargin(box.maxWidth)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ?tripLine,
                          RouteStatusLine(stops: rows, operator: op, now: now),
                        ],
                      ),
                    ),
                  );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stopFirst != null && !fullscreen)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: pageMargin(box.maxWidth)),
                    child: stopFirst,
                  ),
                if (showMap && !mapHidden)
                  fullscreen ? Expanded(child: mapStack) : SizedBox(height: mapHeight, child: mapStack)
                else
                  ?mapArea,
                ?status,
                if (!fullscreen) ...[
                  const Divider(height: 1),
                  Expanded(child: list),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// How tall the map above the list of stops is. On a tablet it may use close
/// to half of the page, because 240 would be a strip there. Not with the card
/// of a stop above it ([stopFirst]), which needs the room itself.
double routeMapHeight(Size page, {bool stopFirst = false}) =>
    page.shortestSide >= 600 && !stopFirst ? page.height * 0.45 : math.min(240, page.height * 0.35);
