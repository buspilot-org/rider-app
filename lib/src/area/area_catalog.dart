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
import '../data/models.dart' show Json, formatDate;
import 'area_data.dart';
import 'area_editions.dart';

/// Where each imported operator, route and stop is in [areas], by id.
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
    }
  }

  final List<AreaData> areas;
  final operators = <String, ({AreaData area, int index})>{};

  /// Database row ids of the operators the files cover.
  late final Set<String> rowIds = {
    for (final a in areas)
      for (final o in a.operators)
        if (o.rowId.isNotEmpty) o.rowId,
  };
  final routes = <String, ({AreaData area, int index})>{};
  final stops = <String, ({AreaData area, int index})>{};

  final _editions = <AreaData, AreaEditions>{};

  /// The timetable editions of the line of route [id], in order; empty when
  /// it has no others (rider-app#233).
  List<Edition> editionsOf(String id) {
    final at = routes[id];
    return at == null ? const [] : (_editions[at.area] ??= AreaEditions(at.area)).of(at.index);
  }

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
  ///
  /// Looked for when asked, for the few trips a rider follows: a large city
  /// has hundreds of thousands, and this is built on the UI thread.
  String? routeOfTrip(String tripId) => _routeOfTrip.putIfAbsent(tripId, () {
    for (final a in areas.reversed) {
      final i = a.indexOfTrip(tripId);
      if (i >= 0) return a.routes[a.patterns[a.trips[i].pattern].route].id;
    }
    return null;
  });
  final _routeOfTrip = <String, String?>{};
}

/// The imported operators (row ids and feed keys) whose timetables [raw]
/// (as `fetchCatalog` returns it) needs: those of the device's follows,
/// public routes and notices about follows.
Set<String> importedOperators(Json raw) {
  Iterable<Json> list(String key) => (raw[key] as List? ?? const []).map((e) => (e as Map).cast<String, dynamic>());
  final imported = {
    for (final o in list('operators'))
      if (o['source'] == 'import') o['id'],
  };
  return {
    for (final s in [...list('subscriptions'), ...list('follow_notices')])
      if (s['feed_key'] != null || imported.contains(s['operator_id'])) ...[
        ?(s['operator_id'] as String?),
        ?(s['feed_key'] as String?),
      ],
    for (final r in (raw['public_routes'] as List? ?? const []))
      if (r is Map) ...[
        if (r['route_ref'] != null) ...[
          ?(r['operator_id'] as String?),
          (r['route_ref'] as String).split(':').first,
        ],
      ] else if (r is String && r.contains(':'))
        r.split(':').first,
  };
}

