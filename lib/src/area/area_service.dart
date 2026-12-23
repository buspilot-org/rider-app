// Downloads and keeps the public area files (server#95) on the phone.
//
// The app asks for the catalogue (with If-None-Match), and downloads the
// files of the areas the rider uses (rider-app#144), each only when its
// version changed. A file's address never changes its
// content, so a stored version is never fetched again. No request carries
// anything about the rider: no position, no search, no token. Which areas
// are near the rider is worked out on the phone (prefectures.dart); the
// server sees only which files are downloaded.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../data/ewkb.dart' show LngLat;
import '../data/models.dart' show I18nText, Json, parseDate;
import 'area_catalog.dart' show AreaIndex;
import 'area_data.dart';
import 'area_search.dart';
import 'prefectures.dart';

/// One operator in the catalogue (enough for the data page).
class CatalogueOperator {
  const CatalogueOperator({
    required this.id,
    required this.name,
    required this.realtime,
    required this.attribution,
    this.feedKey,
  });

  factory CatalogueOperator.fromJson(Json json) => CatalogueOperator(
    id: json['id'] as String,
    name: I18nText.fromJson(json['name']),
    realtime: json['realtime'] == true,
    attribution: Attribution.fromJson(json['attribution']),
    feedKey: json['feedKey'] as String?,
  );

  /// Its row id.
  final String id;

  /// Its feed key, which refs start with; null from a server that does not
  /// name it in the catalogue yet.
  final String? feedKey;
  final I18nText name;
  final bool realtime;
  final Attribution attribution;
}

class AreaInfo {
  const AreaInfo({
    required this.id,
    required this.name,
    required this.version,
    required this.url,
    this.bytes,
    this.validFrom,
    this.validTo,
    this.operators = const [],
  });

  factory AreaInfo.fromJson(Json json) => AreaInfo(
    id: json['id'] as String,
    name: I18nText.fromJson(json['name']),
    version: json['version'] as String,
    url: json['url'] as String,
    bytes: json['bytes'] as int?,
    validFrom: json['validFrom'] is String ? parseDate(json['validFrom'] as String) : null,
    validTo: json['validTo'] is String ? parseDate(json['validTo'] as String) : null,
    operators: [for (final o in json['operators'] as List? ?? const []) CatalogueOperator.fromJson((o as Map).cast())],
  );

  final String id;
  final I18nText name;
  final String version;

  /// Relative to the engine address.
  final String url;
  final int? bytes;
  final DateTime? validFrom;
  final DateTime? validTo;
  final List<CatalogueOperator> operators;
}

class AreaCatalogue {
  const AreaCatalogue({required this.areas, required this.credit});

  /// Throws [FormatException] for a catalogue this app does not read.
  factory AreaCatalogue.fromJson(Json json) {
    if (json['v'] != areaFormatVersion) throw FormatException('area catalogue v${json['v']}');
    try {
      return AreaCatalogue(
        areas: [for (final a in json['areas'] as List? ?? const []) AreaInfo.fromJson((a as Map).cast())],
        credit: AreaCredit.fromJson(json),
      );
    } on TypeError catch (e) {
      throw FormatException('area catalogue: $e');
    }
  }

  final List<AreaInfo> areas;
  final AreaCredit credit;
}

/// The catalogue answer: `body` null means 304 (unchanged).
typedef CatalogueAnswer = ({String? body, String? etag});

/// An area file answered 404: the catalogue is older than the file list.
class AreaFileGone implements Exception {
  const AreaFileGone(this.url);
  final String url;
  @override
  String toString() => 'AreaFileGone($url)';
}

/// Where area data comes from (the engine's public endpoints).
abstract class AreaSource {
  Future<CatalogueAnswer> fetchCatalogue({String? etag});

  /// The area file's text (decompressed).
  Future<String> fetchAreaFile(String url);
}

class HttpAreaSource implements AreaSource {
  HttpAreaSource({required this.baseUrl, http.Client? client}) : _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;

  Uri _uri(String path) => Uri.parse(baseUrl).resolve(path);

