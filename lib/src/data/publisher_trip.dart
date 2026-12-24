// A run of an imported trip as the engine shows it from its publisher's live
// data (server#47), made into a trip like Buspilot's own.

import 'live_api.dart' show overlayLiveTrip;
import 'models.dart';

/// The stops of a publisher's run in order, when they are the stops with
/// [stopIds] (refs), one for one; else null. Its sequence numbers are the
/// publisher's and need not be the app's, so the place counts.
List<Json>? publisherStops(Json view, List<String> stopIds) {
  final stops = [
    for (final s in view['stops'] as List? ?? const [])
      if (s is Map && s['sequence'] is num) s.cast<String, dynamic>(),
  ]..sort((a, b) => (a['sequence'] as num).compareTo(b['sequence'] as num));
  if (stops.length != stopIds.length || stops.isEmpty) return null;
  for (final (i, s) in stops.indexed) {
    final stop = s['stop'];
    if (stop is Map && (stop['ref'] ?? stop['id']) != stopIds[i]) return null;
  }
  return stops;
}

/// The trip of a publisher's [view]; [row] adds what the phone knows of it.
TripInstance publisherTrip(Json row, Json view, {required DateTime receivedAt}) {
  final trip = TripInstance(
    overlayLiveTrip({
      'id': view['id'],
      'kind': view['kind'],
      'trip_id': view['tripId'],
      'service_date': view['serviceDate'],
      'publisher': true,
      ...row,
    }, view, receivedAt: receivedAt),
  );
  final over = trip.status == TripStatus.cancelled || trip.status == TripStatus.completed;
  // Where the bus is, but no time, no stop passed and none left out.
  if (!over && !trip.events.any((e) => e.eta != null || e.skipped || e.reached)) trip.json['position_only'] = true;
  return trip;
}