/// [raw] (as `fetchCatalog` returns it) with the imported operators' rows
/// replaced by the area files' in [index] (ids are refs and feed keys), and
/// the device's follows, notices and joins of them by ref.
///
/// Only the database rows of operators an area file covers are dropped
/// (they are still there until server#175), so an imported route is in the
/// catalog once. A feed without a key yet has row ids in its file too, and
/// is matched by them. A route whose area file is not on the phone yet is
/// left out until it is.
Json withAreaTimetables(Json raw, AreaIndex index) {
  List<Json> list(String key) => [
    for (final e in (raw[key] as List? ?? const [])) (e as Map).cast<String, dynamic>(),
  ];
  // Database rows of imported operators the area files cover, to drop.
  final importedRows = {
    for (final o in list('operators'))
      if (o['source'] == 'import' && index.rowIds.contains(o['id'])) o['id'] as String,
  };

  final subscriptions = [for (final s in list('subscriptions')) _subscriptionByRef(s, index)];
  final notices = [for (final n in list('follow_notices')) _noticeByRef(n)];
  final publicRoutes = [
    for (final r in (raw['public_routes'] as List? ?? const []))
      ?(r is Map ? (r['route_ref'] ?? r['route_id']) as String? : r as String?),
  ];

  // Imported routes the device has: joined, followed, at a followed stop,
  // of a followed trip, and at a stop a notice offers instead.
  final wanted = <String>{
    ...publicRoutes,
    for (final s in subscriptions) ...[
      for (final r in (s['subscription_route'] as List? ?? const [])) ?((r as Map)['route_id'] as String?),
      if (s['stop_id'] is String) ...index.routesAt(s['stop_id'] as String),
      if (s['trip_id'] is String) ?index.routeOfTrip(s['trip_id'] as String),
    ],
    for (final n in notices)
      if (n['nearby_stop_id'] is String) ...index.routesAt(n['nearby_stop_id'] as String),
  };

  // A route added from a link to an earlier edition of its line: with the
  // one that runs now.
  for (final id in wanted.toList()) {
    wanted.addAll([for (final e in index.editionsOf(id)) e.routeId]);
  }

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
    routes.add(_routeJson(area, at.index, op, calendars, index.editionsOf(ref)));
  }

  return {
    ...raw,
    'operators': [
      for (final o in list('operators'))
        if (!importedRows.contains(o['id']) && !operators.containsKey(o['id'])) o,
      ...operators.values,
    ],
    'routes': [
      for (final r in list('routes'))
        if (!importedRows.contains(r['operator_id']) && index.routes[r['id']] == null) r,
      ...routes,
    ],
    'calendars': [
      for (final c in list('calendars'))
        if (!importedRows.contains(c['operator_id']) && !operators.containsKey(c['operator_id'])) c,
      ...calendars.values,
    ],
    'subscriptions': subscriptions,
    'follow_notices': notices,
    'public_routes': publicRoutes,
  };
}

/// A follow of an imported stop by its refs (the server sets them,
/// server#174), with its stop name from the area file. Office follows, and
/// those of a feed without a key yet, keep their row ids.
Json _subscriptionByRef(Json s, AreaIndex index) {
  final feedKey = s['feed_key'];
  final byRef = feedKey is String && s['stop_ref'] is String;
  final mapped = !byRef
      ? s
      : {
          ...s,
          'operator_id': feedKey,
          'stop_id': s['stop_ref'],
          'trip_id': s['trip_ref'] ?? s['trip_id'],
          'subscription_route': [
            for (final r in (s['subscription_route'] as List? ?? const []))
              if (r is Map) {'route_id': r['route_ref'] ?? r['route_id']},
          ],
        };
  final stopId = mapped['stop_id'];
  final stop = stopId is String ? index.stop(stopId) : null;
  return stop == null ? mapped : {...mapped, 'stop': {'name': stop.name.i18n.values}};
}

/// A notice about an imported follow by the refs written with it.
Json _noticeByRef(Json n) {
  final feedKey = n['feed_key'];
  if (feedKey is! String) return n;
  return {
    ...n,
    'operator_id': feedKey,
    'stop_id': n['stop_ref'] ?? n['stop_id'],
    'trip_id': n['trip_ref'] ?? n['trip_id'],
    'route_ids': [
      for (final r in (n['route_refs'] as List? ?? n['route_ids'] as List? ?? const []))
        if (r is String) r,
    ],
    'nearby_stop_id': n['nearby_stop_ref'] ?? n['nearby_stop_id'],
  };
}

/// The catalog operator of feed key [id] in [index], or null.
Json? areaOperatorJson(AreaIndex index, String id) {
  final at = index.operators[id];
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
  'publisher_realtime': op.publisherRealtime,
  'operator_link': const <Json>[],
};

/// Route [r] of [area] as a catalog route: its patterns with their stops
/// and trips; the calendars its trips use go to [calendars].
Json _routeJson(
  AreaData area,
  int r,
  AreaOperator op,
  Map<String, Json> calendars,
  List<Edition> editions,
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
    final first = area.stops[pattern.stops.first].name;
    final last = area.stops[pattern.stops.last].name;
    patterns.add({
      'id': '${route.id}~${k++}',
      // As the importer named them: first stop → last stop.
      'name': '${first.ja} → ${last.ja}',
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
    if (editions.isNotEmpty)
      'editions': [
        for (final e in editions) {'route_id': e.routeId, 'first': formatDate(e.first), 'last': formatDate(e.last)},
      ],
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
