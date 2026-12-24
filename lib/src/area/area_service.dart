// Downloads and keeps the area files (server#95) on the phone.
//
// Three sets, each with its own catalogue (`area_set.dart`): the public files,
// those only for signed-in clients (rider-app#199, `member_area_source.dart`),
// and those of the operators working in Office who want to be found in search
// (server#113). An area that is in several is shown as one
// (`area_merge.dart`).
//
// The app asks for the catalogue (with If-None-Match), and downloads the
// files of the areas the rider uses (rider-app#144), each only when its
// version changed. A file's address never changes its
// content, so a stored version is never fetched again. No request carries
// the rider's position or search, and those for the public files carry no
// token either; the signed-in files need the anonymous device's token. Which
// areas are near the rider is worked out on the phone (prefectures.dart); the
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
import 'area_merge.dart';
import 'area_search.dart';
import 'area_set.dart';
import 'prefectures.dart';

/// One operator in the catalogue (enough for the data page).
class CatalogueOperator {
  const CatalogueOperator({
    required this.id,
    required this.name,
    required this.realtime,
    required this.attribution,
    this.feedKey,
    this.isOffice = false,
  });

  factory CatalogueOperator.fromJson(Json json) => CatalogueOperator(
    id: json['id'] as String,
    name: I18nText.fromJson(json['name']),
    realtime: json['realtime'] == true,
    attribution: Attribution.fromJson(json['attribution']),
    feedKey: json['feedKey'] as String?,
    isOffice: json['source'] == 'office',
  );

  /// Its row id.
  final String id;

  /// Its feed key, which refs start with; null from a server that does not
  /// name it in the catalogue yet.
  final String? feedKey;
  final I18nText name;
  final bool realtime;
  final Attribution attribution;

  /// See [AreaOperator.isOffice].
  final bool isOffice;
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

  /// This area of one catalogue together with the same of the other: for the
  /// list, not to download.
  AreaInfo and(AreaInfo other) {
    DateTime? pick(DateTime? a, DateTime? b, {required bool first}) =>
        a == null || (b != null && b.isBefore(a) == first) ? b : a;
    return AreaInfo(
      id: id,
      name: name,
      version: '$version+${other.version}',
      url: url,
      bytes: bytes == null && other.bytes == null ? null : (bytes ?? 0) + (other.bytes ?? 0),
      validFrom: pick(validFrom, other.validFrom, first: true),
      validTo: pick(validTo, other.validTo, first: false),
      operators: [...operators, ...other.operators],
    );
  }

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

/// Not signed in, or the token was refused, also a refreshed one.
class AreaUnauthorized implements Exception {
  const AreaUnauthorized();
  @override
  String toString() => 'AreaUnauthorized';
}

/// The server asks to come back later (429, 503), after [retryAfter] if it
/// says so.
class AreaBusy implements Exception {
  const AreaBusy(this.retryAfter);
  final Duration? retryAfter;
  @override
  String toString() => 'AreaBusy($retryAfter)';
}

/// Where area data comes from (the engine's public endpoints, or those for
/// signed-in clients).
abstract class AreaSource {
  Future<CatalogueAnswer> fetchCatalogue({String? etag});

  /// The area file (JSON as UTF-8, decompressed). Not turned into text here:
  /// that stalls the screen for a large area (rider-app#209).
  Future<Uint8List> fetchAreaFile(String url);
}

class HttpAreaSource implements AreaSource {
  HttpAreaSource({required this.baseUrl, this.path = '/v1/public/areas', this.optional = false, http.Client? client})
    : _client = client ?? http.Client();

  /// The files of the Office operators listed in search (server#113). An
  /// older engine has none.
  HttpAreaSource.listed({required String baseUrl, http.Client? client})
    : this(baseUrl: baseUrl, path: '/v1/public/listed-areas', optional: true, client: client);

  final String baseUrl;

  /// The catalogue's address.
  final String path;

  /// An engine without this catalogue (404) has no such files; that is not a
  /// failure.
  final bool optional;
  final http.Client _client;

  Uri _uri(String path) => Uri.parse(baseUrl).resolve(path);

