import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/api.dart';
import '../data/live_api.dart';
import '../data/models.dart';
import 'catalog_delta.dart';
import 'refresh_queue.dart';
import 'service_days.dart';

/// Keeps the catalog current without reloading it on a timer
/// (rider-app#148, server#253). Part of `AppState`.
///
/// The app holds, with its catalog, the version of each part (`timetable`,
/// `places`, `posts`) of each Office operator that its copy matches, and
/// the hashes of its own access, trips and follows (`me`). The topic stream
/// tells the current ones (on connecting and when they move); where they
/// differ, [run] reads only what changed (`rpc/catalog_changes`, then the
/// changed rows by id), or the whole catalog when the server's log cannot
/// tell.
///
/// Stored in the catalog JSON (and so in the phone's cache):
/// `catalog_versions` ({operator: {part: n}}), `me_hashes`, `catalog_at`
/// (the last full load), and `posts_pending` (posts listed as changed that
/// did not come back: published for later, see [pendingEvery]).
/// What [CatalogUpdates.beforeFullLoad] read: the versions by operator,
/// the operators asked, and the `me` hashes.
typedef PreLoad = ({Map<String, Map<String, int>> versions, Set<String> asked, Map<String, String> me});

class CatalogUpdates {
  CatalogUpdates({required this.api, required this.engine, required this.clock, required this.request});

  final BuspilotApi api;
  final EngineLive? engine;
  final DateTime Function() clock;

  /// Asks the app for a refresh of at least this level.
  final void Function(RefreshLevel level) request;

  /// Ids per read of changed rows, to keep URLs short.
  static const chunk = 100;

  /// A post listed as changed that the device may not read (yet) is asked
  /// for again this often while the app is used, for up to
  /// [pendingFor]: a post published for a later time becomes visible
  /// without any change the server reports (until server#256).
  static const pendingEvery = Duration(minutes: 15);
  static const pendingFor = Duration(days: 7);
  static const maxPending = 100;

  /// A part found without a held version right after a full load (the
  /// engine did not answer before it) is taken as loaded at the version
  /// the stream tells, not loaded again.
  static const adoptAfterLoad = Duration(minutes: 1);

  /// The versions and hashes the engine told last.
  final Map<String, Map<String, int>> _latest = {};
  Map<String, String> _latestMe = const {};

  /// Delta reads that failed in a row, and when to try again.
  int _failures = 0;
  DateTime? _retryAt;

  /// After this many failed delta reads in a row the catalog is read whole.
  static const maxFailures = 3;

  /// Forgets what the engine told ("delete my data").
  void clear() {
    _latest.clear();
    _latestMe = const {};
    _failures = 0;
    _retryAt = null;
  }

  bool get _waiting {
    final at = _retryAt;
    return at != null && clock().isBefore(at);
  }

  /// A delta read ([run]) failed: tried again after 1, then 2 minutes (the
  /// live state is read meanwhile); true: the catalog is to be read whole
  /// now instead.
  bool failed() {
    _failures++;
    if (_failures >= maxFailures) {
      _failures = 0;
      _retryAt = null;
      return true;
    }
    _retryAt = clock().add(Duration(minutes: 1 << (_failures - 1)));
    return false;
  }

  static Map<String, Map<String, int>> heldVersions(Json json) => {
    for (final e in (json['catalog_versions'] as Map? ?? const {}).entries)
      '${e.key}': ?parseCatalogVersions(e.value),
  };

  static Map<String, String>? heldMe(Json json) => (json['me_hashes'] as Map?)?.cast<String, String>();

  static DateTime? loadedAt(Json json) => DateTime.tryParse(json['catalog_at'] as String? ?? '');

  /// The Office operators of the catalog [json]: imported ones (by ref, or
  /// a row with `source: import`) have no versions.
  static List<String> officeOperators(Json json) => [
    for (final o in json['operators'] as List? ?? const [])
      if (o is Map && o['id'] is String && !isImportedId(o['id'] as String) && o['source'] != 'import')
        (o['id'] as String).toLowerCase(),
  ];

  /// Whether the cached [json] can be brought up to date by deltas at start
  /// instead of a full load: it was fully loaded less than [maxAge] ago and
  /// holds the versions of all its Office operators and the `me` hashes.
  bool canCatchUp(Json json, Duration maxAge) {
    if (engine == null) return false;
    final at = loadedAt(json), now = clock();
    if (at == null || now.isBefore(at) || now.difference(at) >= maxAge) return false;
    final held = heldVersions(json);
    return heldMe(json) != null && officeOperators(json).every((op) => held[op]?.length == catalogParts.length);
  }

  /// The stream told [operatorId]'s versions.
  void operatorVersions(String operatorId, Map<String, int> versions, Catalog catalog) {
    final op = operatorId.toLowerCase();
    _latest[op] = Map.of(versions);
    // After a failed read: the poll asks again once it is time ([due]).
    if (_moved(catalog.json, op) && !_waiting) request(RefreshLevel.delta);
  }

