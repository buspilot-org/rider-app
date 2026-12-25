import '../data/models.dart';
import '../data/publisher_notices.dart';
import '../data/publisher_trip.dart';

/// The runs of imported routes whose publisher tells where its buses are and
/// how late they run (server#47), as the engine last told them. Part of
/// `LiveStreams`.
///
/// They are not trips of the database: they have no row there, are never
/// asked again by trip, and never reach the phone's copy of the last state.
/// A run the engine no longer lists (the publisher's data is too old) is
/// gone, and the timetable's times count again; so do they when the
/// connection has been lost for [maxAge]. With them the publisher's notices
/// (server#91), which count longer.
class PublisherRuns {
  final Map<String, _RouteRuns> _routes = {};
  int _version = 0;

  /// When a route was last forgotten, and all of them: an answer asked for
  /// before that must not bring anything back.
  final Map<String, DateTime> _forgotten = {};
  DateTime? _cleared;

  /// How long the last state counts once its route does not stream any more.
  static const maxAge = Duration(minutes: 1);

  /// How long the last notices do: a text about the day is still right when
  /// the phone has had no signal for a while.
  static const noticeMaxAge = Duration(hours: 1);

  /// All runs of [routeId] as of [now]. A poll says when it [asked]: what a
  /// stream told after that is newer.
  void replace(String routeId, List<Json> views, DateTime now, {DateTime? asked, List<PublisherNotice> notices = const []}) {
    final before = _routes[routeId];
    if (asked != null) {
      // A time still to come: the phone's clock was set back, it says nothing.
      bool newer(DateTime? at) => at != null && at.isAfter(asked) && !at.isAfter(now);
      if (newer(before?.changed) || newer(_forgotten[routeId]) || newer(_cleared)) return;
    }
    _routes[routeId] = _RouteRuns({
      for (final v in views)
        if (v['id'] case final String id) id: v,
    }, notices, now);
    _version++;
  }

  /// The runs that changed, and the ids of those [removed]. [notices]: null
  /// when nothing was said about them.
  void merge(
    String routeId,
    List<Json> views,
    Iterable<String> removed,
    DateTime now, {
    List<PublisherNotice>? notices,
  }) {
    final before = _routes[routeId];
    _routes[routeId] = _RouteRuns({
      ...?before?.views,
      for (final v in views)
        if (v['id'] case final String id) id: v,
    }..removeWhere((id, _) => removed.contains(id)), notices ?? before?.notices ?? const [], now);
    _version++;
  }

  void forget(String routeId, DateTime now) {
    _forgotten[routeId] = now;
    if (_routes.remove(routeId) != null) _version++;
  }

  void clear(DateTime now) {
    _cleared = now;
    _forgotten.clear();
    _routes.clear();
    _version++;
  }

  /// The runs of [routeId] at [now]; none when they are too old. [streaming]:
  /// its topic delivers, so what it told last is still so.
  List<Json> views(String routeId, DateTime now, {required bool streaming}) {
    final route = _routes[routeId];
    if (route == null) return const [];
    if (streaming) {
      route.at = now;
    } else if (now.difference(route.at).abs() > maxAge) {
      return const [];
    }
    return route.views.values.toList();
  }

  /// What the publisher of [routeId] tells riders at [now].
  List<PublisherNotice> notices(String routeId, DateTime now, {required bool streaming}) {
    final route = _routes[routeId];
    if (route == null) return const [];
    if (streaming) {
      route.at = now;
    } else if (now.difference(route.at).abs() > noticeMaxAge) {
      return const [];
    }
    return [
      for (final n in route.notices)
        if (n.shownAt(now)) n,
    ];
  }

  Catalog? _catalog;
  String? _key;
  List<TripInstance> _instances = const [];

  /// The runs as trips of [catalog] at [now]. The same list as before while
  /// nothing changed.
  List<TripInstance> instances(Catalog catalog, DateTime now, {required bool Function(String routeId) streaming}) {
    if (_routes.isEmpty) return const [];
    final live = {
      for (final id in _routes.keys) id: views(id, now, streaming: streaming(id)),
    }..removeWhere((_, views) => views.isEmpty);
    final key = '$_version|${live.keys.join('|')}';
    if (identical(catalog, _catalog) && key == _key) return _instances;
    _catalog = catalog;
    _key = key;
    return _instances = [
      for (final e in live.entries)
        if (catalog.route(e.key) case final route?)
          for (final v in e.value) ?_instance(route, v, _routes[e.key]!.changed),
    ];
  }

  /// [view] as a run of the pattern of [route] that has its trip; null when
  /// the timetable on the phone does not have the trip, or other stops for
  /// it: better the timetable than times at the wrong stops. A cancelled run
  /// needs no stops.
  static TripInstance? _instance(BusRoute route, Json view, DateTime receivedAt) {
    final tripId = view['tripId'];
    if (tripId is! String || view['serviceDate'] is! String) return null;
    for (final pattern in route.patterns) {
      if (!pattern.trips.any((t) => t.id == tripId)) continue;
      final places = [for (final s in pattern.stops) (id: s.stopId, sequence: s.sequence)];
      final stops = publisherStops(view, [for (final p in places) p.id]);
      if (stops == null && view['status'] != 'cancelled') return null;
      return publisherTrip(
        {
          'pattern_id': pattern.id,
          'route_id': route.id,
          'operator_id': route.operatorId,
        },
        {
          ...view,
          'stops': [
            for (final (i, s) in (stops ?? const <Json>[]).indexed) {...s, 'sequence': places[i].sequence},
          ],
        },
        receivedAt: receivedAt,
      );
    }
    return null;
  }
}

class _RouteRuns {
  _RouteRuns(this.views, this.notices, this.changed) : at = changed;

  /// Trip views by id.
  final Map<String, Json> views;
  final List<PublisherNotice> notices;

  /// When the engine told them.
  final DateTime changed;

  /// When they were last known to be current.
  DateTime at;
}
