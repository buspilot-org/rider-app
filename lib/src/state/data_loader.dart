import 'package:flutter/foundation.dart';

import '../area/area_catalog.dart';
import '../area/area_service.dart';
import '../data/api.dart';
import '../data/arrivals.dart';
import '../data/ewkb.dart' show LngLat;
import '../data/models.dart';
import 'live_streams.dart';
import 'service_days.dart';
import 'follow_queue.dart';

/// Loads what the app shows: the catalog with the area timetables and the
/// service days, today's trips with the engine's live state, and map
/// geometry. Part of `AppState` (rider-app#130), which keeps what was
/// loaded.
///
/// Three parts, read as often as they change (rider-app#140):
///
/// - the catalog ([load]): at start, after the rider's own changes, after a
///   push, on pull-to-refresh, and when it is old;
/// - which trips exist ([loadLive] with `trips`): ids, status, no stop
///   events, with the catalog, on a new service day, and when the engine
///   names a trip the app does not know;
/// - the live state ([loadLive]): from the engine, except for routes and
///   trips with a connected stream; from Supabase only where the engine does
///   not answer, and then at most every [supabaseLiveEvery].
class DataLoader {
  /// How often the tours (live trips with planned stops) are read while
  /// the topic stream is connected.
  static const toursWhileStreaming = Duration(minutes: 10);

  DataLoader({
    required this.api,
    required this.live,
    required this.areas,
    required this.streams,
    required this.clock,
    required this.follows,
  });

  /// The rider's changes to follows that are still on their way.
  final FollowQueue follows;

  final BuspilotApi api;
  final LiveSource live;
  final Areas areas;
  final LiveStreams streams;
  final DateTime Function() clock;

  /// Supabase is read for live state (and for new live trips without a
  /// route pattern) at most this often, unless the trips are read anyway.
  static const supabaseLiveEvery = Duration(seconds: 60);

  /// The area files the catalog is built from (id@version), to tell when it
  /// has to be built again.
  String areasKey() => areas.followedKey;

  /// Which trips exist: trip instances of the routes, without stop events,
  /// by id ([LiveSource.fetchTripInstances]).
  Map<String, Json> _index = {};

  /// The routes and service dates [_index] was read for.
  String? _indexKey;

  /// Live trips with their own planned stops ([LiveSource.fetchLiveTrips]),
  /// with their stop events.
  List<Json> _liveTrips = const [];

  /// The live state from Supabase of trips on routes the engine did not
  /// answer for ([LiveSource.fetchTripStates]), by id.
  Map<String, Json> _states = {};

  /// When Supabase was last read for live state.
  DateTime? _supabaseLiveAt;

  /// The next [loadLive] reads Supabase where the engine does not answer,
  /// even if it was read less than [supabaseLiveEvery] ago (after a push).
  void supabaseNow() => _supabaseLiveAt = null;

  /// Forgets the trips ("delete my data").
  void clear() {
    _index = {};
    _indexKey = null;
    _liveTrips = const [];
    _states = {};
    _supabaseLiveAt = null;
  }

  /// The catalog (as JSON for the cache, and read) and today's trips.
  /// [previous] is the catalog shown now (its service days may be reused),
  /// [current] the trips shown now.
  /// The record's `areasKey` is the area files the catalog was built from.
  Future<({Json json, Catalog catalog, List<Json> instances, String areasKey, bool unknown, bool gone})> load(
    Json previous,
    List<Json> current,
  ) async {
    // Imported timetables from the area files, by ref (rider-app#127).
    // The stored area files first (a moment at a cold start), so that a
    // catalog without the imported routes is never shown or cached.
    if (!areas.isStoredLoaded) await areas.stored.timeout(const Duration(seconds: 5), onTimeout: () {});
    final sent = follows.sentNow;
    final server = await api.fetchCatalog();
    follows.moved(server, known: followIds(previous));
    follows.loaded(sent);
    // With the rider's changes that are still on their way.
    final raw = follows.overlay(server);
    // Their areas are kept on the phone (rider-app#144); one that is not
    // there yet downloads now, and the catalog is built again with it.
    areas.follow(importedOperators(raw), partial: raw.remove('partial') == true);
    final builtFrom = areasKey();
    final catalogJson = visibleCatalog(withAreaTimetables(raw, areas.refIndex));
    catalogJson.addAll(await serviceDaysFor(catalogJson, previous: previous, api: api, clock: clock));
    final next = Catalog(catalogJson);
    final trips = await loadLive(next, current, trips: true);
    return (
      json: catalogJson,
      catalog: next,
      instances: trips.instances,
      areasKey: builtFrom,
      unknown: trips.unknown,
      gone: trips.gone,
    );
  }

