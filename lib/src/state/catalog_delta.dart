import '../data/api.dart';
import '../data/models.dart';

/// One answer of `rpc/catalog_changes` (server#253): what changed in one
/// part of an operator's catalog since the version the app holds.
class CatalogChanges {
  const CatalogChanges({
    required this.version,
    this.reset = false,
    this.holidays = false,
    this.changed = const {},
    this.deleted = const {},
  });

  /// The part's version now.
  final int version;

  /// The server's log cannot tell: the part is loaded again.
  final bool reset;

  /// National holidays changed: the service days are loaded again.
  final bool holidays;

  /// Ids by table, in their latest state (`pattern_stop`: pattern ids).
  final Map<String, List<String>> changed;
  final Map<String, List<String>> deleted;

  /// Null when [json] is not an answer (the operator is not visible).
  static CatalogChanges? parse(Object? json) {
    if (json is! Map || json['version'] is! num) return null;
    Map<String, List<String>> ids(Object? m) => {
      if (m is Map)
        for (final e in m.entries)
          if (e.value is List) '${e.key}': [for (final id in e.value as List) if (id is String) id],
    };
    return CatalogChanges(
      version: (json['version'] as num).toInt(),
      reset: json['reset'] == true,
      holidays: json['holidays'] == true,
      changed: ids(json['changed']),
      deleted: ids(json['deleted']),
    );
  }

  List<String> changedIn(String table) => changed[table] ?? const [];

  /// Changed and deleted ids of [table].
  Set<String> touched(String table) => {...?changed[table], ...?deleted[table]};

  int get size => [...changed.values, ...deleted.values].fold(0, (n, l) => n + l.length);
}

/// Reads rows by id (chunked by the caller).
typedef RowReader = Future<List<Json>> Function(CatalogRows rows, List<String> ids);

/// What applying a delta did to the catalog.
class DeltaEffect {
  /// The operator itself is gone for this device: the catalog is read again.
  bool full = false;

  /// Routes, patterns, stops or trips changed: follows may have ended by
  /// cascade (README "Topic stream", `me`), and the service days may be
  /// due.
  bool network = false;

  /// Calendars changed or national holidays did: the service days again.
  bool calendars = false;
  bool holidays = false;

  /// Post ids that were listed as changed but did not come back (not
  /// published yet, for another audience, or unpublished).
  final Set<String> postsNotReturned = {};
}

/// More changed rows than this in one part: the part is loaded again
/// instead (fewer, larger reads).
const maxDeltaRows = 500;

List<Json> _list(Json json, String key) => [
  for (final e in json[key] as List? ?? const [])
    if (e is Map) e.cast<String, dynamic>(),
];

List<Json> _nested(Json json, String key) => _list(json, key);

/// Applies [changes] of [part] of operator [operatorId] to [json] (a copy
/// of the catalog JSON, changed in place), reading the changed rows with
/// [read]: rows that come back replace the app's, rows deleted or not
/// returned (no longer visible to this device) are dropped.
Future<DeltaEffect> applyDelta(
  Json json, {
  required String operatorId,
  required String part,
  required CatalogChanges changes,
  required RowReader read,
}) async {
  final effect = DeltaEffect();
  switch (part) {
    case 'posts':
      await _posts(json, changes, read, effect);
    case 'places':
      await _places(json, operatorId, changes, read, effect);
    case 'timetable':
      await _timetable(json, operatorId, changes, read, effect);
  }
  return effect;
}

/// The device's own posts, as [BuspilotApi.fetchCatalog] asks for them:
/// of operators it is a member of, or of its routes.
bool _ownPost(Json json, Json post) {
  final members = {
    for (final m in _list(json, 'memberships'))
      if (m['revoked_at'] == null) m['operator_id'],
  };
  final routes = {for (final r in _list(json, 'routes')) r['id']};
  return members.contains(post['operator_id']) || routes.contains(post['route_id']);
}

/// Newest first, at most 100 (as the full read).
void setPosts(Json json, Iterable<Json> posts) {
  final list = [
    for (final p in posts)
      if (p['published_at'] is String && _ownPost(json, p)) p,
  ]..sort((a, b) => (b['published_at'] as String).compareTo(a['published_at'] as String));
  json['posts'] = list.take(100).toList();
}

Future<void> _posts(Json json, CatalogChanges c, RowReader read, DeltaEffect effect) async {
  final touched = c.touched('post');
  if (touched.isEmpty) return;
  final fetched = await read(CatalogRows.posts, c.changedIn('post'));
  final back = {for (final p in fetched) p['id']};
  effect.postsNotReturned.addAll(c.changedIn('post').where((id) => !back.contains(id)));
  setPosts(json, [
    for (final p in _list(json, 'posts'))
      if (!touched.contains(p['id'])) p,
    ...fetched,
  ]);
}

