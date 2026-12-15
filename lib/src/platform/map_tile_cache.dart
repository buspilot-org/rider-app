import 'package:maplibre_gl/maplibre_gl.dart' as maplibre;

/// MapLibre's store on the phone: the tiles and style resources of the
/// areas the rider looked at (the ambient cache), including the area around
/// a followed stop. "Delete my data" clears it (rider-app#162).
abstract interface class MapTileCache {
  Future<void> clear();
}

/// Resets MapLibre's offline database: the database file is deleted and
/// made again, empty. The app downloads no offline regions, so the database
/// holds only the ambient cache; replacing the file, rather than deleting
/// its rows, leaves nothing of it behind.
class MapLibreTileCache implements MapTileCache {
  const MapLibreTileCache();

  @override
  Future<void> clear() => maplibre.resetOfflineDatabase();
}

/// For tests and platforms without a map store: nothing to clear.
class NoMapTileCache implements MapTileCache {
  const NoMapTileCache();

  @override
  Future<void> clear() async {}
}