  /// Today's trips of [catalog] with their live state; [current] are the
  /// trips shown now. With [trips] (or on a new service day, or other
  /// routes) which trips exist is read again first, and Supabase's live
  /// state wherever the engine does not answer.
  ///
  /// `fresh` is false when nothing was read (every route streamed, or no
  /// route with live data), or when some live state could not be read this
  /// time (the engine did not answer and Supabase was read less than
  /// [supabaseLiveEvery] ago): those trips keep their last state.
  /// `unknown`: the engine or Supabase named a trip the app does not know
  /// yet; it loads with `trips` once. `gone`: the engine no longer shows a
  /// route of the catalog (`404`, the first time): the catalog should be
  /// read again.
  Future<({List<Json> instances, bool fresh, bool unknown, bool gone})> loadLive(
    Catalog catalog,
    List<Json> current, {
    bool trips = false,
  }) async {
    final now = clock();
    final days = {for (final op in catalog.operators) serviceDay(locationOf(op), now)};
    final dates = [for (final d in days) formatDate(d)]..sort();
    // Yesterday's too: its trips after midnight (times past 24:00) are
    // still on.
    final yesterdays = {for (final d in days) formatDate(previousDay(d))}.difference(dates.toSet());
    final withYesterday = [...dates, ...yesterdays]..sort();
    // Imported routes have no trips on the server, only timetables.
    final routeIds = [
      for (final r in catalog.routes)
        if (!isImportedId(r.id)) r.id,
    ]..sort();
    final operatorIds = [
      for (final o in catalog.operators)
        if (!isImportedId(o.id)) o.id,
    ]..sort();
    final key = '${routeIds.join(',')}|${withYesterday.join(',')}';
    final readTrips = trips || key != _indexKey;
    final last = _supabaseLiveAt;
    final supabaseDue = readTrips || last == null || now.isBefore(last) || now.difference(last) >= supabaseLiveEvery;

    final catalogRoutes = {for (final r in catalog.routes) r.id};
    final members = catalog.memberOperatorIds;
    // Live trips of joined operators, and of the device's (followed
    // public) routes; not every live trip a public route has.
    List<Json> ownLiveTrips(List<Json> rows) => [
      for (final t in rows)
        if (members.contains(t['operator_id']) || catalogRoutes.contains(t['route_id'])) t,
    ];
    var liveTripsRead = false;
    if (readTrips) {
      final results = await Future.wait([
        live.fetchTripInstances(routeIds: routeIds, serviceDates: withYesterday),
        live.fetchLiveTrips(operatorIds: operatorIds, serviceDates: dates),
      ]);
      _index = {
        for (final t in results[0])
          // Yesterday's: only trips of a pattern (after midnight on a stop's
          // list); not live trips with their own stops, which come with
          // their visibility from fetchLiveTrips.
          if (t['pattern_id'] != null || !yesterdays.contains(t['service_date'])) t['id'] as String: t,
      };
      _indexKey = key;
      _states = {};
      _liveTrips = ownLiveTrips(results[1]);
      liveTripsRead = true;
    } else if (supabaseDue &&
        (members.isNotEmpty || _liveTrips.isNotEmpty) &&
        (!streams.connected ||
            (_liveTrips.isNotEmpty &&
                (last == null || now.isBefore(last) || now.difference(last) >= toursWhileStreaming)))) {
      // New live trips without a route pattern: only Supabase lists them
      // (for their audiences, so for members). While the topic stream is
      // connected, its `me` topic tells when one is added or removed
      // (rider-app#148); edits of a tour's planned stops reach only its
      // `trip:` topic, and not every tour has one (20 at most, ended ones
      // none), so with tours they are read now and then all the same.
      _liveTrips = ownLiveTrips(await live.fetchLiveTrips(operatorIds: operatorIds, serviceDates: dates));
      liveTripsRead = true;
    }
    if (liveTripsRead) _supabaseLiveAt = now;

    // Live trips with their own stops as fetchLiveTrips has them (planned
    // stops, audiences), else as the trip list has them.
    final liveIds = {for (final t in _liveTrips) t['id']};
    final base = <Json>[
      for (final t in _index.values)
        if (!liveIds.contains(t['id'])) t,
      ..._liveTrips,
    ];
    final round = await streams.ask(catalog, base);

    final currentById = {for (final t in current) t['id'] as String: t};
    bool byTrip(Json t) => LiveStreams.askedByTrip(t, catalogRoutes);
    // Trips shown as running that the engine no longer lists for their
    // route (answered or streamed): they ended (a trip after midnight), and
    // only Supabase says how.
    final ended = <String>{
      for (final t in base)
        if (!byTrip(t) &&
            round.listed[t['route_id']] != null &&
            !round.listed[t['route_id']]!.contains(t['id']) &&
            (currentById[t['id']] ?? _supabaseRow(t))['status'] == 'active')
          t['id'] as String,
    };
    ended.forEach(streams.forgetView);
    // Supabase's state of a trip the engine lists again is not needed; that
    // of an ended trip stays (how it ended).
    _states.removeWhere((id, _) => round.views.containsKey(id) || round.listed.values.any((l) => l.contains(id)));
    final fallback = <String>{
      ...round.failedRoutes,
      for (final t in base)
        if (ended.contains(t['id'])) t['route_id'] as String,
    };
    var statesRead = false;
    var statesUnknown = false;
    if (fallback.isNotEmpty && supabaseDue) {
      final routes = fallback.toList()..sort();
      final rows = await live.fetchTripStates(routeIds: routes, serviceDates: withYesterday);
      final ids = {for (final t in base) t['id']};
      _states.removeWhere((_, t) => fallback.contains(t['route_id']));
      for (final t in rows) {
        final id = t['id'] as String;
        if (ids.contains(id)) {
          _states[id] = t;
        } else if (streams.firstUnknown(id)) {
          // Added while the engine does not answer: with the trips once.
          statesUnknown = true;
        }
      }
      statesRead = true;
      _supabaseLiveAt = now;
    }

    var fresh = readTrips || liveTripsRead || statesRead || round.reached;
    final out = <Json>[];
    for (final t in base) {
      final id = t['id'] as String;
      final trip = byTrip(t);
      final Json row;
      switch (_sourceOf(t, trip: trip, round: round, fallback: ended.contains(id))) {
        case _Source.supabase:
          final read = trip ? liveTripsRead : statesRead;
          if (!read) fresh = false;
          row = read ? _supabaseRow(t) : (currentById[id] ?? _supabaseRow(t));
        case _Source.stream:
          row = currentById[id] ?? _supabaseRow(t);
        case _Source.engine:
          row = _supabaseRow(t);
      }
      out.add(streams.overlay(row, round));
    }
    return (instances: out, fresh: fresh, unknown: round.unknown || statesUnknown, gone: round.gone);
  }

