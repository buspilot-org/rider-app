// A line whose timetable editions are routes of their own (rider-app#233):
// the app shows it once, with the edition that runs today. The editions
// come with the routes of the area files (`area_editions.dart`).
import 'arrivals.dart';
import 'models.dart';

/// The most routes the server takes in one follow (`limit:routes_per_follow`).
const maxRoutesPerFollow = 50;

/// Whether the edition whose last service day is [last] has no bus any more:
/// yesterday's last buses can run after midnight (the server's rule too).
bool editionIsOver(DateTime last, DateTime today) => last.isBefore(previousDay(today));

extension RouteEditions on Catalog {
  DateTime _today(BusRoute r, DateTime now) => serviceDay(locationOf(operator(r.operatorId)), now);

  /// The id shared by all editions of the line of [routeId].
  String lineOf(String routeId) => route(routeId)?.editions.firstOrNull?.routeId ?? routeId;

  /// The editions of the line of [routeId]; just itself without others.
  List<String> editionsOf(String routeId) {
    final editions = route(routeId)?.editions ?? const [];
    return editions.isEmpty ? [routeId] : [for (final e in editions) e.routeId];
  }

  /// The edition of the line of [routeId] that runs today: before the first
  /// one starts or between two the next, after the last one the last.
  /// [routeId] itself where it is the only one, or the catalog lacks it.
  /// It changes at midnight: what the rider looks up then is the new day's
  /// timetable, though yesterday's last bus may still be on its way.
  String editionToday(String routeId, DateTime now) {
    final r = route(routeId);
    if (r == null || r.editions.isEmpty) return routeId;
    final today = _today(r, now);
    final known = r.editions.where((e) => route(e.routeId) != null);
    return (known.where((e) => !e.last.isBefore(today)).firstOrNull ?? known.last).routeId;
  }

  /// [routes] with each line once: of its editions among them the one that
  /// runs today (see [editionToday]), in the place of the first.
  List<BusRoute> eachLineOnce(Iterable<BusRoute> routes, DateTime now) {
    final lines = <String, BusRoute>{};
    for (final r in routes) {
      final line = r.editions.firstOrNull?.routeId ?? r.id;
      final shown = lines[line];
      lines[line] = shown == null ? r : _better(shown, r, now);
    }
    return lines.values.toList();
  }

  BusRoute _better(BusRoute a, BusRoute b, DateTime now) {
    final (first, second) = a.firstDay!.isAfter(b.firstDay!) ? (b, a) : (a, b);
    return first.lastDay!.isBefore(_today(a, now)) ? second : first;
  }

  /// What a follow of the lines of [routeIds] at [stopId] covers: all their
  /// editions that stop there and are not over, so it goes on when the next
  /// one starts.
  List<String> routesToFollow(Iterable<String> routeIds, String stopId, DateTime now) {
    final here = {for (final r in routesAt(stopId)) r.id};
    final all = <String>{
      for (final id in routeIds) ...[
        id,
        for (final e in route(id)?.editions ?? const <RouteEdition>[])
          if (here.contains(e.routeId) && !editionIsOver(e.last, _today(route(id)!, now))) e.routeId,
      ],
    };
    // With very many lines only today's; the server adds the next ones.
    return all.length <= maxRoutesPerFollow ? all.toList() : routeIds.toList();
  }
}