  @override
  Future<CatalogueAnswer> fetchCatalogue({String? etag}) async {
    final r = await _client
        .get(_uri('/v1/public/areas'), headers: {'If-None-Match': ?etag})
        .timeout(const Duration(seconds: 20));
    if (r.statusCode == 304) return (body: null, etag: etag);
    if (r.statusCode != 200) throw HttpException('area catalogue: ${r.statusCode}');
    return (body: utf8.decode(r.bodyBytes), etag: r.headers['etag']);
  }

  @override
  Future<String> fetchAreaFile(String url) async {
    final r = await _client.get(_uri(url)).timeout(const Duration(seconds: 60));
    if (r.statusCode == 404) throw AreaFileGone(url);
    if (r.statusCode != 200) throw HttpException('area file: ${r.statusCode}');
    return utf8.decode(r.bodyBytes);
  }
}

/// Area files and the catalogue on the phone.
abstract class AreaCache {
  Future<({String body, String? etag})?> readCatalogue();
  Future<void> writeCatalogue(String body, String? etag);
  Future<String?> readFile(String areaId, String version);
  Future<void> writeFile(String areaId, String version, String body);

  /// Which areas the phone keeps ([Areas]), as text; null: never written.
  Future<String?> readKept();
  Future<void> writeKept(String body);

  /// Deletes every stored area file except [keep] (`<area id>@<version>`).
  Future<void> prune(Set<String> keep);
  Future<void> clear();
}

/// Files in the app's support directory (`areas/`), not shared with other
/// apps. On Android they stay out of backups and device-to-device transfer
/// because the app turns both off for all its data (`AndroidManifest.xml`,
/// rider-app#161); on iOS the support directory is part of the phone's
/// backup.
class FileAreaCache implements AreaCache {
  FileAreaCache([Future<Directory> Function()? root]) : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;

  Future<Directory> _dir() async {
    final d = Directory('${(await _root()).path}/areas');
    if (!d.existsSync()) await d.create(recursive: true);
    return d;
  }

  static final _safe = RegExp(r'^[A-Za-z0-9_-]+$');

  Future<File?> _file(String areaId, String version) async {
    if (!_safe.hasMatch(areaId) || !_safe.hasMatch(version)) return null;
    return File('${(await _dir()).path}/$areaId@$version.json');
  }

  @override
  Future<({String body, String? etag})?> readCatalogue() async {
    final d = await _dir();
    final f = File('${d.path}/catalogue.json');
    if (!f.existsSync()) return null;
    final etag = File('${d.path}/catalogue.etag');
    return (body: await f.readAsString(), etag: etag.existsSync() ? await etag.readAsString() : null);
  }

  @override
  Future<void> writeCatalogue(String body, String? etag) async {
    final d = await _dir();
    await _atomicWrite(File('${d.path}/catalogue.json'), body);
    final e = File('${d.path}/catalogue.etag');
    if (etag == null) {
      if (e.existsSync()) await e.delete();
    } else {
      await _atomicWrite(e, etag);
    }
  }

  @override
  Future<String?> readFile(String areaId, String version) async {
    final f = await _file(areaId, version);
    if (f == null || !f.existsSync()) return null;
    return f.readAsString();
  }

  @override
  Future<void> writeFile(String areaId, String version, String body) async {
    final f = await _file(areaId, version);
    if (f != null) await _atomicWrite(f, body);
  }

  @override
  Future<String?> readKept() async {
    final f = File('${(await _dir()).path}/kept.json');
    return f.existsSync() ? f.readAsString() : null;
  }

  @override
  Future<void> writeKept(String body) async => _atomicWrite(File('${(await _dir()).path}/kept.json'), body);

  @override
  Future<void> prune(Set<String> keep) async {
    final names = {for (final k in keep) '$k.json'};
    await for (final e in (await _dir()).list()) {
      final name = e.uri.pathSegments.last;
      if (e is File && name.contains('@') && !names.contains(name)) await e.delete();
    }
  }

  @override
  Future<void> clear() async {
    final d = await _dir();
    if (d.existsSync()) await d.delete(recursive: true);
  }

  /// Written in full or not at all: a half-written file is never read.
  static Future<void> _atomicWrite(File f, String body) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(body, flush: true);
    await tmp.rename(f.path);
  }
}

/// In memory, for tests and builds without an engine.
class MemoryAreaCache implements AreaCache {
  ({String body, String? etag})? catalogue;
  final files = <String, String>{};
  String? kept;