  /// Where the live state of trip [t] comes from in [round]. [trip]: asked
  /// by trip, not with its route; [ended]: shown as running but no longer
  /// listed by the engine.
  ///
  /// - [_Source.supabase]: the engine did not answer for it (down, not
  ///   configured, `404`), or it ended: Supabase's state when read this
  ///   time, else the last state shown.
  /// - [_Source.stream]: its stream (or its route's) is connected: the last
  ///   state shown, which the stream keeps current.
  /// - [_Source.engine]: the engine's answer laid over Supabase's row (the
  ///   trip list, or how it ended).
  static _Source _sourceOf(Json t, {required bool trip, required EngineRound round, required bool fallback}) {
    final id = t['id'] as String;
    final routeId = t['route_id'];
    if (fallback || (trip ? round.failedTrips.contains(id) : round.failedRoutes.contains(routeId))) {
      return _Source.supabase;
    }
    if (trip ? round.streamedTrips.contains(id) : round.streamedRoutes.contains(routeId)) return _Source.stream;
    return _Source.engine;
  }

  /// Supabase's row of trip [t] (from the trip list or from
  /// fetchLiveTrips) with the live state [LiveSource.fetchTripStates] read
  /// for it, keeping the columns only the row has (a tour's planned stops,
  /// audiences, visibility).
  Json _supabaseRow(Json t) {
    final state = _states[t['id']];
    if (state == null) return t;
    return {
      ...t,
      for (final k in const ['status', 'off_route_since', 'stop_event'])
        if (state.containsKey(k)) k: state[k],
    };
  }

  /// Map geometry of a pattern or a stop. Imported routes and stops
  /// (refs, rider-app#127) are not in the database: their stops come from
  /// the area files and their line from the engine's shapes, the shape of
  /// the pattern's direction that passes closest to its stops.
  Future<MapData> mapData({String? routeId, int? direction, String? shapeId, required List<String> stopIds}) async {
    final imported = routeId != null ? isImportedId(routeId) : stopIds.isNotEmpty && stopIds.every(isImportedId);
    if (!imported) return api.fetchMapData(shapeId: shapeId, stopIds: stopIds);
    final index = areas.refIndex;
    final stops = <String, LngLat>{
      for (final id in stopIds)
        if (index.stop(id) case final s?) id: LngLat(s.lon, s.lat),
    };
    var line = const <LngLat>[];
    final engine = streams.engine;
    if (routeId != null && engine != null) {
      try {
        line = closestShape(await engine.routeShapes(routeId), direction, [for (final id in stopIds) ?stops[id]]);
      } catch (e) {
        // No line, the stops still show.
        debugPrint('Shapes not loaded: $e');
      }
    }
    return MapData(line: line, stops: stops);
  }
}

/// Where a trip's live state comes from in one refresh
/// ([DataLoader._sourceOf]).
enum _Source { engine, stream, supabase }