  bool _moved(Json json, String op) {
    if (!officeOperators(json).contains(op)) return false;
    final held = heldVersions(json)[op];
    final latest = _latest[op] ?? const {};
    return latest.entries.any((e) => held?[e.key] != e.value);
  }

  /// The stream told the device's own hashes. The first ever are taken as
  /// they are (the catalog was just loaded): true, and [catalog]'s JSON
  /// holds them now (to be stored).
  bool me(Map<String, String> hashes, Catalog catalog) {
    _latestMe = Map.of(hashes);
    final held = heldMe(catalog.json);
    if (held == null) {
      catalog.json['me_hashes'] = Map.of(hashes);
      return true;
    }
    final moved = {
      for (final e in hashes.entries)
        if (held[e.key] != e.value) e.key,
    };
    if (moved.contains('access')) {
      // Which routes, stops and posts the device may read changed.
      request(RefreshLevel.catalog);
    } else if (moved.isNotEmpty && !_waiting) {
      request(RefreshLevel.delta);
    }
    return false;
  }

  /// Whether [run] has work: versions or hashes moved, or pending posts are
  /// due.
  bool due(Catalog catalog) {
    if (_waiting) return false;
    final json = catalog.json;
    final held = heldMe(json);
    if (held != null && _latestMe.entries.any((e) => held[e.key] != e.value)) return true;
    if (_latest.keys.any((op) => _moved(json, op))) return true;
    return _pendingDue(json);
  }

  bool _pendingDue(Json json) {
    if ((json['posts_pending'] as Map? ?? const {}).isEmpty) return false;
    final at = DateTime.tryParse(json['posts_checked_at'] as String? ?? ''), now = clock();
    return at == null || now.isBefore(at) || now.difference(at) >= pendingEvery;
  }

  /// Before a full load: the versions to store with it, read first so that
  /// a change during the load comes again as a delta (README "Delta
  /// reads"), for every Office operator the device may see now (so also
  /// one it is about to see for the first time); from the engine, else as
  /// the stream told them. And the `me` hashes as they are now.
  Future<PreLoad> beforeFullLoad(Catalog previous) async {
    final me = Map.of(_latestMe);
    final known = {for (final e in _latest.entries) e.key: Map.of(e.value)};
    final ops = {...officeOperators(previous.json), ..._latest.keys};
    if (engine == null) return (versions: known, asked: ops, me: me);
    try {
      for (final id in await api.fetchOfficeOperatorIds()) {
        if (!isImportedId(id)) ops.add(id.toLowerCase());
      }
    } catch (e) {
      debugPrint('Operators not read: $e');
    }
    if (ops.isNotEmpty) {
      try {
        known.addAll(await engine!.catalogVersions(ops.toList()..sort()));
      } catch (e) {
        debugPrint('Catalog versions not read: $e');
      }
    }
    return (versions: known, asked: ops, me: me);
  }

  /// [json] of a full load with what it matches: the versions and `me`
  /// hashes of [before] (none told yet: the next ones are taken as they
  /// are), and
  /// the time. `again`: an operator came that was not asked before the
  /// load (the device joined it meanwhile); its version is not known from
  /// before the load, so the catalog is to be read once more.
  ({Json json, bool again}) afterFullLoad(Json json, PreLoad before) {
    final ops = officeOperators(json);
    return (
      json: {
        ...json,
        'catalog_versions': {
          for (final op in ops)
            if (before.asked.contains(op)) op: ?before.versions[op],
        },
        // Told only during the load: not known to match it; held empty, so
        // the next hashes read it again.
        if (before.me.isNotEmpty)
          'me_hashes': Map.of(before.me)
        else if (_latestMe.isNotEmpty)
          'me_hashes': <String, String>{},
        'catalog_at': clock().toUtc().toIso8601String(),
      },
      again: engine != null && ops.any((op) => !before.asked.contains(op)),
    );
  }

  /// Brings [catalog] up to date where the stream told of changes: the
  /// changed rows of each moved part, the follows, and pending posts.
  /// `json` is the new catalog JSON (null: nothing changed); `full`: the
  /// catalog is to be read whole instead; `trips`: which trips exist is to
  /// be read again (the device's tours changed); `read`: something was read.
  /// Throws when a read fails (then [failed]).
  Future<({Json? json, bool full, bool trips, bool read})> run(Catalog catalog) async {
    final result = await _run(catalog);
    _failures = 0;
    _retryAt = null;
    return result;
  }

