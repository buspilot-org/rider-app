import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path_provider/path_provider.dart';

/// One kept answer: its bytes and the tag that says which version they are
/// (an HTTP ETag, or a row's `updated_at`), so the next request can ask
/// "changed since?" instead of loading it again (rider-app#145).
class CachedFile {
  const CachedFile(this.bytes, {this.tag});
  final Uint8List bytes;
  final String? tag;
}

/// Answers kept on the phone across starts: operator logos and covers,
/// route lines. The last good copy is also what the app shows when the
/// network fails (weak signal on rural roads). "Delete my data" clears it.
abstract interface class FileCache {
  Future<CachedFile?> read(String key);
  Future<void> write(String key, CachedFile file);
  Future<void> remove(String key);
  Future<void> clear();

  /// Raised by [clear]: what was asked for before it must not be written
  /// after it.
  int get generation;
}

/// In the app's cache directory (`answers/`), which the system may empty
/// when space runs low: everything here can be loaded again. At most
/// [maxEntries] answers and [maxBytes]; the least recently used go first.
class DiskFileCache implements FileCache {
  DiskFileCache({Future<Directory> Function()? root, this.maxEntries = 400, this.maxBytes = 40 << 20})
    : _root = root ?? getApplicationCacheDirectory;

  final Future<Directory> Function() _root;
  final int maxEntries;
  final int maxBytes;
  Directory? _dirCache;
  int _writes = 0;
  int _temps = 0;

  /// Raised by [clear]: a write that started before it is dropped, so
  /// "Delete my data" is not undone by an answer still on its way.
  int _generation = 0;
  @override
  int get generation => _generation;

  Future<Directory> _dir() async {
    final cached = _dirCache;
    if (cached != null && cached.existsSync()) return cached;
    final d = Directory('${(await _root()).path}/answers');
    if (!d.existsSync()) await d.create(recursive: true);
    return _dirCache = d;
  }

  /// A file name for [key]: 64-bit FNV-1a in hex. The key itself is kept in
  /// the meta file, so a collision reads as a miss, never as another
  /// answer.
  static String name(String key) {
    var h = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final b in utf8.encode(key)) {
      h = ((h ^ BigInt.from(b)) * prime) & mask;
    }
    return h.toRadixString(16).padLeft(16, '0');
  }

  @override
  Future<CachedFile?> read(String key) async {
    try {
      final d = await _dir();
      final n = name(key);
      final meta = File('${d.path}/$n.meta');
      final body = File('${d.path}/$n.bin');
      if (!meta.existsSync() || !body.existsSync()) return null;
      final m = jsonDecode(await meta.readAsString());
      if (m is! Map || m['key'] != key) return null;
      final bytes = await body.readAsBytes();
      // Body and meta of different writes (two writers of one key): a miss.
      if (m['length'] != bytes.length) return null;
      // Marked as used, so pruning drops what is not shown any more first.
      unawaited(meta.setLastModified(DateTime.now()).catchError((_) {}));
      final tag = m['tag'];
      return CachedFile(bytes, tag: tag is String ? tag : null);
    } catch (e) {
      debugPrint('File cache: read failed: $e');
      return null;
    }
  }

  @override
  Future<void> write(String key, CachedFile file) async {
    final generation = _generation;
    try {
      final d = await _dir();
      final n = name(key);
      // Body first, then the meta file that makes it readable: a half
      // written answer is never read.
      if (generation != _generation) return;
      await _atomicWrite(File('${d.path}/$n.bin'), file.bytes);
      if (generation != _generation) return;
      final meta = {'key': key, 'tag': file.tag, 'length': file.bytes.length};
      await _atomicWrite(File('${d.path}/$n.meta'), utf8.encode(jsonEncode(meta)));
      if (++_writes % 20 == 1) await _prune(d);
    } catch (e) {
      debugPrint('File cache: write failed: $e');
    }
  }

  @override
  Future<void> remove(String key) async {
    try {
      final d = await _dir();
      final n = name(key);
      for (final ext in const ['meta', 'bin']) {
        final f = File('${d.path}/$n.$ext');
        if (f.existsSync()) await f.delete();
      }
    } catch (e) {
      debugPrint('File cache: remove failed: $e');
    }
  }

  @override
  Future<void> clear() async {
    _generation++;
    _dirCache = null;
    final root = (await _root()).path;
    final d = Directory('$root/answers');
    if (!d.existsSync()) return;
    // Moved away first, so a write landing meanwhile cannot keep the
    // folder from being deleted.
    final gone = await d.rename('$root/answers.deleting.${DateTime.now().microsecondsSinceEpoch}');
    await gone.delete(recursive: true);
  }

  Future<void> _prune(Directory d) async {
    final metas = <String, ({DateTime at, int bytes})>{};
    final bins = <String, File>{};
    final strays = <File>[];
    await for (final e in d.list()) {
      if (e is! File) continue;
      final path = e.path;
      if (path.endsWith('.meta')) {
        metas[path.substring(0, path.length - 5)] = (at: (await e.stat()).modified, bytes: 0);
      } else if (path.endsWith('.bin')) {
        bins[path.substring(0, path.length - 4)] = e;
      } else if (path.endsWith('.tmp') && DateTime.now().difference((await e.stat()).modified).inMinutes > 10) {
        strays.add(e); // left by a write that never finished
      }
    }
    // A body without meta (cut off between the two writes) is never read.
    for (final entry in bins.entries) {
      if (!metas.containsKey(entry.key) &&
          DateTime.now().difference((await entry.value.stat()).modified).inMinutes > 10) {
        strays.add(entry.value);
      }
    }
    for (final f in strays) {
      if (f.existsSync()) await f.delete();
    }
    final sizes = {for (final base in metas.keys) base: (await bins[base]?.length()) ?? 0};
    var count = metas.length;
    var total = sizes.values.fold(0, (a, b) => a + b);
    if (count <= maxEntries && total <= maxBytes) return;
    final oldest = metas.keys.toList()..sort((a, b) => metas[a]!.at.compareTo(metas[b]!.at));
    for (final base in oldest) {
      if (count <= maxEntries && total <= maxBytes) break;
      for (final f in [File('$base.meta'), File('$base.bin')]) {
        if (f.existsSync()) await f.delete();
      }
      count--;
      total -= sizes[base]!;
    }
  }

  Future<void> _atomicWrite(File f, List<int> bytes) async {
    // Own temp file per write: two writers of one key never share one.
    final tmp = File('${f.path}.${_temps++}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }
}

/// In memory, for tests and builds without a disk.
class MemoryFileCache implements FileCache {
  final Map<String, CachedFile> files = {};

  @override
  Future<CachedFile?> read(String key) async => files[key];

  @override
  Future<void> write(String key, CachedFile file) async => files[key] = file;

  @override
  Future<void> remove(String key) async => files.remove(key);

  @override
  Future<void> clear() async {
    generation++;
    files.clear();
  }

  @override
  int generation = 0;
}
