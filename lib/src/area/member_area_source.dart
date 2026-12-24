// The signed-in area files (rider-app#199, `docs/area-files.md` "Signed-in
// files" in the server repository): the same format as the public ones, for
// operators whose timetables we may show in the app but not hand out (ODPT
// Basic License). They need the anonymous device's access token, which goes to
// these addresses of the engine only, never to a public one.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'area_service.dart';

class MemberAreaSource implements AreaSource {
  MemberAreaSource({required String baseUrl, required this.token, http.Client? client})
    : _base = Uri.parse(baseUrl),
      _client = client ?? http.Client();

  final Uri _base;
  final http.Client _client;

  /// The current Supabase access token (with `force`: refreshed first), or
  /// null when not signed in.
  final Future<String?> Function({bool force}) token;

  static const _path = '/v1/member/areas';
  static final _filePath = RegExp(r'^/v1/member/areas/[A-Za-z0-9_-]+/[A-Za-z0-9_-]+\.json$');

  @override
  Future<CatalogueAnswer> fetchCatalogue({String? etag}) async {
    final r = await _get(_base.resolve(_path), const Duration(seconds: 20), etag: etag);
    if (r.statusCode == 304) return (body: null, etag: etag);
    // An engine without these files: there are none.
    if (r.statusCode == 404) return (body: jsonEncode({'v': 1, 'areas': const <Object>[]}), etag: null);
    if (r.statusCode != 200) throw HttpException('member area catalogue: ${r.statusCode}');
    return (body: utf8.decode(r.bodyBytes), etag: r.headers['etag']);
  }

  @override
  Future<Uint8List> fetchAreaFile(String url) async {
    final uri = _base.resolve(url);
    // The token goes along: only to where these files are.
    if (uri.origin != _base.origin || uri.hasQuery || !_filePath.hasMatch(uri.path)) {
      throw const FormatException('member area file: unexpected address');
    }
    final r = await _get(uri, const Duration(seconds: 60));
    if (r.statusCode == 404) throw AreaFileGone(url);
    if (r.statusCode != 200) throw HttpException('member area file: ${r.statusCode}');
    return r.bodyBytes;
  }

  /// GET with the token; without a session, or when it is refused (401), once
  /// more with a refreshed one.
  Future<http.Response> _get(Uri uri, Duration timeout, {String? etag}) async {
    Future<http.Response> send(String t) async {
      // No redirects: they could lead the token elsewhere.
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers.addAll({'Authorization': 'Bearer $t', 'If-None-Match': ?etag});
      return http.Response.fromStream(await _client.send(request));
    }

    final first = await token();
    var response = first == null ? null : await send(first).timeout(timeout);
    if (response == null || response.statusCode == 401) {
      final fresh = await token(force: true);
      if (fresh == null) throw const AreaUnauthorized();
      response = await send(fresh).timeout(timeout);
    }
    if (response.statusCode == 401) throw const AreaUnauthorized();
    if (response.statusCode == 429 || response.statusCode == 503) {
      final seconds = int.tryParse(response.headers['retry-after'] ?? '');
      throw AreaBusy(seconds == null || seconds < 0 ? null : Duration(seconds: seconds));
    }
    return response;
  }
}
