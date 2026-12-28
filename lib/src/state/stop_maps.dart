import 'package:flutter/foundation.dart';

import '../data/ewkb.dart' show LngLat;
import '../platform/stop_map_store.dart';

/// Reads the places of some stops; a stop without a known place is left out.
typedef StopPlaces = Future<Map<String, LngLat>> Function(List<String> stopIds);

/// Keeps the map around each followed stop on the phone, so it still shows
/// with weak or no signal (rider-app#145). Part of `AppState`.
///
/// Areas of stops no longer followed, or of a map style no longer used
/// (another language), go at once. New areas, areas cut off halfway, areas
/// older than [maxAge] and areas whose tiles have another address than the
/// map looks for now (blank without signal) are downloaded on Wi-Fi only,
/// one at a time; only for those are the stops' places read. The earlier
/// area stays until the new one is complete.
class StopMaps {
  StopMaps(this.store, {required this.clock});

  final StopMapStore store;
  final DateTime Function() clock;

  /// A kept area is downloaded again after this long: shops, roads and
  /// names change, and the map must not stay old for ever. A stop that was
  /// moved gets its new area then too. MapLibre takes tiles it still has
  /// under the same address from the phone, though, not from the server.
  static const maxAge = Duration(days: 30);

  bool _running = false;
  (Set<String>, List<String>, StopPlaces)? _next;

  /// Bumped by [stop]: a sync that is running ends at its next step.
  int _generation = 0;

  /// Brings the kept areas in line with [followed] (stop ids) and [styles]
  /// (the style URLs to keep each in); [places] is asked only for the stops
  /// with an area to download. A call while one runs is done after it,
  /// with the newest values.
  Future<void> sync(Set<String> followed, List<String> styles, StopPlaces places) async {
    _next = (followed, styles, places);
    if (_running) return;
    _running = true;
    try {
      while (_next != null) {
        final (followed, styles, places) = _next!;
        _next = null;
        try {
          await _syncOnce(followed, styles, places);
        } catch (e) {
          debugPrint('Stop maps not kept: $e');
        }
      }
    } finally {
      _running = false;
    }
  }

  /// Ends a running sync and drops a waiting one ("Delete my data").
  void stop() {
    _generation++;
    _next = null;
  }

  Future<void> _syncOnce(Set<String> followed, List<String> styles, StopPlaces places) async {
    final generation = _generation;
    bool stopped() => generation != _generation;
    String key(String stop, String style) => '$stop\n$style';

    final kept = await store.list();
    final wanted = {
      for (final stop in followed)
        for (final style in styles) key(stop, style),
    };
    final byKey = <String, List<KeptStopMap>>{};
    for (final k in kept) {
      if (stopped()) return;
      final id = key(k.stopId, k.style);
      if (wanted.contains(id)) {
        (byKey[id] ??= []).add(k);
      } else {
        await _delete(k.id);
      }
    }

    final now = clock();
    final tiles = {
      if (byKey.isNotEmpty)
        for (final style in styles) style: await store.tileAddress(style),
    };
    bool fresh(KeptStopMap k) {
      final at = k.at, address = tiles[k.style];
      if (at == null || now.difference(at) >= maxAge || now.isBefore(at)) return false;
      return address == null || k.tiles == address;
    }

    final due = [
      for (final stop in followed)
        for (final style in styles)
          if (!(byKey[key(stop, style)] ?? const []).any(fresh)) (stop, style),
    ];
    if (due.isEmpty || stopped() || !await store.onWifi()) return;
    final at = await places({for (final (stop, _) in due) stop}.toList());
    for (final (stop, style) in due) {
      final place = at[stop];
      if (place == null) continue;
      // Wi-Fi may be gone since the last area.
      if (stopped() || !await store.onWifi()) return;
      final int id;
      try {
        id = await store.download(stopId: stop, style: style, at: place, now: now, stopped: stopped);
      } catch (e) {
        // This area only; the others still go.
        debugPrint('Stop map $stop not downloaded: $e');
        continue;
      }
      if (stopped()) {
        await _delete(id);
        return;
      }
      // Earlier areas of this stop and style go, unless the store gave the
      // new one the same id.
      for (final old in byKey[key(stop, style)] ?? const <KeptStopMap>[]) {
        if (old.id != id) await _delete(old.id);
      }
    }
  }

  Future<void> _delete(int id) async {
    try {
      await store.delete(id);
    } catch (e) {
      // Already gone (the database was reset).
      debugPrint('Stop map $id not deleted: $e');
    }
  }
}