  @override
  Future<String?> readKept() async => kept;
  @override
  Future<void> writeKept(String body) async => kept = body;

  @override
  Future<({String body, String? etag})?> readCatalogue() async => catalogue;
  @override
  Future<void> writeCatalogue(String body, String? etag) async => catalogue = (body: body, etag: etag);
  @override
  Future<String?> readFile(String areaId, String version) async => files['$areaId@$version'];
  @override
  Future<void> writeFile(String areaId, String version, String body) async => files['$areaId@$version'] = body;
  @override
  Future<void> prune(Set<String> keep) async => files.removeWhere((k, _) => !keep.contains(k));

  @override
  Future<void> clear() async {
    catalogue = null;
    kept = null;
    files.clear();
  }
}

/// Decodes JSON text (the catalogue: small).
typedef JsonDecoder = Future<Json> Function(String text);

/// Parses an area file's text.
typedef AreaParser = Future<AreaData> Function(String text, String version);

Json _decode(String text) => (jsonDecode(text) as Map).cast<String, dynamic>();

Future<Json> decodeHere(String text) async => _decode(text);

/// Decodes and builds an area file off the UI thread: tens of thousands of
/// rows would otherwise stall the screen.
Future<AreaData> parseInIsolate(String text, String version) =>
    Isolate.run(() => AreaData.fromJson(_decode(text), version: version));

Future<AreaData> parseHere(String text, String version) async => AreaData.fromJson(_decode(text), version: version);

/// The areas on this phone: loaded from the cache at start, refreshed from
/// the catalogue. Only those the rider uses are downloaded and kept
/// (rider-app#144): the [chosen] ones (near the rider when they first looked
/// for a bus, or picked from the list) and those of the operators they
/// follow ([follow]).
class Areas extends ChangeNotifier {
  Areas({
    required AreaSource? source,
    required AreaCache cache,
    DateTime Function()? clock,
    JsonDecoder decode = decodeHere,
    AreaParser parse = parseInIsolate,
    Future<Prefectures> Function() prefectures = Prefectures.load,
  }) : _source = source, // ignore: prefer_initializing_formals
       _cache = cache, // ignore: prefer_initializing_formals
       _clock = clock ?? DateTime.now,
       _decode = decode, // ignore: prefer_initializing_formals
       _parse = parse, // ignore: prefer_initializing_formals
       _loadPrefectures = prefectures;

  /// No engine configured: no open data in this build.
  Areas.disabled() : this(source: null, cache: MemoryAreaCache());

  final AreaSource? _source;
  final AreaCache _cache;
  final DateTime Function() _clock;
  final JsonDecoder _decode;
  final AreaParser _parse;
  final Future<Prefectures> Function() _loadPrefectures;

  /// The catalogue answers with `max-age=300`: asking more often than that
  /// would only hit the cache in between.
  static const minInterval = Duration(minutes: 5);

  bool get enabled => _source != null;

  AreaCatalogue? catalogue;
  final Map<String, AreaData> _loaded = {};

  /// When the catalogue last answered (200 or 304).
  DateTime? checkedAt;

  /// The last check failed (offline, server, or an area did not arrive);
  /// the stored areas are used.
  bool checkFailed = false;
  bool syncing = false;
  Future<void>? _running;
  StopIndex? _index;

  /// Bumped by [clear]: a sync still running from before must not write.
  int _generation = 0;

  /// Loaded area files, sorted by id.
  List<AreaData> get areas => [for (final id in _loaded.keys.toList()..sort()) _loaded[id]!];

  AreaData? area(String id) => _loaded[id];

  /// The areas the rider looks for buses in, by id.
  Set<String> get chosen => Set.unmodifiable(_chosen);
  Set<String> _chosen = {};

  /// The operators whose timetables the catalog needs, by row id or feed
  /// key; null until [follow] was first told (an install from before
  /// rider-app#144: what is on the phone stays until then).
  Set<String>? _operators;

  /// Operators needed just now, before they are followed ([want]); one
  /// entry for each caller.
  List<String> _wanted = [];

  /// Areas the rider took off the list: not chosen again by [chooseNear].
  Set<String> _declined = {};

  /// The areas to keep changed while a sync ran.
  bool _keptChanged = false;

