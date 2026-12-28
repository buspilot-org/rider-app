// The areas kept around followed stops, with MapLibre itself and a map
// server on the phone: what happens without signal once the server's tiles
// have a new address. Needs a device or emulator, but no Supabase:
//
//   flutter test integration_test/stop_maps_tiles_test.dart -d <device>
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:buspilot_rider/src/data/ewkb.dart' show LngLat;
import 'package:buspilot_rider/src/platform/stop_map_store.dart';
import 'package:buspilot_rider/src/state/stop_maps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as maplibre;
import 'package:material_ui/material_ui.dart';

/// A map server on the phone. Its tiles have one layer, named like the data
/// version, that covers the whole tile.
class TileServer {
  TileServer._(this._server) {
    _server.listen(_answer);
  }

  static Future<TileServer> start() async => TileServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  String version = 'v1';

  /// Drops every connection, as without signal (the plugin's setOffline is
  /// Android only).
  bool down = false;

  /// When set, tiles wait for it.
  Completer<void>? gate;
  final asked = <String>[];

  String get origin => 'http://127.0.0.1:${_server.port}';
  String get style => '$origin/style.json';

  Future<void> _answer(HttpRequest r) async {
    if (down) {
      (await r.response.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    final path = r.uri.path;
    asked.add(path);
    final parts = r.uri.pathSegments;
    r.response.headers.set('Cache-Control', 'public, max-age=1');
    if (path == '/style.json') {
      r.response.write(jsonEncode({
        'version': 8,
        'sources': {
          'base': {'type': 'vector', 'url': '$origin/base.json'},
        },
        'layers': [
          for (final (v, colour) in [('v1', '#ff0000'), ('v2', '#00ff00')])
            {'id': v, 'type': 'fill', 'source': 'base', 'source-layer': v, 'paint': {'fill-color': colour}},
        ],
      }));
    } else if (path == '/base.json') {
      r.response.write(jsonEncode({
        'tilejson': '3.0.0', 'minzoom': 0, 'maxzoom': 14,
        'tiles': ['$origin/$version/{z}/{x}/{y}.mvt'],
      }));
    } else if (parts.length == 4 && int.parse(parts[1]) >= MapLibreStopMapStore.minZoom) {
      // Only the zooms of a kept area: a map may start for a moment at the
      // whole world, whose one tile would show at the stop too.
      if (gate case final g?) await g.future;
      r.response.add(_tile(parts.first));
    } else {
      r.response.statusCode = 404;
    }
    await r.response.close();
  }

  static List<int> _tile(String layer) {
    List<int> varint(int n) => n < 128 ? [n] : [n & 127 | 128, ...varint(n >> 7)];
    List<int> bytes(int field, List<int> b) => [field << 3 | 2, ...varint(b.length), ...b];
    int zigzag(int n) => n < 0 ? -n * 2 - 1 : n * 2;
    final square = [
      9, 0, 0, 26, zigzag(4096), 0, 0, zigzag(4096), zigzag(-4096), 0, 15, //
    ].expand(varint).toList();
    final feature = [0x18, 3, ...bytes(4, square)];
    return bytes(3, [...bytes(1, utf8.encode(layer)), ...bytes(2, feature), 0x28, ...varint(4096), 0x78, 2]);
  }

  Future<void> close() => _server.close(force: true);
}

/// The app's store; the emulator may be on "mobile data".
class _Store extends MapLibreStopMapStore {
  const _Store();

  @override
  Future<bool> onWifi() async => true;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const store = _Store();
  const stop = LngLat(135.19, 34.69), elsewhere = LngLat(141.35, 43.06);
  late TileServer server;

  setUp(() async {
    // Not resetOfflineDatabase: MapLibre may then never finish the next
    // download in the same run.
    for (final k in await store.list()) {
      await store.delete(k.id);
    }
    await maplibre.clearAmbientCache();
    server = await TileServer.start();
  });
  tearDown(() => server.close());

  Future<void> sync() => StopMaps(store, clock: DateTime.now).sync({'s'}, [server.style], (_) async => {'s': stop});

  /// The data version a map at [at] shows; null: it stays blank.
  Future<String?> shown(WidgetTester tester, LngLat at) async {
    maplibre.MapLibreMapController? map;
    var loaded = false;
    await tester.pumpWidget(MaterialApp(
      home: maplibre.MapLibreMap(
        key: UniqueKey(),
        styleString: server.style,
        initialCameraPosition: maplibre.CameraPosition(target: maplibre.LatLng(at.lat, at.lng), zoom: 14),
        onMapCreated: (c) => map = c,
        onStyleLoadedCallback: () => loaded = true,
      ),
    ));
    String? found;
    for (var i = 0; i < 25 && found == null; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (!loaded) continue;
      for (final v in ['v1', 'v2']) {
        if ((await map!.queryRenderedFeatures(const Point(200, 200), [v], null)).isNotEmpty) found = v;
      }
    }
    expect(loaded, isTrue, reason: 'the style is on the phone');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 300));
    return found;
  }

  Future<String?> shownOffline(WidgetTester tester, LngLat at) async {
    server.down = true;
    final found = await shown(tester, at);
    server.down = false;
    return found;
  }

  /// The tiles get a new address; the saved TileJSON runs out.
  Future<void> newData() async {
    server
      ..version = 'v2'
      ..asked.clear();
    await Future<void>.delayed(const Duration(seconds: 2));
  }

  testWidgets('a map opened after the change: blank without signal until the next sync', (tester) async {
    await sync();
    expect((await store.list()).single.tiles, contains('/v1/'));
    expect(await shownOffline(tester, stop), 'v1');

    await newData();
    expect(await shown(tester, elsewhere), 'v2');
    expect(await shownOffline(tester, stop), isNull);

    // The earlier area stays until the new one is complete.
    final old = (await store.list()).single;
    server
      ..asked.clear()
      ..gate = Completer<void>();
    final syncing = sync();
    for (var i = 0; i < 50 && !server.asked.any((p) => p.startsWith('/v2/')); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect((await store.list()).where((k) => k.at != null).map((k) => k.id), [old.id]);
    server.gate!.complete();
    await syncing;
    expect((await store.list()).single.tiles, contains('/v2/'));
    expect(await shownOffline(tester, stop), 'v2');

    // Nothing changed: the same area stays. (The server sees no difference:
    // a needless download would take the tiles from the phone.)
    final kept = (await store.list()).single.id;
    await sync();
    expect((await store.list()).single.id, kept);
  });

  testWidgets('no map opened after the change: the kept area still shows', (tester) async {
    await sync();
    final kept = (await store.list()).single.id;
    await newData();
    await sync();
    expect((await store.list()).single.id, kept);
    expect(await shownOffline(tester, stop), 'v1');
    // Why the server's new address is not compared: an area downloaded now
    // is made of what MapLibre has, from the earlier address.
    await store.download(stopId: 's', style: server.style, at: stop, now: DateTime.now());
    expect(server.asked, isEmpty);
    expect(await shownOffline(tester, stop), 'v1');
  });
}