  /// The listed files answer 503 while the engine does not know what is
  /// listed: ask again when it says, as something may have been taken off.
  static void _busy(http.Response r) {
    if (r.statusCode != 429 && r.statusCode != 503) return;
    final seconds = int.tryParse(r.headers['retry-after'] ?? '');
    throw AreaBusy(seconds == null || seconds < 0 ? null : Duration(seconds: seconds));
  }

  @override
  Future<CatalogueAnswer> fetchCatalogue({String? etag}) async {
    final r = await _client
        .get(_uri(path), headers: {'If-None-Match': ?etag})
        .timeout(const Duration(seconds: 20));
    if (r.statusCode == 304) return (body: null, etag: etag);
    if (r.statusCode == 404 && optional) return (body: jsonEncode({'v': 1, 'areas': const <Object>[]}), etag: null);
    if (optional) _busy(r);
    if (r.statusCode != 200) throw HttpException('area catalogue: ${r.statusCode}');
    return (body: utf8.decode(r.bodyBytes), etag: r.headers['etag']);
  }

  @override
  Future<Uint8List> fetchAreaFile(String url) async {
    final r = await _client.get(_uri(url)).timeout(const Duration(seconds: 60));
    if (r.statusCode == 404) throw AreaFileGone(url);
    if (r.statusCode != 200) throw HttpException('area file: ${r.statusCode}');
    return r.bodyBytes;
  }
}

/// Area files and the catalogue on the phone.
abstract class AreaCache {
  Future<({String body, String? etag})?> readCatalogue();
  Future<void> writeCatalogue(String body, String? etag);
  Future<Uint8List?> readFile(String areaId, String version);
  Future<void> writeFile(String areaId, String version, Uint8List body);

  /// Which areas the phone keeps ([Areas]), as text; null: never written.
  Future<String?> readKept();
  Future<void> writeKept(String body);

  /// Deletes every stored area file except [keep] (`<area id>@<version>`).
  Future<void> prune(Set<String> keep);
  Future<void> clear();
}

/// Files in the app's support directory ([folder]: `areas/`), not shared with other
/// apps. On Android they stay out of backups and device-to-device transfer
/// because the app turns both off for all its data (`AndroidManifest.xml`,
/// rider-app#161); on iOS the support directory is part of the phone's
/// backup, so the signed-in files are elsewhere (`folderOutOfBackups`).
class FileAreaCache implements AreaCache {
  FileAreaCache([Future<Directory> Function()? root, this.folder = 'areas'])
    : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;
  final String folder;