  /// Bus search has nothing to search yet: no chosen area is on the phone.
  bool get needsChoice =>
      enabled && (catalogue?.areas.isNotEmpty ?? false) && !_chosen.any(_loaded.containsKey);

  /// There are timetables to search, on the phone or to download.
  bool get available => _loaded.isNotEmpty || (enabled && (catalogue?.areas.isNotEmpty ?? false));

  /// A catalogue without feed keys does not say where a wanted feed is: look
  /// in one area after the other until it is found.
  bool get _looksEverywhere =>
      !catalogue!.areas.any((a) => a.operators.any((o) => o.feedKey != null)) &&
      _wanted.any((w) => !_loaded.values.any((a) => a.operators.any((o) => o.id == w || o.rowId == w)));

  bool _has(AreaInfo a, Iterable<String> operators) =>
      operators.isNotEmpty &&
      (a.operators.any((o) => operators.contains(o.id) || operators.contains(o.feedKey)) ||
          (_loaded[a.id]?.operators.any((o) => operators.contains(o.id) || operators.contains(o.rowId)) ?? false));

  /// Area [a] has timetables of operators the rider follows.
  bool isFollowed(AreaInfo a) => _has(a, _operators ?? const {});

  bool _keeps(AreaInfo a) =>
      _chosen.contains(a.id) ||
      (_operators == null ? _loaded.containsKey(a.id) : isFollowed(a)) ||
      _has(a, _wanted);

  /// The loaded areas the catalog is built from (those of followed
  /// operators), as `id@version`: another one means building it again; an
  /// area chosen only for search does not.
  String get followedKey => [
    for (final a in areas)
      if (_operators == null ||
          a.operators.any((o) => _operators!.contains(o.id) || _operators!.contains(o.rowId)))
        '${a.id}@${a.version}',
  ].join(',');

  /// Chooses the areas at and near [at] and downloads them; returns those
  /// the catalogue has (empty: no timetables near there yet). One the rider
  /// took off the list stays off, unless they are asked anew ([again]).
  Future<List<AreaInfo>> chooseNear(LngLat at, {bool again = false}) async {
    final Prefectures outlines;
    try {
      outlines = await (_prefectures ??= _loadPrefectures());
    } catch (e) {
      _prefectures = null;
      debugPrint('Prefecture outlines not read: $e');
      return const [];
    }
    final byId = {for (final a in catalogue?.areas ?? const <AreaInfo>[]) a.id: a};
    final near = [
      for (final id in outlines.near(at))
        if (again || !_declined.contains(id)) ?byId[id],
    ];
    unawaited(choose([for (final a in near) a.id]));
    return near;
  }

  Future<Prefectures>? _prefectures;

  /// Adds [ids] to the chosen areas and downloads what is missing.
  Future<void> choose(Iterable<String> ids) {
    final next = {..._chosen, ...ids};
    final same = next.length == _chosen.length;
    _declined = _declined.difference(next);
    if (same && next.every(_loaded.containsKey)) return Future.value();
    _chosen = next;
    return _keptSetChanged(write: !same);
  }

  /// Takes [id] off the chosen areas; its file goes unless the rider
  /// follows a stop there.
  Future<void> unchoose(String id) {
    if (!_chosen.contains(id)) return Future.value();
    _chosen = {..._chosen}..remove(id);
    _declined = {..._declined, id};
    return _keptSetChanged();
  }

  /// The operators (row ids or feed keys) of the rider's follows and public
  /// routes, as the server just told: their areas are kept too. [partial]:
  /// not all of them could be read, so none goes.
  void follow(Set<String> operators, {bool partial = false}) {
    if (!enabled) return;
    if (partial && _operators == null) return;
    final next = partial ? {..._operators!, ...operators} : operators;
    if (_operators != null && setEquals(next, _operators)) return;
    _operators = next;
    unawaited(_keptSetChanged());
  }

  /// Downloads the area of [operator] (a feed key) before it is followed: a
  /// public link to one of its stops. Kept until [release].
  Future<void> want(String operator) async {
    if (!enabled) return;
    _wanted = [..._wanted, operator];
    // What is stored first (it may be there), and what the start downloads.
    if (!_storedLoaded) await start();
    await _keptSetChanged(write: false);
  }

