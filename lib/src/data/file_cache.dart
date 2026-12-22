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
}

/// In the app's cache directory (`answers/`), which the system may empty
/// when space runs low: everything here can be loaded again. At most
/// [maxEntries] answers; the least recently written go first.
class DiskFileCache implements FileCache {
  DiskFileCache({Future<Directory> Function()? root, this.maxEntries = 400})
    : _root = root ?? getApplicationCacheDirectory;

  final Future<Directory> Function() _root;
  final int maxEntries;
  Directory? _dirCache;
  int _writes = 0;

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
      final tag = m['tag'];
      return CachedFile(await body.readAsBytes(), tag: tag is String ? tag : null);
    } catch (e) {
      debugPrint('File cache: read failed: $e');
      return null;
    }
  }

  @override
  Future<void> write(String key, CachedFile file) async {
    try {
      final d = await _dir();
      final n = name(key);
      // Body first, then the meta file that makes it readable: a half
      // written answer is never read.
      await _atomicWrite(File('${d.path}/$n.bin'), file.bytes);
      await _atomicWrite(File('${d.path}/$n.meta'), utf8.encode(jsonEncode({'key': key, 'tag': file.tag})));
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
    final d = Directory('${(await _root()).path}/answers');
    _dirCache = null;
    if (d.existsSync()) await d.delete(recursive: true);
  }

  Future<void> _prune(Directory d) async {
    final metas = <File, DateTime>{};
    await for (final e in d.list()) {
      if (e is File && e.path.endsWith('.meta')) metas[e] = (await e.stat()).modified;
    }
    if (metas.length <= maxEntries) return;
    final oldest = metas.keys.toList()..sort((a, b) => metas[a]!.compareTo(metas[b]!));
    for (final meta in oldest.take(metas.length - maxEntries)) {
      final body = File('${meta.path.substring(0, meta.path.length - 5)}.bin');
      if (meta.existsSync()) await meta.delete();
      if (body.existsSync()) await body.delete();
    }
  }

  static Future<void> _atomicWrite(File f, List<int> bytes) async {
    final tmp = File('${f.path}.tmp');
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
  Future<void> clear() async => files.clear();
}