  Future<Directory> _dir() async {
    final d = Directory('${(await _root()).path}/$folder');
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
  Future<Uint8List?> readFile(String areaId, String version) async {
    final f = await _file(areaId, version);
    if (f == null || !f.existsSync()) return null;
    return f.readAsBytes();
  }

  @override
  Future<void> writeFile(String areaId, String version, Uint8List body) async {
    final f = await _file(areaId, version);
    if (f != null) await _atomicWriteBytes(f, body);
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
  static Future<void> _atomicWrite(File f, String body) => _atomicWriteBytes(f, utf8.encode(body));

  static Future<void> _atomicWriteBytes(File f, Uint8List body) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(body, flush: true);
    await tmp.rename(f.path);
  }
}

/// In memory, for tests and builds without an engine.
class MemoryAreaCache implements AreaCache {
  ({String body, String? etag})? catalogue;
  final files = <String, Uint8List>{};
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
  Future<Uint8List?> readFile(String areaId, String version) async => files['$areaId@$version'];
  @override
  Future<void> writeFile(String areaId, String version, Uint8List body) async => files['$areaId@$version'] = body;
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

/// Parses an area file (JSON as UTF-8).
typedef AreaParser = Future<AreaData> Function(Uint8List bytes, String version);

Json _decode(String text) => (jsonDecode(text) as Map).cast<String, dynamic>();

Future<Json> decodeHere(String text) async => _decode(text);

AreaData _parse(Uint8List bytes, String version) =>
    AreaData.fromJson((_utf8Json.convert(bytes) as Map).cast<String, dynamic>(), version: version);

/// From bytes to JSON without the text in between.
final _utf8Json = utf8.decoder.fuse(json.decoder);

/// Decodes and builds an area file off the UI thread: tens of thousands of
/// rows would otherwise stall the screen. The bytes are copied to the other
/// isolate, which takes a small part of the time decoding them here would.
Future<AreaData> parseInIsolate(Uint8List bytes, String version) => Isolate.run(() => _parse(bytes, version));

Future<AreaData> parseHere(Uint8List bytes, String version) async => _parse(bytes, version);

/// An area made of two files ([mergeAreas]) and what it was made from.
typedef _Merged = ({AreaData a, AreaData b, Set<int> dropA, Set<int> dropB, AreaData area});

/// The areas on this phone: loaded from the cache at start, refreshed from
/// the catalogues. Only those the rider uses are downloaded and kept
/// (rider-app#144): the [chosen] ones (near the rider when they first looked
/// for a bus, or picked from the list) and those of the operators they
/// follow ([follow]).
class Areas extends ChangeNotifier {
  /// [memberSource], [memberCache]: the files only for signed-in clients.
  /// [listedSource], [listedCache]: the operators listed in search.
  Areas({
    required AreaSource? source,
    required AreaCache cache,
    AreaSource? memberSource,
    AreaCache? memberCache,
    AreaSource? listedSource,
    AreaCache? listedCache,
    DateTime Function()? clock,
    JsonDecoder decode = decodeHere,
    AreaParser parse = parseInIsolate,
    Future<Prefectures> Function() prefectures = Prefectures.load,
  }) : _cache = cache, // ignore: prefer_initializing_formals
       _decode = decode, // ignore: prefer_initializing_formals
       _loadPrefectures = prefectures {
    AreaSet set(AreaSource source, AreaCache cache) => AreaSet(
      source: source,
      cache: cache,
      clock: clock ?? DateTime.now,
      decode: decode,
      parse: parse,
      keeps: _keeps,
      looksEverywhere: _looksEverywhere,
      onChange: _onSet,
    );
    _public = source == null ? null : set(source, cache);
    _member = source == null || memberSource == null ? null : set(memberSource, memberCache ?? MemoryAreaCache());
    _listed = source == null || listedSource == null ? null : set(listedSource, listedCache ?? MemoryAreaCache());
  }

  /// No engine configured: no open data in this build.
  Areas.disabled() : this(source: null, cache: MemoryAreaCache());

  late final AreaSet? _public;
  late final AreaSet? _member;

  /// The operators listed in search (server#113). Only search uses them: the
  /// rider's own routes come from the database, with their live state.
  late final AreaSet? _listed;
  late final List<AreaSet> _imported = [?_public, ?_member];
  late final List<AreaSet> _sets = [..._imported, ?_listed];

  /// Of the public set; also holds which areas are kept.
  final AreaCache _cache;
  final JsonDecoder _decode;
  final Future<Prefectures> Function() _loadPrefectures;

  /// The catalogue answers with `max-age=300`: asking more often than that
  /// would only hit the cache in between.
  static const minInterval = Duration(minutes: 5);

  bool get enabled => _public != null;

  /// Bumped by [clear].
  int _generation = 0;

  /// The catalogues as one: an area in several is listed once, with the
  /// operators of all. Null until one is here.
  AreaCatalogue? get catalogue {
    final here = [for (final s in _sets) ?s.catalogue];
    final some = [for (final c in here) if (c.areas.isNotEmpty) c];
    final all = some.isEmpty ? here : some;
    if (all.length < 2 || some.isEmpty) return all.firstOrNull;
    if (_catalogueOf case final of? when listEquals(of, all)) return _catalogue;
    _catalogueOf = all;
    final byId = <String, AreaInfo>{};
    for (final a in all.expand((c) => c.areas)) {
      byId.update(a.id, (b) => b.and(a), ifAbsent: () => a);
    }
    return _catalogue = AreaCatalogue(
      areas: [for (final id in byId.keys.toList()..sort()) byId[id]!],
      credit: all.first.credit,
    );
  }

  AreaCatalogue? _catalogue;
  List<AreaCatalogue>? _catalogueOf;