Future<void> _places(Json json, String operatorId, CatalogChanges c, RowReader read, DeltaEffect effect) async {
  if (c.touched('operator').isNotEmpty || c.touched('operator_link').isNotEmpty) {
    final rows = c.deleted.containsKey('operator') ? const <Json>[] : await read(CatalogRows.operators, [operatorId]);
    if (rows.isEmpty) {
      effect.full = true;
      return;
    }
    json['operators'] = [
      for (final o in _list(json, 'operators')) o['id'] == operatorId ? rows.first : o,
    ];
  }
  final routes = c.touched('route');
  if (routes.isNotEmpty) {
    effect.network = true;
    // Through rpc/my_routes: a route that is not the device's any more (or
    // not visible) does not come back.
    final fetched = await read(CatalogRows.routes, c.changedIn('route'));
    final back = {for (final r in fetched) r['id']};
    json['routes'] = [
      for (final r in _list(json, 'routes'))
        if (!routes.contains(r['id'])) r,
      ...fetched,
    ];
    // Posts of a route the device no longer has go with it.
    final gone = routes.difference(back);
    if (gone.isNotEmpty) setPosts(json, _list(json, 'posts'));
  }
  final stops = c.changedIn('stop');
  if (stops.isNotEmpty) {
    effect.network = true;
    // A stop's name is in the patterns' stops; a stop taken off a pattern
    // comes as a change of the pattern's stops (timetable).
    final names = {for (final s in await read(CatalogRows.stops, stops)) s['id']: s['name']};
    for (final p in _patterns(json)) {
      for (final ps in _nested(p, 'pattern_stop')) {
        if (names.containsKey(ps['stop_id'])) ps['stop'] = {'name': names[ps['stop_id']]};
      }
    }
  }
}

/// Every pattern of the catalog's routes (of [operatorId]'s), the maps
/// themselves.
Iterable<Json> _patterns(Json json, {String? operatorId}) sync* {
  for (final r in json['routes'] as List? ?? const []) {
    if (r is! Map || (operatorId != null && r['operator_id'] != operatorId)) continue;
    for (final p in r['trip_pattern'] as List? ?? const []) {
      if (p is Map<String, dynamic>) yield p;
    }
  }
}

Future<void> _timetable(Json json, String operatorId, CatalogChanges c, RowReader read, DeltaEffect effect) async {
  effect.holidays = c.holidays;
  final patterns = c.touched('trip_pattern');
  if (patterns.isNotEmpty) {
    effect.network = true;
    final fetched = await read(CatalogRows.patterns, c.changedIn('trip_pattern'));
    for (final r in json['routes'] as List? ?? const []) {
      if (r is! Map) continue;
      r['trip_pattern'] = [
        for (final p in r['trip_pattern'] as List? ?? const [])
          if (p is Map && !patterns.contains(p['id'])) p,
        for (final p in fetched)
          if (p['route_id'] == r['id']) p,
      ];
    }
  }
  final stopsOf = c.touched('pattern_stop').difference(patterns);
  if (stopsOf.isNotEmpty) {
    effect.network = true;
    final known = [
      for (final p in _patterns(json))
        if (stopsOf.contains(p['id'])) p['id'] as String,
    ];
    final rows = await read(CatalogRows.patternStops, known);
    for (final p in _patterns(json)) {
      if (!stopsOf.contains(p['id'])) continue;
      p['pattern_stop'] = [
        for (final s in rows)
          if (s['pattern_id'] == p['id']) s,
      ];
    }
  }
  final trips = c.touched('trip');
  if (trips.isNotEmpty) {
    effect.network = true;
    final fetched = await read(CatalogRows.trips, c.changedIn('trip'));
    for (final p in _patterns(json)) {
      p['trip'] = [
        for (final t in p['trip'] as List? ?? const [])
          if (t is Map && !trips.contains(t['id'])) t,
        for (final t in fetched)
          if (t['pattern_id'] == p['id']) t,
      ];
    }
  }
  // A calendar the timetable now uses that the app dropped as unused, or a
  // changed calendar or exception: the operator's calendars again (a few).
  final calendarIds = {for (final c in _list(json, 'calendars')) c['id']};
  final missing =
      (trips.isNotEmpty || patterns.isNotEmpty) &&
      _patterns(json, operatorId: operatorId).any(
        (p) => (p['trip'] as List? ?? const []).any((t) => t is Map && !calendarIds.contains(t['service_calendar_id'])),
      );
  if (c.touched('service_calendar').isNotEmpty || c.touched('calendar_exception').isNotEmpty || missing) {
    effect.calendars = true;
    final rows = await read(CatalogRows.calendars, [operatorId]);
    json['calendars'] = [
      for (final cal in _list(json, 'calendars'))
        if (cal['operator_id'] != operatorId) cal,
      ...rows,
    ];
  }
}
