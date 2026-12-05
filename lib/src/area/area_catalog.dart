// Imported timetables in the catalog from the area files (rider-app#127).
//
// Imported routes, stops and trips leave the server's database
// (server#175); the server keeps the rider's follows and joins of them by
// stable ref (`<feed key>:<GTFS id>`, server#174) and the operator by its
// feed key. The app reads their timetables from the area files it already
// has for search, and uses refs as their ids everywhere: the catalog, the
// follows, the joins, the notices. Office operators are unchanged (row ids
// from the database).

import '../data/ewkb.dart' show LngLat;
import '../data/live_api.dart' show RouteShape;
import '../data/models.dart' show Json, formatDate, isImportedId;
import 'area_data.dart';

/// Where each imported operator, route, stop and trip is in [areas], by id.
class AreaIndex {
  AreaIndex(this.areas) {
    for (final a in areas) {
      for (final (i, o) in a.operators.indexed) {
        operators[o.id] = (area: a, index: i);
      }
      for (final (i, r) in a.routes.indexed) {
        routes[r.id] = (area: a, index: i);
      }
      for (final (i, s) in a.stops.indexed) {
        stops[s.id] = (area: a, index: i);
      }
      for (final (i, t) in a.trips.indexed) {
        trips[t.id] = (area: a, index: i);
      }
    }
  }

  final List<AreaData> areas;
  final operators = <String, ({AreaData area, int index})>{};
  final routes = <String, ({AreaData area, int index})>{};
  final stops = <String, ({AreaData area, int index})>{};
  final trips = <String, ({AreaData area, int index})>{};

  AreaStop? stop(String id) {
    final at = stops[id];
    return at == null ? null : at.area.stops[at.index];
  }

  /// Refs of the routes whose patterns stop at [stopId].
  Set<String> routesAt(String stopId) {
    final at = stops[stopId];
    if (at == null) return const {};
    return {
      for (final v
          in at.area.visits[at.index] ??
              const <({int pattern, int position})>[])
        at.area.routes[at.area.patterns[v.pattern].route].id,
    };
  }

  /// The ref of the route of trip [tripId].
  String? routeOfTrip(String tripId) {
    final at = trips[tripId];
    if (at == null) return null;
    return at
        .area
        .routes[at.area.patterns[at.area.trips[at.index].pattern].route]
        .id;
  }
}

/// [raw] (as `fetchCatalog` returns it) with the imported operators' rows
/// replaced by the area files' (ids are refs and feed keys), and the
/// device's follows, notices and joins of them by ref.
///
/// The database's own rows of imported operators (still there until
/// server#175) are dropped, so an imported route is in the catalog once,
/// by ref. One whose area file is not on the phone yet is left out until
/// it is.
Json withAreaTimetables(Json raw, List<AreaData> areas) {
  List<Json> list(String key) => [
    for (final e in (raw[key] as List? ?? const []))
      (e as Map).cast<String, dynamic>(),
  ];
  final index = AreaIndex(areas);
  // Database rows of imported operators (by row id), to drop.
  final importedRows = {
    for (final o in list('operators'))
      if (o['source'] == 'import') o['id'] as String,
  };

  final subscriptions = [
    for (final s in list('subscriptions')) _subscriptionByRef(s, index),
  ];
  final notices = [for (final n in list('follow_notices')) _noticeByRef(n)];
  final publicRoutes = [
    for (final r in (raw['public_routes'] as List? ?? const []))
      ?(r is Map ? (r['route_ref'] ?? r['route_id']) as String? : r as String?),
  ];

  // Imported routes the device has: joined, followed, at a followed stop,
  // of a followed trip.
  final wanted = <String>{
    for (final r in publicRoutes)
      if (isImportedId(r)) r,
    for (final s in subscriptions)
      if (isImportedId(s['operator_id'] as String)) ...[
        for (final r in (s['subscription_route'] as List? ?? const []))
          (r as Map)['route_id'] as String,
        if (s['stop_id'] is String) ...index.routesAt(s['stop_id'] as String),
        if (s['trip_id'] is String) ?index.routeOfTrip(s['trip_id'] as String),
      ],
  };

  final operators = <String, Json>{};
  final calendars = <String, Json>{};
  final routes = <Json>[];
  for (final ref in wanted.toList()..sort()) {
    final at = index.routes[ref];
    if (at == null) continue;
    final area = at.area;
    final route = area.routes[at.index];
    final op = area.operators[route.op];
    operators[op.id] ??= _operatorJson(op);
    routes.add(_routeJson(area, at.index, op, calendars));
  }

  return {
    ...raw,
    'operators': [
      for (final o in list('operators'))
        if (!importedRows.contains(o['id'])) o,
      ...operators.values,
    ],
    'routes': [
      for (final r in list('routes'))
        if (!importedRows.contains(r['operator_id'])) r,
      ...routes,
    ],
    'calendars': [
      for (final c in list('calendars'))
        if (!importedRows.contains(c['operator_id'])) c,
      ...calendars.values,
    ],
    'subscriptions': subscriptions,
    'follow_notices': notices,
    'public_routes': publicRoutes,
  };
}