  /// The operators of area [id] whose timetables are on the phone, as the
  /// catalogues name them, with each catalogue's credit. One that is just
  /// moving from open data to Office counts as Office's.
  List<({CatalogueOperator op, AreaCredit credit})> operatorsOnPhone(String id) => [
    for (final s in _sets)
      if (s.loaded.containsKey(id))
        for (final op in s.info(id)?.operators ?? const <CatalogueOperator>[])
          if (op.isOffice || !(_listed?.loaded[id]?.operators.any((o) => o.id == op.id) ?? false))
            (op: op, credit: s.catalogue!.credit),
  ];

  /// When the public catalogue last answered (200 or 304).
  DateTime? get checkedAt => _public?.checkedAt;

  /// The last check failed (offline, server, or an area did not arrive);
  /// the stored areas are used. The other files count only where the rider
  /// has nothing of an area without them, and not while the app waits for a
  /// busy server.
  bool get checkFailed =>
      (_public?.checkFailed ?? false) ||
      [?_member, ?_listed].any(
        (s) =>
            s.checkFailed &&
            !s.waiting &&
            (s.catalogue?.areas.any((a) => _keeps(s, a) && area(a.id) == null) ?? false),
      );

  /// Not all open timetables the rider uses may be here: something not found
  /// may just be missing (unlike [checkFailed], also while waiting).
  bool get incomplete => _imported.any((s) => s.checkFailed);

  /// Like [incomplete], for one operator (row id or feed key): false when
  /// its own timetable is here and up to date, whatever else failed.
  bool incompleteFor(String operator) =>
      incomplete &&
      !_imported.any(
        (s) =>
            !s.checkFailed && s.loaded.values.any((a) => a.operators.any((o) => o.id == operator || o.rowId == operator)),
      );

  /// What failed was refused by the server, not for want of a network.
  bool get refused => _imported.any((s) => s.refused) && !(_public?.checkFailed ?? false);

  /// A busy server asked to wait, and a check comes by itself.
  bool get waiting => _imported.any((s) => s.waiting);

  bool get syncing => _sets.any((s) => s.syncing);

  StopIndex? _index;

  /// Loaded areas to search in, sorted by id. One in several sets is one
  /// here.
  List<AreaData> get areas => _areas ??= _joined();
  List<AreaData>? _areas;

  /// What [areas] was last, to keep the index when nothing changed.
  List<AreaData> _areasBefore = const [];

  /// The areas without the operators listed in search: what the catalog is
  /// built from. A change in Office does not touch it.
  List<AreaData> get importedAreas {
    areas; // brings it up to date
    return _importedBefore;
  }

  List<AreaData> _importedBefore = const [];

  /// Areas made of two files, with what they were made from: of the imported
  /// files, and of those with the listed ones.
  final Map<String, _Merged> _merged = {};
  final Map<String, _Merged> _withListed = {};

  List<AreaData> _joined() {
    List<String> idsOf(List<AreaSet> sets) => {for (final s in sets) ...s.loaded.keys}.toList()..sort();
    final imported = {for (final id in idsOf(_imported)) id: _area(id)};
    _merged.removeWhere((id, _) => !_imported.every((s) => s.loaded.containsKey(id)));
    if (!listEquals([...imported.values], _importedBefore)) {
      _importedBefore = List.unmodifiable(imported.values);
      _refIndex = null;
    }
    final listed = _listed?.loaded ?? const <String, AreaData>{};
    _withListed.removeWhere((id, _) => !imported.containsKey(id) || !listed.containsKey(id));
    final now = [
      for (final id in idsOf(_sets))
        if ((imported[id], listed[id]) case (final a?, final b?))
          _merge(_withListed, a, b, _claimed(a, b), const {})
        else
          (imported[id] ?? listed[id])!,
    ];
    if (listEquals(now, _areasBefore)) return _areasBefore;
    _index = null;
    return _areasBefore = List.unmodifiable(now);
  }

  /// Operators of the imported file [a] that work in Office now and are in
  /// the listed file [b] too: the import may still have them for a day.
  static Set<int> _claimed(AreaData a, AreaData b) {
    final office = {for (final o in b.operators) o.id};
    return {
      for (final (i, o) in a.operators.indexed)
        if (office.contains(o.rowId) || office.contains(o.id)) i,
    };
  }

