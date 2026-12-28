import 'dart:async';

import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/platform/stop_map_store.dart';

/// MapLibre's offline regions in memory: what was downloaded and deleted.
class FakeStopMapStore implements StopMapStore {
  FakeStopMapStore({this.wifi = true});

  bool wifi;
  final kept = <KeptStopMap>[];
  final downloads = <String>[];
  final deleted = <int>[];
  int _nextId = 1;

  /// Downloads of these stops fail (signal lost).
  final failing = <String>{};

  /// When set, each download waits for it.
  Completer<void>? gate;

  /// The id the next download gets (MapLibre may reuse a replaced one).
  int? reuseId;

  /// Where each style looks for its tiles now (missing: not known).
  final addresses = <String, String>{};

  @override
  Future<String?> tileAddress(String style) async => addresses[style];

  KeptStopMap add(String stopId, String style, DateTime? at, {String? tiles}) {
    final k = KeptStopMap(id: _nextId++, stopId: stopId, style: style, at: at, tiles: tiles);
    kept.add(k);
    return k;
  }

  @override
  Future<List<KeptStopMap>> list() async => List.of(kept);

  @override
  Future<int> download({
    required String stopId,
    required String style,
    required LngLat at,
    required DateTime now,
    bool Function()? stopped,
  }) async {
    downloads.add('$stopId@$style');
    if (gate case final g?) await g.future;
    if (failing.contains(stopId)) throw Exception('signal lost');
    final id = reuseId ?? _nextId++;
    reuseId = null;
    kept.removeWhere((k) => k.id == id);
    kept.add(KeptStopMap(id: id, stopId: stopId, style: style, at: now, tiles: addresses[style]));
    return id;
  }

  @override
  Future<void> delete(int id) async {
    deleted.add(id);
    kept.removeWhere((k) => k.id == id);
  }

  /// Wi-Fi goes after this many downloads (null: stays).
  int? wifiFor;

  @override
  Future<bool> onWifi() async => wifi && (wifiFor == null || downloads.length < wifiFor!);

  @override
  bool get keeps => true;
}
