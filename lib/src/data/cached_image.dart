import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

import 'file_cache.dart';

/// An image from the network, kept on the phone across starts
/// (rider-app#145): operator logos and covers. A kept copy shows at once,
/// also without signal; once per app start it is checked in the
/// background with its ETag, and a changed image shows from the next start.
///
/// Decoded no larger than needed to cover a box of [width] × [height]
/// physical pixels (as `BoxFit.cover` draws it), never larger than it was
/// uploaded.
class CachedNetworkImage extends ImageProvider<CachedNetworkImage> {
  const CachedNetworkImage(this.url, {required this.files, this.width, this.height, this.client});

  final String url;
  final FileCache files;
  final int? width;
  final int? height;

  /// For tests; a shared client otherwise.
  final http.Client? client;

  static final http.Client _shared = http.Client();

  /// URLs checked with the server since the app started.
  static final Set<String> _checked = {};

  @visibleForTesting
  static void resetChecked() => _checked.clear();

  @override
  Future<CachedNetworkImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CachedNetworkImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _codec(key, decode), scale: 1.0, debugLabel: url);

  Future<ui.Codec> _codec(CachedNetworkImage key, ImageDecoderCallback decode) async {
    try {
      final bytes = await imageBytes(url, files: files, client: client ?? _shared);
      return await decode(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (w, h) => coverSize(w, h, width: width, height: height),
      );
    } catch (_) {
      // Not kept in the image cache, so it is tried again once the signal
      // is back (as NetworkImage does).
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  /// The decode size of a [w] × [h] image that covers a [width] × [height]
  /// box: scaled down, keeping its proportions, until its shorter side
  /// just covers the box; never scaled up.
  @visibleForTesting
  static ui.TargetImageSize coverSize(int w, int h, {int? width, int? height}) {
    if (w <= 0 || h <= 0) return const ui.TargetImageSize();
    final sx = width == null ? 0.0 : width / w;
    final sy = height == null ? 0.0 : height / h;
    final scale = sx > sy ? sx : sy;
    if (scale <= 0 || scale >= 1) return const ui.TargetImageSize();
    return ui.TargetImageSize(width: (w * scale).ceil(), height: (h * scale).ceil());
  }

  /// The bytes of [url]: the kept copy (checked once per start in the
  /// background), else loaded and kept.
  @visibleForTesting
  static Future<Uint8List> imageBytes(String url, {required FileCache files, required http.Client client}) async {
    final key = 'image:$url';
    final kept = await files.read(key);
    if (kept != null) {
      if (_checked.add(url)) unawaited(_check(url, key, kept, files, client));
      return kept.bytes;
    }
    final res = await client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw NetworkImageLoadException(statusCode: res.statusCode, uri: Uri.parse(url));
    }
    _checked.add(url);
    unawaited(files.write(key, CachedFile(res.bodyBytes, tag: res.headers['etag'])));
    return res.bodyBytes;
  }

  static Future<void> _check(String url, String key, CachedFile kept, FileCache files, http.Client client) async {
    try {
      final res = await client
          .get(Uri.parse(url), headers: {'If-None-Match': ?kept.tag})
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        await files.write(key, CachedFile(res.bodyBytes, tag: res.headers['etag']));
      } else if (res.statusCode == 404 || res.statusCode == 400) {
        // Removed in Office (Storage answers 400 for a missing object).
        await files.remove(key);
      }
    } catch (e) {
      // Offline: the kept copy stays; checked again at the next start.
      _checked.remove(url);
      debugPrint('Image not checked: $e');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CachedNetworkImage && other.url == url && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(url, width, height);

  @override
  String toString() => 'CachedNetworkImage("$url")';
}
