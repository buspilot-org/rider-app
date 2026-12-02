// Downloads and keeps the public area files (server#95) on the phone.
//
// The app asks for the catalogue (with If-None-Match), and downloads an area
// file only when its version changed. A file's address never changes its
// content, so a stored version is never fetched again. No request carries
// anything about the rider: no position, no search, no token.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../data/models.dart' show I18nText, Json, parseDate;
import 'area_data.dart';
import 'area_search.dart';

/// One operator in the catalogue (enough for the data page).
class CatalogueOperator {
  const CatalogueOperator({required this.id, required this.name, required this.realtime, required this.attribution});

  factory CatalogueOperator.fromJson(Json json) => CatalogueOperator(
    id: json['id'] as String,
    name: I18nText.fromJson(json['name']),
    realtime: json['realtime'] == true,
    attribution: Attribution.fromJson(json['attribution']),
  );

  final String id;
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

  /// Deletes every stored area file except [keep] (`<area id>@<version>`).
  Future<void> prune(Set<String> keep);
  Future<void> clear();
}

/// Files in the app's support directory (`areas/`), not backed up as user
/// data and not shared with other apps.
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
    files.clear();
  }
}

/// Decodes JSON text; large files off the UI thread.
typedef JsonDecoder = Future<Json> Function(String text);

Future<Json> decodeInIsolate(String text) =>
    text.length < 64 * 1024 ? Future.value(_decode(text)) : Isolate.run(() => _decode(text));

Json _decode(String text) => (jsonDecode(text) as Map).cast<String, dynamic>();

Future<Json> decodeHere(String text) async => _decode(text);

/// The areas on this phone: loaded from the cache at start, refreshed from
/// the catalogue. All areas are kept while there are few (Hyogo and Toyama);
/// the choice is never derived from the phone's position.
class Areas extends ChangeNotifier {
  Areas({
    required AreaSource? source,
    required AreaCache cache,
    DateTime Function()? clock,
    JsonDecoder decode = decodeInIsolate,
  }) : _source = source, // ignore: prefer_initializing_formals
       _cache = cache, // ignore: prefer_initializing_formals
       _clock = clock ?? DateTime.now,
       _decode = decode; // ignore: prefer_initializing_formals

  /// No engine configured: no open data in this build.
  Areas.disabled() : this(source: null, cache: MemoryAreaCache());

  final AreaSource? _source;
  final AreaCache _cache;
  final DateTime Function() _clock;
  final JsonDecoder _decode;

  /// The catalogue answers with `max-age=300`: asking more often than that
  /// would only hit the cache in between.
  static const minInterval = Duration(minutes: 5);

  bool get enabled => _source != null;

  AreaCatalogue? catalogue;
  final Map<String, AreaData> _loaded = {};

  /// When the catalogue last answered (200 or 304).
  DateTime? checkedAt;

  /// The last check failed (offline or server); the stored areas are used.
  bool checkFailed = false;
  bool syncing = false;
  Future<void>? _running;
  bool _started = false;
  StopIndex? _index;

  /// Loaded area files, sorted by id.
  List<AreaData> get areas => [for (final id in _loaded.keys.toList()..sort()) _loaded[id]!];

  AreaData? area(String id) => _loaded[id];

  StopIndex get index => _index ??= StopIndex(areas);

  /// Loads what is stored, then checks for news. Once.
  Future<void> start() async {
    if (_started || !enabled) return;
    _started = true;
    try {
      final stored = await _cache.readCatalogue();
      if (stored != null) {
        catalogue = AreaCatalogue.fromJson(await _decode(stored.body));
        for (final a in catalogue!.areas) {
          final text = await _cache.readFile(a.id, a.version);
          if (text != null) _put(AreaData.fromJson(await _decode(text), version: a.version));
        }
        notifyListeners();
      }
    } catch (e) {
      // A damaged cache: start over from the server.
      debugPrint('Stored areas not read: $e');
      catalogue = null;
      _loaded.clear();
      await _cache.clear();
    }
    await sync(force: true);
  }

  /// Checks the catalogue (at most every [minInterval] unless [force]) and
  /// downloads areas whose version changed.
  Future<void> sync({bool force = false}) {
    if (!enabled) return Future.value();
    final last = checkedAt;
    if (!force && last != null && _clock().difference(last) < minInterval) return Future.value();
    return _running ??= _sync().whenComplete(() => _running = null);
  }

  Future<void> _sync() async {
    syncing = true;
    notifyListeners();
    try {
      final stored = await _cache.readCatalogue();
      var answer = await _source!.fetchCatalogue(etag: _loaded.isEmpty && catalogue == null ? null : stored?.etag);
      if (answer.body == null && stored == null) answer = await _source.fetchCatalogue();
      final body = answer.body ?? stored!.body;
      final fresh = AreaCatalogue.fromJson(await _decode(body));
      if (answer.body != null) await _cache.writeCatalogue(body, answer.etag);
      catalogue = fresh;
      checkedAt = _clock();
      var gone = false;
      for (final a in fresh.areas) {
        if (_loaded[a.id]?.version == a.version) continue;
        try {
          var text = await _cache.readFile(a.id, a.version);
          if (text == null) {
            text = await _source.fetchAreaFile(a.url);
            // Parsed before it is stored: a broken download is never kept.
            final data = AreaData.fromJson(await _decode(text), version: a.version);
            await _cache.writeFile(a.id, a.version, text);
            _put(data);
          } else {
            _put(AreaData.fromJson(await _decode(text), version: a.version));
          }
        } on AreaFileGone {
          gone = true;
        }
      }
      final keep = {for (final a in fresh.areas) a.id: a.version};
      final dropped = _loaded.keys.where((id) => !keep.containsKey(id)).toList();
      for (final id in dropped) {
        _loaded.remove(id);
        _index = null;
      }
      // Keep the version still in use when the new one did not arrive.
      await _cache.prune({
        for (final a in _loaded.values) '${a.id}@${a.version}',
        for (final e in keep.entries) '${e.key}@${e.value}',
      });
      if (gone) {
        // The catalogue was older than the files: ask again in full next time.
        await _cache.writeCatalogue(body, null);
        checkedAt = null;
      }
      checkFailed = false;
    } catch (e) {
      debugPrint('Areas not updated: $e');
      checkFailed = true;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  void _put(AreaData data) {
    _loaded[data.id] = data;
    _index = null;
  }

  /// Forgets the stored areas (they hold nothing about the rider; this is
  /// for "delete my data", which empties the app).
  Future<void> clear() async {
    await _running;
    await _cache.clear();
    _loaded.clear();
    _index = null;
    catalogue = null;
    checkedAt = null;
    _started = false;
    notifyListeners();
  }
}
