import 'package:flutter/foundation.dart';

import '../data/ewkb.dart' show LngLat;
import '../platform/stop_map_store.dart';

/// Keeps the map around each followed stop on the phone, so it still shows
/// with weak or no signal (rider-app#145). Part of `AppState`.
///
/// Areas of stops no longer followed, or of a map style no longer used
/// (another language), go at once. New areas, areas cut off halfway and
/// areas older than [maxAge] are downloaded on Wi-Fi only, one at a time.
class StopMaps {
  StopMaps(this.store, {required this.clock});

  final StopMapStore store;
  final DateTime Function() clock;

  /// A kept area is downloaded again after this long: shops, roads and
  /// names change, and the map must not stay old for ever.
  static const maxAge = Duration(days: 30);

  bool _running = false;
  (Map<String, LngLat>, List<String>)? _next;

  /// Bumped by [stop]: a sync that is running ends at its next step.
  int _generation = 0;

  /// Brings the kept areas in line with [stops] (the followed stops with
  /// their places) and [styles] (the style URLs to keep each in). A call
  /// while one runs is done after it, with the newest values.
  Future<void> sync(Map<String, LngLat> stops, List<String> styles) async {
    _next = (stops, styles);
    if (_running) return;
    _running = true;
    try {
      while (_next != null) {
        final (stops, styles) = _next!;
        _next = null;
        try {
          await _syncOnce(stops, styles);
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

  Future<void> _syncOnce(Map<String, LngLat> stops, List<String> styles) async {
    final generation = _generation;
    bool stopped() => generation != _generation;
    String key(String stop, String style) => '$stop\n$style';

    final kept = await store.list();
    final wanted = {
      for (final stop in stops.keys)
        for (final style in styles) key(stop, style),
    };
    final byKey = <String, List<KeptStopMap>>{};
    for (final k in kept) {
      if (stopped()) return;
      final id = key(k.stopId, k.style);
      if (wanted.contains(id)) {
        (byKey[id] ??= []).add(k);
      } else {
        await _delete(k);
      }
    }

    final now = clock();
    bool fresh(KeptStopMap k) => k.at != null && now.difference(k.at!) < maxAge && !now.isBefore(k.at!);
    final due = [
      for (final stop in stops.keys)
        for (final style in styles)
          if (!(byKey[key(stop, style)] ?? const []).any(fresh)) (stop, style),
    ];
    if (due.isEmpty || stopped()) return;
    if (!await store.onWifi()) return;
    for (final (stop, style) in due) {
      if (stopped()) return;
      // A failure (signal lost) ends this round; the next sync goes on.
      final id = await store.download(stopId: stop, style: style, at: stops[stop]!, now: now);
      // Earlier areas of this stop and style (the stop moved) go. The same
      // area the download replaced is gone already, and its id may be the
      // new area's.
      for (final old in byKey[key(stop, style)] ?? const <KeptStopMap>[]) {
        if (old.id != id) await _delete(old);
      }
    }
  }

  Future<void> _delete(KeptStopMap k) async {
    try {
      await store.delete(k.id);
    } catch (e) {
      // Already replaced by a download of the same area.
      debugPrint('Stop map ${k.id} not deleted: $e');
    }
  }
}
