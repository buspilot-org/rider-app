import 'dart:async';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as maplibre;

import '../data/ewkb.dart';

/// A map area kept on the phone for one followed stop in one map style
/// (rider-app#145).
class KeptStopMap {
  const KeptStopMap({required this.id, required this.stopId, required this.style, required this.at});

  /// The store's own id, for [StopMapStore.delete].
  final int id;
  final String stopId;

  /// The style URL it was downloaded with (theme and label language).
  final String style;

  /// When it was downloaded in full; null: cut off, to be downloaded again.
  final DateTime? at;
}

/// The map areas around followed stops, downloaded so the map still shows
/// with weak or no signal. MapLibre keeps them in the same database as the
/// tiles the rider looked at, which "Delete my data" resets as a whole.
abstract interface class StopMapStore {
  /// The kept areas.
  Future<List<KeptStopMap>> list();

  /// Downloads the area around [at] for [stopId] in [style]; done when
  /// all of it is on the phone. Returns the area's id.
  Future<int> download({required String stopId, required String style, required LngLat at, required DateTime now});

  Future<void> delete(int id);

  /// Whether the phone is on Wi-Fi (or Ethernet): only then is downloaded.
  Future<bool> onWifi();

  /// Whether this store keeps anything (false: nothing to sync).
  bool get keeps;
}

/// For tests and builds without maps: nothing is kept.
class NoStopMapStore implements StopMapStore {
  const NoStopMapStore();

  @override
  Future<List<KeptStopMap>> list() async => const [];

  @override
  Future<int> download({
    required String stopId,
    required String style,
    required LngLat at,
    required DateTime now,
  }) async => -1;

  @override
  Future<void> delete(int id) async {}

  @override
  Future<bool> onWifi() async => false;

  @override
  bool get keeps => false;
}

/// The area kept around a stop: [radiusKm] to each side.
maplibre.LatLngBounds boundsAround(LngLat at, {double radiusKm = MapLibreStopMapStore.radiusKm}) {
  final dLat = radiusKm / 111.32;
  final dLng = radiusKm / (111.32 * math.cos(at.lat * math.pi / 180));
  return maplibre.LatLngBounds(
    southwest: maplibre.LatLng(at.lat - dLat, at.lng - dLng),
    northeast: maplibre.LatLng(at.lat + dLat, at.lng + dLng),
  );
}

/// MapLibre's offline regions, one per stop and style.
class MapLibreStopMapStore implements StopMapStore {
  const MapLibreStopMapStore();

  /// About 5 km across around the stop: the neighbourhood of the stop.
  static const radiusKm = 2.5;

  /// From the town around the stop down to its streets. The tiles stop at
  /// zoom 14; closer views are drawn from those.
  static const minZoom = 11.0, maxZoom = 15.0;

  /// MapLibre retries a lost connection on its own, on any network; a
  /// download not done after this long is removed, so it stops (no mobile
  /// data), and the next sync on Wi-Fi starts it again.
  static const limit = Duration(minutes: 5);

  static const _kind = 'stop-map';

  @override
  Future<List<KeptStopMap>> list() async {
    final regions = await maplibre.getListOfRegions();
    return [
      for (final r in regions)
        if (r.metadata['kind'] == _kind)
          KeptStopMap(
            id: r.id,
            stopId: r.metadata['stop'] as String? ?? '',
            style: r.metadata['style'] as String? ?? r.definition.mapStyleUrl,
            at: DateTime.tryParse(r.metadata['at'] as String? ?? ''),
          ),
    ];
  }

  @override
  Future<int> download({
    required String stopId,
    required String style,
    required LngLat at,
    required DateTime now,
  }) async {
    final done = Completer<void>();
    final meta = {'kind': _kind, 'stop': stopId, 'style': style};
    // The call answers once the area is made; the tiles follow as events.
    // The same area again replaces the earlier one (one region per area).
    final region = await maplibre.downloadOfflineRegion(
      maplibre.OfflineRegionDefinition(
        bounds: boundsAround(at),
        mapStyleUrl: style,
        minZoom: minZoom,
        maxZoom: maxZoom,
      ),
      metadata: meta,
      onEvent: (e) {
        if (done.isCompleted) return;
        if (e is maplibre.Success) done.complete();
        if (e is maplibre.Error) done.completeError(e.cause);
      },
    );
    try {
      await done.future.timeout(limit);
    } catch (_) {
      try {
        await maplibre.deleteOfflineRegion(region.id);
      } catch (_) {
        // Already gone (replaced, or the database was reset).
      }
      rethrow;
    }
    // Only a complete area has a date; one cut off is downloaded again.
    await maplibre.updateOfflineRegionMetadata(region.id, {...meta, 'at': now.toUtc().toIso8601String()});
    return region.id;
  }

  @override
  Future<void> delete(int id) => maplibre.deleteOfflineRegion(id);

  @override
  Future<bool> onWifi() async {
    final kinds = await Connectivity().checkConnectivity();
    return kinds.contains(ConnectivityResult.wifi) || kinds.contains(ConnectivityResult.ethernet);
  }

  @override
  bool get keeps => true;
}