  AreaData _area(String id) {
    final a = _public!.loaded[id], b = _member?.loaded[id];
    if (a == null || b == null) return (a ?? b)!;
    final (dropA, dropB) = _twice(a, b);
    return _merge(_merged, a, b, dropA, dropB);
  }

  /// [a] and [b] as one, kept in [made] until one of them changes.
  static AreaData _merge(Map<String, _Merged> made, AreaData a, AreaData b, Set<int> dropA, Set<int> dropB) {
    final old = made[a.id];
    if (old != null &&
        identical(old.a, a) &&
        identical(old.b, b) &&
        setEquals(old.dropA, dropA) &&
        setEquals(old.dropB, dropB)) {
      return old.area;
    }
    final area = mergeAreas(a, b, dropA: dropA, dropB: dropB);
    made[a.id] = (a: a, b: b, dropA: dropA, dropB: dropB, area: area);
    return area;
  }

  /// An operator that moved from one catalogue to the other can be in both
  /// files for a moment (one of them did not update yet): it counts where a
  /// catalogue still names it, the public file first.
  (Set<int>, Set<int>) _twice(AreaData a, AreaData b) {
    bool named(AreaSet set, AreaOperator o) =>
        set.info(a.id)?.operators.any((c) => c.feedKey == o.id || c.id == o.id || c.id == o.rowId) ?? false;
    final dropA = <int>{}, dropB = <int>{};
    for (final (i, o) in a.operators.indexed) {
      for (final (j, p) in b.operators.indexed) {
        if (o.id != p.id && (o.rowId.isEmpty || o.rowId != p.rowId)) continue;
        if (!named(_public!, o) && named(_member!, p)) {
          dropA.add(i);
        } else {
          dropB.add(j);
        }
      }
    }
    return (dropA, dropB);
  }

  AreaData? area(String id) => areas.where((a) => a.id == id).firstOrNull;

  void _onSet() {
    _areas = null;
    notifyListeners();
  }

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

  /// The timetables of area [id] are on the phone: the public ones where
  /// there are any. The signed-in file alone (of a followed stop) is not
  /// enough then: search would miss most of the area without a word.
  /// Nor is the listed one alone.
  bool isHere(String id) =>
      _public?.info(id) != null ? _public!.loaded.containsKey(id) : _sets.any((s) => s.loaded.containsKey(id));

  /// Bus search has nothing to search yet: no chosen area is on the phone.
  bool get needsChoice => enabled && _hasCatalogue && !_chosen.any(isHere);

  bool get _hasCatalogue => _sets.any((s) => s.catalogue?.areas.isNotEmpty ?? false);

  /// There are timetables to search, on the phone or to download.
  bool get available => _sets.any((s) => s.loaded.isNotEmpty) || (enabled && _hasCatalogue);

  /// A catalogue without feed keys does not say where a wanted feed is: look
  /// in one area after the other until it is found.
  bool _looksEverywhere(AreaSet set) =>
      !identical(set, _listed) &&
      !set.catalogue!.areas.any((a) => a.operators.any((o) => o.feedKey != null)) &&
      _wanted.any(
        (w) => !_sets.any((s) => s.loaded.values.any((a) => a.operators.any((o) => o.id == w || o.rowId == w))),
      );

  static bool _has(AreaInfo a, AreaData? file, Iterable<String> operators) =>
      operators.isNotEmpty &&
      (a.operators.any((o) => operators.contains(o.id) || operators.contains(o.feedKey)) ||
          (file?.operators.any((o) => operators.contains(o.id) || operators.contains(o.rowId)) ?? false));

  /// Area [a] has timetables of operators the rider follows.
  bool isFollowed(AreaInfo a) => _has(a, area(a.id), _operators ?? const {});

