import 'package:flutter/foundation.dart';

import '../area/area_catalog.dart';
import '../area/area_service.dart';
import '../data/api.dart';
import '../data/arrivals.dart';
import '../data/ewkb.dart' show LngLat;
import '../data/models.dart';
import 'live_streams.dart';
import 'service_days.dart';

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
  DataLoader({required this.api, required this.live, required this.areas, required this.streams, required this.clock});

  final BuspilotApi api;
  final LiveSource live;
  final Areas areas;
  final LiveStreams streams;
  final DateTime Function() clock;

  /// Supabase is read for live state (and for new live trips without a
  /// route pattern) at most this often, unless the trips are read anyway.
  static const supabaseLiveEvery = Duration(seconds: 60);

  /// The area files in use (id@version), to tell when the catalog has to be
  /// built again.
  String areasKey() => [for (final a in areas.areas) '${a.id}@${a.version}'].join(',');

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
  Future<({Json json, Catalog catalog, List<Json> instances, String areasKey, bool unknown})> load(
    Json previous,
    List<Json> current,
  ) async {
    // Imported timetables from the area files, by ref (rider-app#127).
    // The stored area files first (a moment at a cold start), so that a
    // catalog without the imported routes is never shown or cached.
    if (!areas.isStoredLoaded) await areas.stored.timeout(const Duration(seconds: 5), onTimeout: () {});
    final raw = await api.fetchCatalog();
    final builtFrom = areasKey();
    final catalogJson = visibleCatalog(withAreaTimetables(raw, areas.refIndex));
    catalogJson.addAll(await serviceDaysFor(catalogJson, previous: previous, api: api, clock: clock));
    final next = Catalog(catalogJson);
    final trips = await loadLive(next, current, trips: true);
    return (json: catalogJson, catalog: next, instances: trips.instances, areasKey: builtFrom, unknown: trips.unknown);
  }

  /// Today's trips of [catalog] with their live state; [current] are the
  /// trips shown now. With [trips] (or on a new service day, or other
  /// routes) which trips exist is read again first, and Supabase's live
  /// state wherever the engine does not answer.
  ///
  /// `fresh` is false when some live state could not be read this time
  /// (the engine did not answer and Supabase was read less than
  /// [supabaseLiveEvery] ago): those trips keep their last state.
  /// `unknown`: the engine named a trip the app does not know yet; it
  /// loads with `trips` once.
  Future<({List<Json> instances, bool fresh, bool unknown})> loadLive(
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
    } else if (supabaseDue && (members.isNotEmpty || _liveTrips.isNotEmpty)) {
      // New live trips without a route pattern: only Supabase lists them
      // (for their audiences, so for members).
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
    // Routes the engine answered for: a trip it still showed as running
    // that it no longer lists has ended (a trip after midnight): Supabase
    // has how.
    final fallback = {...round.failedRoutes};
    for (final t in base) {
      final routeId = t['route_id'];
      if (!round.answeredRoutes.contains(routeId) || round.views.containsKey(t['id'])) continue;
      if (LiveStreams.askedByTrip(t, catalogRoutes)) continue;
      if ((currentById[t['id']] ?? t)['status'] == 'active') fallback.add(routeId as String);
    }
    _states.removeWhere((_, t) => round.answeredRoutes.contains(t['route_id']));
    var statesRead = false;
    if (fallback.isNotEmpty && supabaseDue) {
      final routes = fallback.toList()..sort();
      final rows = await live.fetchTripStates(routeIds: routes, serviceDates: withYesterday);
      _states.removeWhere((_, t) => fallback.contains(t['route_id']));
      for (final t in rows) {
        if (_index.containsKey(t['id'])) _states[t['id'] as String] = t;
      }
      statesRead = true;
      _supabaseLiveAt = now;
    }

    var fresh = true;
    final out = <Json>[];
    for (final t in base) {
      final id = t['id'] as String;
      final byTrip = LiveStreams.askedByTrip(t, catalogRoutes);
      final supabase = _states[id] ?? t;
      final Json row;
      if (byTrip ? round.streamedTrips.contains(id) : round.streamedRoutes.contains(t['route_id'])) {
        // The stream has the newest state.
        row = currentById[id] ?? supabase;
      } else if (byTrip ? round.failedTrips.contains(id) : fallback.contains(t['route_id'])) {
        final read = byTrip ? liveTripsRead : statesRead;
        if (!read) fresh = false;
        row = read ? supabase : (currentById[id] ?? supabase);
      } else {
        row = supabase;
      }
      out.add(streams.overlay(row, round));
    }
    return (instances: out, fresh: fresh, unknown: round.unknown);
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
        line = closestShape(await engine.routeShapes(routeId), direction, [
          for (final id in stopIds) ?stops[id],
        ]);
      } catch (e) {
        // No line, the stops still show.
        debugPrint('Shapes not loaded: $e');
      }
    }
    return MapData(line: line, stops: stops);
  }
}
