import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../data/models.dart';
import '../platform/app_folder.dart';

/// The last catalog and trip instances, for a start without network.
typedef CachedState = ({Json catalog, List<Json> instances, DateTime fetchedAt});

/// Where [StateCache] keeps its one file.
abstract class CacheFile {
  Future<String?> read();
  Future<void> write(String body);
  Future<void> delete();
}

/// `state_cache.json` in the app's own folder (out of backups: it holds the
/// timetables of followed imported routes, rider-app#199), written whole through a
/// temporary file (a crash never leaves half a cache).
class FileCacheFile implements CacheFile {
  FileCacheFile([Future<Directory> Function()? root, Future<Directory> Function()? before])
    : _root = root ?? folderOutOfBackups,
      _before = before ?? root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;

  /// Where the file was until rider-app#199: on iOS another folder, with
  /// backups.
  final Future<Directory> Function() _before;
  Future<void>? _moved;

  Future<File> _file() async {
    final dir = (await _root()).path;
    await (_moved ??= _moveFrom(dir));
    return File('$dir/state_cache.json');
  }

  Future<void> _moveFrom(String dir) async {
    try {
      final before = (await _before()).path;
      if (before == dir) return;
      final old = File('$before/state_cache.json'), now = File('$dir/state_cache.json');
      if (old.existsSync() && !now.existsSync()) {
        await Directory(dir).create(recursive: true);
        await old.copy('${now.path}.tmp');
        await File('${now.path}.tmp').rename(now.path);
      }
      for (final f in [old, File('${old.path}.tmp')]) {
        if (f.existsSync()) await f.delete();
      }
    } catch (e) {
      debugPrint('State cache not moved: $e');
    }
  }

  @override
  Future<String?> read() async {
    final f = await _file();
    return f.existsSync() ? f.readAsString() : null;
  }

  @override
  Future<void> write(String body) async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(body, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> delete() async {
    final f = await _file();
    // Also a temporary file a crash left (a copy of the same data).
    for (final g in [f, File('${f.path}.tmp')]) {
      if (g.existsSync()) await g.delete();
    }
    // Still in the old folder when moving it failed.
    final old = File('${(await _before()).path}/state_cache.json');
    if (old.existsSync()) await old.delete();
  }
}

/// In memory, for tests.
class MemoryCacheFile implements CacheFile {
  String? body;

  /// Number of writes.
  int writes = 0;

  @override
  Future<String?> read() async => body;

  @override
  Future<void> write(String body) async {
    writes++;
    this.body = body;
  }

  @override
  Future<void> delete() async => body = null;
}

/// The last catalog and trip instances on the phone (rider-app#142).
///
/// Before, every refresh wrote the whole state (about 400 KB of JSON) to
/// SharedPreferences, every 30 s. Now a new state is only held in memory
/// (the same objects the app shows, not a copy) and written to the file
/// when [writeInterval] ([liveWriteInterval] while a bus is on its way) has
/// passed since the last write, or when the app
/// goes to the background ([flush]); and then only when its content
/// changed, or the time it was fetched is more than [fetchedAtInterval]
/// older than the time in the file.
class StateCache {
  StateCache(this._file);

  final CacheFile _file;

  static const writeInterval = Duration(minutes: 5);
  static const fetchedAtInterval = Duration(hours: 1);

  /// While a bus is on its way: an app that is killed, or a phone that
  /// restarts, loses at most this much (rider-app#174).
  static const liveWriteInterval = Duration(minutes: 1);

  CachedState? _state;

  /// [_state] is newer than the file.
  bool _dirty = false;

  /// The content hash and fetch time of what the file holds.
  String? _hash;
  DateTime? _writtenFetchedAt;

  /// When the file was last written (the app's clock), or a write was
  /// last considered.
  DateTime? _checkedAt;

  /// Bumped by [clear]: a write that started before must not bring the
  /// deleted state back.
  int _generation = 0;