  /// The opposite of [want]: the area stays only if it is followed by now, or
  /// chosen.
  void release(String operator) {
    if (!_wanted.contains(operator)) return;
    _wanted = [..._wanted]..remove(operator);
    unawaited(_keptSetChanged(write: false));
  }

  Future<void> _keptSetChanged({bool write = true}) async {
    final gen = _generation;
    _keptChanged = true;
    notifyListeners();
    if (write) {
      while (_writing != null) {
        await _writing;
      }
      await (_writing = _writeKept(gen).whenComplete(() => _writing = null));
      if (gen != _generation) return;
    }
    // Before the start: it reads the catalogue and syncs itself.
    if (_storedLoaded) await sync(force: true);
  }

  /// One write after the other: two at once would mix in the file.
  Future<void>? _writing;

  Future<void> _writeKept(int gen) async {
    if (gen != _generation) return;
    try {
      await _cache.writeKept(
        jsonEncode({
          'chosen': _chosen.toList()..sort(),
          'declined': _declined.toList()..sort(),
          'operators': _operators?.toList(),
        }),
      );
    } catch (e) {
      debugPrint('Kept areas not stored: $e');
    }
    // "Delete my data" meanwhile: nothing of the rider's stays.
    if (gen != _generation) await _cache.clear();
  }

  /// The start has read what is stored.
  bool _storedLoaded = false;

  StopIndex get index => _index ??= StopIndex(areas);

  /// Where each imported operator, route, stop and trip is, by id
  /// (rider-app#127); built once per set of area files.
  AreaIndex get refIndex => _refIndex ??= AreaIndex(areas);
  AreaIndex? _refIndex;

  /// Completes once the area files stored on the phone are loaded (or
  /// there are none): the catalog is built from them.
  Future<void> get stored => enabled ? _stored.future : Future.value();
  bool get isStoredLoaded => !enabled || _stored.isCompleted;
  final _stored = Completer<void>();

  /// Loads what is stored, then checks for news. Once; later calls check
  /// again (at most every [minInterval]).
  Future<void> start() {
    if (!enabled) return Future.value();
    if (_starting case final running? when !_storedLoaded) return running;
    if (_starting != null) return sync();
    return _starting = _start();
  }

  Future<void>? _starting;

  Future<void> _start() async {
    final gen = _generation;
    AreaCatalogue? stored;
    try {
      final c = await _cache.readCatalogue();
      if (c != null) stored = AreaCatalogue.fromJson(await _decode(c.body));
    } catch (e) {
      // A damaged catalogue: ask the server in full.
      debugPrint('Stored area catalogue not read: $e');
    }
    try {
      if (await _cache.readKept() case final text?) {
        final kept = await _decode(text);
        if (gen == _generation) {
          _chosen = {..._chosen, ...(kept['chosen'] as List).cast<String>()};
          _declined = {...?(kept['declined'] as List?)?.cast<String>()}.difference(_chosen);
          _operators ??= (kept['operators'] as List?)?.cast<String>().toSet();
        }
      }
    } catch (e) {
      // Asked again when the rider looks for a bus.
      debugPrint('Kept areas not read: $e');
    }
    if (gen != _generation) return _storedDone();
    catalogue = stored;
    for (final a in stored?.areas ?? const <AreaInfo>[]) {
      if (_operators != null && !_keeps(a)) continue;
      try {
        final text = await _cache.readFile(a.id, a.version);
        if (text != null) {
          final data = await _parse(text, a.version);
          if (gen != _generation) return _storedDone();
          _put(data);
        }
      } catch (e) {
        // This one area is downloaded again; the others stay.
        debugPrint('Stored area ${a.id} not read: $e');
      }
    }
    _storedLoaded = true;
    _storedDone();
    notifyListeners();
    await sync(force: true);
  }

  void _storedDone() {
    if (!_stored.isCompleted) _stored.complete();
  }

  /// Checks the catalogue (at most every [minInterval] unless [force]) and
  /// downloads areas whose version changed.
  Future<void> sync({bool force = false}) {
    if (!enabled) return Future.value();
    final last = checkedAt;
    if (!force && last != null && _clock().difference(last) < minInterval) return Future.value();
    // A sync running now takes areas chosen meanwhile too.
    return _running ??= _syncAll().whenComplete(() => _running = null);
  }