  Future<({Json? json, bool full, bool trips, bool read})> _run(Catalog catalog) async {
    final held = heldMe(catalog.json);
    final moved = {
      if (held != null)
        for (final e in _latestMe.entries)
          if (held[e.key] != e.value) e.key,
    };
    if (moved.contains('access')) return (json: null, full: true, trips: false, read: false);
    Json? json;
    Json copy() => json ??= (jsonDecode(jsonEncode(catalog.json)) as Map).cast<String, dynamic>();
    var read = false;
    var follows = moved.contains('follows');
    var network = false, calendars = false, holidays = false;
    final versions = heldVersions(catalog.json);
    final now = clock();
    final loaded = loadedAt(catalog.json);
    final recent = loaded != null && !now.isBefore(loaded) && now.difference(loaded) < adoptAfterLoad;

    // Posts pending from earlier runs first: those this run finds not
    // returned are asked again only after [pendingEvery].
    if (_pendingDue(catalog.json)) {
      read = true;
      await _recheckPending(copy(), now);
    }

    for (final op in officeOperators(catalog.json)) {
      final latest = _latest[op];
      if (latest == null) continue;
      for (final part in catalogParts) {
        final want = latest[part];
        final have = versions[op]?[part];
        if (want == null || want == have) continue;
        if (have == null) {
          // Loaded without knowing the version (the engine did not answer).
          if (recent) {
            (versions[op] ??= {})[part] = want;
            copy();
            continue;
          }
          return (json: null, full: true, trips: false, read: read);
        }
        final changes = CatalogChanges.parse(
          await api.catalogChanges(operatorId: op, part: part, since: have),
        );
        read = true;
        // Not visible any more (null), or the log cannot tell: all again.
        if (changes == null || changes.reset || changes.size > maxDeltaRows) {
          return (json: null, full: true, trips: false, read: read);
        }
        final effect = await applyDelta(copy(), operatorId: op, part: part, changes: changes, read: _read);
        if (effect.full) return (json: null, full: true, trips: false, read: read);
        network |= effect.network;
        calendars |= effect.calendars;
        holidays |= effect.holidays;
        _addPending(copy(), effect.postsNotReturned, now);
        (versions[op] ??= {})[part] = changes.version;
        latest[part] = changes.version;
      }
    }

    // A route, stop or trip staff removed ends follows by cascade; those
    // changes are not in `me` (README "Topic stream").
    if (follows || network) {
      final f = await api.fetchFollows();
      read = true;
      copy()
        ..['subscriptions'] = f['subscriptions'] ?? const []
        ..['follow_notices'] = f['follow_notices'] ?? const [];
      follows = true;
    }
    final out = json;
    if (out == null) {
      _settleMe(catalog.json, moved);
      return (json: null, full: false, trips: moved.contains('trips'), read: read);
    }
    out['catalog_versions'] = versions;
    // Operators and calendars no route of the device uses any more go.
    var result = visibleCatalog(out);
    if (network || calendars || holidays) {
      // Holidays: the server's service days again, whatever the key says.
      final days = await serviceDaysFor(result, previous: holidays ? const {} : catalog.json, api: api, clock: clock);
      result = {...result, ...days};
    }
    _settleMe(result, moved);
    return (json: result, full: false, trips: moved.contains('trips'), read: read);
  }

  /// The hashes in [moved] are handled: held as the stream told them.
  void _settleMe(Json json, Set<String> moved) {
    if (moved.isEmpty) return;
    json['me_hashes'] = {...?heldMe(json), for (final k in moved) k: ?_latestMe[k]};
  }

  void _addPending(Json json, Set<String> ids, DateTime now) {
    if (ids.isEmpty) return;
    final pending = {...(json['posts_pending'] as Map? ?? const {}).cast<String, dynamic>()};
    for (final id in ids) {
      pending[id] = now.toUtc().toIso8601String();
    }
    // The newest at most.
    final keep = pending.entries.toList()..sort((a, b) => '${b.value}'.compareTo('${a.value}'));
    json['posts_pending'] = {for (final e in keep.take(maxPending)) e.key: e.value};
    json['posts_checked_at'] = now.toUtc().toIso8601String();
  }

  /// Asks for the pending posts again; those that come back are shown,
  /// those older than [pendingFor] are given up.
  Future<void> _recheckPending(Json json, DateTime now) async {
    final pending = (json['posts_pending'] as Map? ?? const {}).cast<String, dynamic>();
    final ids = [
      for (final e in pending.entries)
        if (DateTime.tryParse('${e.value}') case final at? when now.difference(at) < pendingFor) e.key,
    ];
    final fetched = ids.isEmpty ? const <Json>[] : await _read(CatalogRows.posts, ids);
    final back = {for (final p in fetched) p['id']};
    setPosts(json, [
      for (final p in json['posts'] as List? ?? const [])
        if (p is Map && !back.contains(p['id'])) p.cast<String, dynamic>(),
      ...fetched,
    ]);
    json['posts_pending'] = {
      for (final id in ids)
        if (!back.contains(id)) id: pending[id],
    };
    json['posts_checked_at'] = now.toUtc().toIso8601String();
  }

  /// [ids] read in chunks of [chunk].
  Future<List<Json>> _read(CatalogRows rows, List<String> ids) async {
    final unique = ids.toSet().toList();
    final out = <Json>[];
    for (var i = 0; i < unique.length; i += chunk) {
      out.addAll(await api.fetchCatalogRows(rows, unique.sublist(i, i + chunk > unique.length ? unique.length : i + chunk)));
    }
    return out;
  }
}