  /// A write runs. (No chain of futures: one created in a test's fake
  /// time would never complete in real time.)
  bool _busy = false;

  CachedState? get state => _state;

  /// Reads the file (once, when the app opens its store). An unreadable
  /// file counts as none.
  Future<void> load() async {
    try {
      final body = await _file.read();
      if (body == null) return;
      final j = (jsonDecode(body) as Map).cast<String, dynamic>();
      final at = DateTime.tryParse(j['fetched_at'] as String? ?? '');
      if (at == null) return;
      _state = (
        catalog: (j['catalog'] as Map).cast<String, dynamic>(),
        instances: [for (final e in j['instances'] as List) (e as Map).cast<String, dynamic>()],
        fetchedAt: at,
      );
      _hash = j['hash'] as String?;
      _writtenFetchedAt = at;
    } catch (e) {
      debugPrint('State cache not read: $e');
    }
  }

  /// A state from an older build (SharedPreferences), to be written to the
  /// file with the next write.
  void adopt(CachedState state) {
    _state = state;
    _dirty = true;
  }

  /// Takes the new state; writes it now if [writeInterval] has passed
  /// since the last write ([now], the app's clock), else with a later
  /// call or [flush]. [live]: a bus is on its way, so [liveWriteInterval].
  Future<void> put(
    Json catalog,
    List<Json> instances,
    DateTime fetchedAt,
    DateTime now, {
    bool force = false,
    bool live = false,
  }) {
    _state = (catalog: catalog, instances: instances, fetchedAt: fetchedAt);
    _dirty = true;
    final last = _checkedAt;
    if (!force && last != null && !now.isBefore(last) && now.difference(last) < (live ? liveWriteInterval : writeInterval)) {
      return Future.value();
    }
    _checkedAt = now;
    return flush();
  }

  /// Writes a state not written yet, if it changed. During a write, the
  /// running write takes the newest state after it.
  Future<void> flush() async {
    if (!_dirty || _busy) return;
    _busy = true;
    try {
      while (_dirty) {
        _dirty = false;
        await _write(_state!, _generation);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _write(CachedState state, int generation) async {
    final content = jsonEncode({'catalog': state.catalog, 'instances': state.instances});
    final hash = contentHash(content);
    final writtenAt = _writtenFetchedAt;
    final fetchedOld = writtenAt == null || state.fetchedAt.difference(writtenAt).abs() >= fetchedAtInterval;
    if (hash == _hash && !fetchedOld) return;
    final at = state.fetchedAt.toUtc().toIso8601String();
    // The content is spliced in as encoded above (not encoded twice).
    final body = '{"hash":"$hash","fetched_at":"$at",${content.substring(1)}';
    try {
      await _file.write(body);
      if (generation != _generation) {
        // "Delete my data" ran meanwhile.
        await _file.delete();
        return;
      }
      _hash = hash;
      _writtenFetchedAt = state.fetchedAt;
    } catch (e) {
      debugPrint('State cache not written: $e');
    }
  }

  /// Forgets the state and deletes the file ("delete my data").
  Future<void> clear() async {
    _generation++;
    _state = null;
    _dirty = false;
    _hash = null;
    _writtenFetchedAt = null;
    _checkedAt = null;
    try {
      await _file.delete();
    } catch (e) {
      debugPrint('State cache not deleted: $e');
    }
  }

  /// FNV-1a (64 bit) over the UTF-16 code units, in hex: the same text
  /// gives the same hash in every run.
  @visibleForTesting
  static String contentHash(String s) {
    var h = 0xcbf29ce484222325;
    for (var i = 0; i < s.length; i++) {
      h ^= s.codeUnitAt(i);
      h *= 0x100000001b3;
    }
    // As unsigned: the two halves (an int is signed).
    String half(int v) => v.toRadixString(16).padLeft(8, '0');
    return half((h >> 32) & 0xffffffff) + half(h & 0xffffffff);
  }
}