  /// Whether [set]'s file of area [a] is kept.
  bool _keeps(AreaSet set, AreaInfo a) {
    final file = set.loaded[a.id];
    if (identical(set, _listed)) {
      // Wherever the rider can search. A followed Office operator needs no
      // file: its timetable is in the catalog.
      return _chosen.contains(a.id) ||
          _imported.any((s) => s.info(a.id) != null && _keeps(s, s.info(a.id)!));
    }
    return _chosen.contains(a.id) ||
        (_operators == null ? file != null : _has(a, file, _operators!)) ||
        _has(a, file, _wanted);
  }

  /// The loaded areas the catalog is built from (those of followed
  /// operators), as `id@version`: another one means building it again; an
  /// area chosen only for search does not.
  String get followedKey => [
    for (final a in importedAreas)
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
    if (same && next.every(isHere)) return Future.value();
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
  /// public link to one of its stops. Kept until [release]. Completes when
  /// everything was asked for, or as soon as [found]: the public files need
  /// not wait for a slow answer about the signed-in ones, nor these for them.
  Future<void> want(String operator, {bool Function()? found}) async {
    if (!enabled) return;
    _wanted = [..._wanted, operator];
    final all = _fetchWanted();
    if (found == null) return all;
    final here = Completer<void>();
    void look() {
      if (!here.isCompleted && found()) here.complete();
    }

    addListener(look);
    try {
      await Future.any([all, here.future]);
    } finally {
      removeListener(look);
    }
  }

  Future<void> _fetchWanted() async {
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
    for (final s in _sets) {
      s.keptChanged();
    }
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

  StopIndex get index {
    final now = areas; // first: another set of files drops the index
    return _index ??= StopIndex(now);
  }

  /// Where each imported operator, route and stop is, by id
  /// (rider-app#127); built once per set of area files.
  AreaIndex get refIndex {
    final now = importedAreas;
    return _refIndex ??= AreaIndex(now);
  }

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
    await Future.wait([for (final s in _imported) s.loadStored((a) => _operators == null || _keeps(s, a))]);
    // Then this one: it follows what the others keep.
    if (_listed case final s? when gen == _generation) await s.loadStored((a) => _keeps(s, a));
    if (gen != _generation) return _storedDone();
    _areas = null;
    _storedLoaded = true;
    _storedDone();
    notifyListeners();
    await sync(force: true);
  }

  void _storedDone() {
    if (!_stored.isCompleted) _stored.complete();
  }

  /// Checks the catalogues (at most every [minInterval] unless [force]) and
  /// downloads areas whose version changed.
  Future<void> sync({bool force = false}) => Future.wait([for (final s in _sets) s.sync(force: force)]);

  /// A check of the listed operators comes by itself (for tests).
  @visibleForTesting
  bool get listedRetry => _listed?.waiting ?? false;

  /// Whether this build searches operators listed by Office: then it wants to
  /// hear when that changes ([listedChanged]).
  bool get hasListed => _listed != null;

  /// The engine told the version of the listed operators' catalogue
  /// (server#113): read again at once when it is not the one on the phone,
  /// so an operator or route that was taken off goes within seconds.
  Future<void> listedChanged(String version) async {
    final s = _listed;
    if (s == null || !_storedLoaded || s.etag?.replaceAll('"', '').replaceFirst('W/', '') == version) return;
    // A check on its way may have read the old one: once more after it.
    s.keptChanged();
    await s.sync(force: true);
    // Something may have been taken off: not only at the next ordinary check.
    if (s.checkFailed) s.retrySoon();
  }

  /// The device is signed in now: the files that need it, if they were asked
  /// for before (the first start loads both side by side).
  Future<void> signedIn() async {
    final m = _member;
    if (m == null) return;
    await m.running;
    if (m.unauthorized) await m.sync(force: true);
  }

  /// Forgets the stored areas ("delete my data" empties the app). A sync
  /// still running is dropped, not waited for.
  Future<void> clear() async {
    _generation++;
    _chosen = {};
    _operators = null;
    _wanted = [];
    _declined = {};
    _storedLoaded = false;
    _starting = null;
    // Both, also when one of them fails.
    final cleared = Future.wait([for (final s in _sets) s.clear()]);
    _areas = null;
    notifyListeners();
    await cleared;
  }

  @override
  void dispose() {
    for (final s in _sets) {
      s.stop();
    }
    super.dispose();
  }
}