/// A follow of an imported stop by its refs (the server sets them,
/// server#174); its stop name from the area file. Office follows as they
/// are.
Json _subscriptionByRef(Json s, AreaIndex index) {
  final feedKey = s['feed_key'];
  if (feedKey is! String || s['stop_ref'] is! String) return s;
  final stopRef = s['stop_ref'] as String;
  final stop = index.stop(stopRef);
  return {
    ...s,
    'operator_id': feedKey,
    'stop_id': stopRef,
    'trip_id': s['trip_ref'],
    'subscription_route': [
      for (final r in (s['subscription_route'] as List? ?? const []))
        if (r is Map && r['route_ref'] is String) {'route_id': r['route_ref']},
    ],
    if (stop != null)
      'stop': {'name': stop.name.i18n.values}
    else
      'stop': s['stop'],
  };
}

/// A notice about an imported follow by the refs written with it.
Json _noticeByRef(Json n) {
  final feedKey = n['feed_key'];
  if (feedKey is! String) return n;
  return {
    ...n,
    'operator_id': feedKey,
    'stop_id': n['stop_ref'] ?? n['stop_id'],
    'trip_id': n['trip_ref'],
    'route_ids': [
      for (final r in (n['route_refs'] as List? ?? const []))
        if (r is String) r,
    ],
    'nearby_stop_id': n['nearby_stop_ref'],
  };
}

/// The catalog operator of feed key [id] from [areas], or null.
Json? areaOperatorJson(List<AreaData> areas, String id) {
  final at = AreaIndex(areas).operators[id];
  return at == null ? null : _operatorJson(at.area.operators[at.index]);
}

Json _operatorJson(AreaOperator op) => {
  'id': op.id,
  'slug': op.slug,
  'name': op.name.values,
  'timezone': op.timeZone,
  'languages': const ['ja', 'en'],
  'branding': const <String, dynamic>{},
  'default_visibility': 'public',
  'source': 'import',
  'operator_link': const <Json>[],
};

/// Route [r] of [area] as a catalog route: its patterns with their stops
/// and trips; the calendars its trips use go to [calendars].
Json _routeJson(
  AreaData area,
  int r,
  AreaOperator op,
  Map<String, Json> calendars,
) {
  final route = area.routes[r];
  final patterns = <Json>[];
  var k = 0;
  for (final (p, pattern) in area.patterns.indexed) {
    if (pattern.route != r) continue;
    final trips = <Json>[];
    for (final t in area.tripsOf[p] ?? const <int>[]) {
      final trip = area.trips[t];
      final calId = '${op.id}~${area.id}@${area.version}~${trip.calendar}';
      calendars[calId] ??= _calendarJson(
        calId,
        op.id,
        area.calendars[trip.calendar],
      );
      trips.add({
        'id': trip.id,
        'start_time': trip.start,
        'service_calendar_id': calId,
        'headsign': trip.headsign?.i18n.values,
      });
    }
    patterns.add({
      'id': '${route.id}~${k++}',
      'name': '',
      'shape_id': null,
      'direction': pattern.direction,
      'pattern_stop': [
        for (final (pos, s) in pattern.stops.indexed)
          {
            'stop_sequence': pos + 1,
            'stop_id': area.stops[s].id,
            'arrival_offset': pattern.arrival(pos),
            'departure_offset': pattern.departure(pos),
            'stop': {'name': area.stops[s].name.i18n.values},
          },
      ],
      'trip': trips,
    });
  }
  return {
    'id': route.id,
    'operator_id': op.id,
    'name': route.name.i18n.values,
    'short_name': route.shortName,
    'color': route.color,
    'text_color': route.textColor,
    'visibility': 'public',
    'sort_order': r,
    'trip_pattern': patterns,
  };
}

/// An area calendar as a catalog calendar. Holidays are already in its
/// added and removed dates, so it never skips national holidays itself.
Json _calendarJson(String id, String operatorId, AreaCalendar c) => {
  'id': id,
  'operator_id': operatorId,
  'name': '',
  'weekdays': c.weekdays,
  // Open ends: as wide as the service days the app looks at.
  'start_date': formatDate(c.start ?? DateTime.utc(2000)),
  'end_date': formatDate(c.end ?? DateTime.utc(2100)),
  'skip_national_holidays': false,
  'imported': true,
  'calendar_exception': [
    for (final (a, b) in c.added)
      {
        'start_date': formatDate(a),
        'end_date': formatDate(b),
        'type': 'added',
        'reason': null,
      },
    for (final (a, b) in c.removed)
      {
        'start_date': formatDate(a),
        'end_date': formatDate(b),
        'type': 'removed',
        'reason': null,
      },
  ],
};

/// The line of [shapes] for a pattern of [direction] with [stops]: of the
/// shapes that run in that direction (all, when none or the direction is
/// unknown), the one that passes closest to the stops.
List<LngLat> closestShape(List<RouteShape> shapes, int? direction, List<LngLat> stops) {
  final lines = shapes.where((s) => s.line.isNotEmpty).toList();
  if (lines.isEmpty) return const [];
  final inDirection = lines.where((s) => direction != null && s.directions.contains(direction)).toList();
  final candidates = inDirection.isEmpty ? lines : inDirection;
  if (candidates.length == 1 || stops.isEmpty) return candidates.first.line;
  double score(List<LngLat> line) {
    var sum = 0.0;
    for (final p in stops) {
      var best = double.infinity;
      for (final q in line) {
        final dx = p.lng - q.lng, dy = p.lat - q.lat;
        final d = dx * dx + dy * dy;
        if (d < best) best = d;
      }
      sum += best;
    }
    return sum;
  }

  var best = candidates.first;
  var bestScore = score(best.line);
  for (final c in candidates.skip(1)) {
    final sc = score(c.line);
    if (sc < bestScore) {
      best = c;
      bestScore = sc;
    }
  }
  return best.line;
}
