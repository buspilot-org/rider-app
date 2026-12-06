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
class DataLoader {
  DataLoader({required this.api, required this.live, required this.areas, required this.streams, required this.clock});

  final BuspilotApi api;
  final LiveSource live;
  final Areas areas;
  final LiveStreams streams;
  final DateTime Function() clock;

  /// The area files in use (id@version), to tell when the catalog has to be
  /// built again.
  String areasKey() => [for (final a in areas.areas) '${a.id}@${a.version}'].join(',');

  /// The catalog (as JSON for the cache, and read) and today's trips.
  /// [previous] is the catalog shown now (its service days may be reused).
  /// The record's `areasKey` is the area files the catalog was built from.
  Future<({Json json, Catalog catalog, List<Json> instances, String areasKey})> load(Json previous) async {
    // Imported timetables from the area files, by ref (rider-app#127).
    // The stored area files first (a moment at a cold start), so that a
    // catalog without the imported routes is never shown or cached.
    if (!areas.isStoredLoaded) await areas.stored.timeout(const Duration(seconds: 5), onTimeout: () {});
    final raw = await api.fetchCatalog();
    final builtFrom = areasKey();
    final catalogJson = visibleCatalog(withAreaTimetables(raw, areas.refIndex));
    catalogJson.addAll(await serviceDaysFor(catalogJson, previous: previous, api: api, clock: clock));
    final next = Catalog(catalogJson);
    final days = {for (final op in next.operators) serviceDay(locationOf(op), clock())};
    final dates = [for (final d in days) formatDate(d)];
    final results = await Future.wait([
      // Yesterday's too: its trips after midnight (times past 24:00) are
      // still on.
      // Imported routes have no trips on the server, only timetables.
      live.fetchTripInstances(
        routeIds: [
          for (final r in next.routes)
            if (!isImportedId(r.id)) r.id,
        ],
        serviceDates: {...dates, for (final d in days) formatDate(previousDay(d))}.toList(),
      ),
      live.fetchLiveTrips(
        operatorIds: [
          for (final o in next.operators)
            if (!isImportedId(o.id)) o.id,
        ],
        serviceDates: dates,
      ),
    ]);
    final routeIds = {for (final r in next.routes) r.id};
    final members = next.memberOperatorIds;
    final seen = <String>{};
    final yesterdays = {for (final d in days) formatDate(previousDay(d))}.difference(dates.toSet());
    final instanceJson = [
      // Yesterday's: only trips of a pattern (after midnight on a stop's
      // list); not live trips with their own stops, which come with
      // their visibility from fetchLiveTrips.
      for (final t in results[0])
        if (t['pattern_id'] != null || !yesterdays.contains(t['service_date'])) t,
      // Live trips of joined operators, and of the device's (followed
      // public) routes; not every live trip a public route has.
      for (final t in results[1])
        if (members.contains(t['operator_id']) || routeIds.contains(t['route_id'])) t,
    ].where((t) => seen.add(t['id'] as String)).toList();
    final withLive = await streams.withEngine(next, instanceJson);
    return (json: catalogJson, catalog: next, instances: withLive, areasKey: builtFrom);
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