  Future<void> _syncAll() async {
    final gen = _generation;
    do {
      _keptChanged = false;
      await _sync();
    } while (_keptChanged && gen == _generation);
  }

  Future<void> _sync() async {
    final gen = _generation;
    syncing = true;
    notifyListeners();
    var failed = false, gone = false;
    try {
      final stored = await _cache.readCatalogue();
      // Unchanged (304): the stored one; areas it names that are kept but
      // not here yet are downloaded all the same.
      var answer = await _source!.fetchCatalogue(etag: catalogue == null ? null : stored?.etag);
      if (answer.body == null && stored == null) answer = await _source.fetchCatalogue();
      final body = answer.body ?? stored!.body;
      final json = await _decode(body);
      final fresh = AreaCatalogue.fromJson(json);
      if (gen != _generation) return;
      catalogue = fresh;
      checkedAt = _clock();
      final wantedFirst = fresh.areas.where(_keeps).toList();
      for (final a in [...wantedFirst, ...fresh.areas.where((a) => !wantedFirst.contains(a))]) {
        if (_loaded[a.id]?.version == a.version || !(_keeps(a) || _looksEverywhere)) continue;
        try {
          var text = await _cache.readFile(a.id, a.version);
          final AreaData data;
          if (text == null) {
            text = await _source.fetchAreaFile(a.url);
            // Parsed before it is stored: a broken download is never kept.
            data = await _parse(text, a.version);
            if (gen != _generation) return;
            await _cache.writeFile(a.id, a.version, text);
          } else {
            data = await _parse(text, a.version);
          }
          if (gen != _generation) return;
          _put(data);
          notifyListeners();
        } on AreaFileGone {
          // The catalogue was older than the files: ask again next time.
          failed = gone = true;
          checkedAt = null;
        } catch (e) {
          // This area keeps its old version; the others go on.
          debugPrint('Area ${a.id} not updated: $e');
          failed = true;
        }
      }
      if (gen != _generation) return;
      final keep = {
        for (final a in fresh.areas)
          if (_keeps(a)) a.id,
      };
      final dropped = _loaded.keys.where((id) => !keep.contains(id)).toList();
      for (final id in dropped) {
        _loaded.remove(id);
        _index = null;
        _refIndex = null;
      }
      // The stored catalogue names the versions that are on the phone: after
      // an update cut off half-way it still starts offline with every area,
      // some of them older ones. Then without the ETag, so that the next
      // check gets the full answer again.
      final late = {
        for (final a in fresh.areas)
          if (_loaded[a.id]?.version case final v? when v != a.version) a.id: v,
      };
      if (late.isNotEmpty) {
        final old = stored == null ? null : (await _decode(stored.body))['areas'] as List?;
        final mixed = {
          ...json,
          'areas': [
            for (final a in json['areas'] as List)
              old?.where((o) => (o as Map)['id'] == (a as Map)['id'] && o['version'] == late[a['id']]).firstOrNull ?? a,
          ],
        };
        if (gen != _generation) return;
        await _cache.writeCatalogue(jsonEncode(mixed), null);
      } else if (answer.body != null || gone) {
        await _cache.writeCatalogue(body, failed ? null : answer.etag);
      }
      if (gen != _generation) return;
      await _cache.prune({for (final a in _loaded.values) '${a.id}@${a.version}'});
      checkFailed = failed;
    } catch (e) {
      debugPrint('Areas not updated: $e');
      if (gen == _generation) checkFailed = true;
    } finally {
      if (gen == _generation) {
        syncing = false;
        notifyListeners();
      }
    }
  }

  void _put(AreaData data) {
    _loaded[data.id] = data;
    _index = null;
    _refIndex = null;
  }

  /// Forgets the stored areas (they hold nothing about the rider; this is
  /// for "delete my data", which empties the app). A sync still running
  /// is dropped, not waited for.
  Future<void> clear() async {
    _generation++;
    _running = null;
    syncing = false;
    _loaded.clear();
    _chosen = {};
    _operators = null;
    _wanted = [];
    _declined = {};
    _keptChanged = false;
    _storedLoaded = false;
    _index = null;
    _refIndex = null;
    catalogue = null;
    checkedAt = null;
    checkFailed = false;
    _starting = null;
    notifyListeners();
    await _cache.clear();
  }
}
