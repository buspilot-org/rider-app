// Editions of a line in an area file (rider-app#233). Some publishers put
// the date of the timetable edition in their route ids and list the current
// and the next edition together: `…_20261202` runs until 28 December,
// `…_20261229` from the 29th. For the rider that is one line.

import '../data/models.dart' show dateOnly;
import 'area_data.dart';

/// One edition of a line: its route and the first and last day it runs.
typedef Edition = ({String routeId, DateTime first, DateTime last});

/// Editions follow each other within this many days, as on the server
/// (server#498).
const maxEditionGapDays = 31;

/// [id] without the dates in it (YYYYMMDD): the same for each edition of a
/// line, and another one for a parallel route of its name. A ref has the
/// publisher's id encoded (`平日20261202` as `…%A520261202`), so it is decoded
/// first: a digit of the code would hide the date.
String undatedId(String id) =>
    _decoded(id).replaceAll(RegExp(r'(?<!\d)20\d\d(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])(?!\d)'), '*');

String _decoded(String id) {
  try {
    return Uri.decodeComponent(id);
  } on ArgumentError {
    return id; // Not encoded.
  } on FormatException {
    return id;
  }
}

typedef _Name = (int op, String? ja, String? en, String? shortName, int? type);

class _Route {
  _Route(this.id, this.first, this.last, this.ways);
  final String id;
  late final undated = undatedId(id);
  final DateTime first;
  final DateTime last;

  /// Its lists of stops, each with the direction.
  final Set<String> ways;

  bool isBefore(_Route next) {
    final days = next.first.difference(last).inDays;
    return days > 0 && days <= maxEditionGapDays && undated == next.undated && ways.any(next.ways.contains);
  }
}

/// Finds the editions of the routes of [area], with the rule the server has
/// for routes that are in one file (`next` in `gtfs/src/editions.ts`): an id
/// equal apart from the date in it, the same operator, name, short name and
/// type, a list of stops in common, and days that follow each other. A route
/// whose id has no date is never an edition: it can pause for a route of
/// another id and come back (server#504, #244). The next edition must be the
/// only one that fits, and the route its only previous one. Worked out for
/// the names asked for, once.
class AreaEditions {
  AreaEditions(this.area);

  final AreaData area;

  static _Name _nameOf(AreaRoute r) => (r.op, r.name.ja, r.name.en, r.shortName, r.type);

  late final _sameName = () {
    final out = <_Name, List<int>>{};
    for (final (i, r) in area.routes.indexed) {
      (out[_nameOf(r)] ??= []).add(i);
    }
    return out;
  }();

  late final _patternsOf = () {
    final out = <int, List<int>>{};
    for (final (i, p) in area.patterns.indexed) {
      (out[p.route] ??= []).add(i);
    }
    return out;
  }();

  final _days = <int, ({DateTime first, DateTime last})?>{};
  final _found = <_Name, Map<String, List<Edition>>>{};

  /// The editions of the line of route [index], in order; empty when the
  /// route is the only one.
  List<Edition> of(int index) {
    final name = _nameOf(area.routes[index]);
    final same = _sameName[name]!;
    if (same.length < 2) return const [];
    return (_found[name] ??= _lines(same))[area.routes[index].id] ?? const [];
  }

  Map<String, List<Edition>> _lines(List<int> indexes) {
    final routes = [for (final i in indexes) ?_route(i)];
    final next = <_Route, _Route>{};
    for (final r in routes) {
      final n = _firstAlone(routes.where(r.isBefore));
      if (n != null && _lastAlone(routes.where((x) => x.isBefore(n))) == r) next[r] = n;
    }
    final later = next.values.toSet();
    final out = <String, List<Edition>>{};
    for (final start in routes) {
      if (later.contains(start) || next[start] == null) continue;
      final line = <Edition>[];
      for (_Route? r = start; r != null; r = next[r]) {
        line.add((routeId: r.id, first: r.first, last: r.last));
      }
      for (final e in line) {
        out[e.routeId] = line;
      }
    }
    return out;
  }

  /// The first to start, unless another one runs at the same time.
  static _Route? _firstAlone(Iterable<_Route> among) {
    final l = among.toList()..sort((a, b) => a.first.compareTo(b.first));
    return l.isEmpty || l.length > 1 && !l[1].first.isAfter(l[0].last) ? null : l[0];
  }

  /// The last to end, unless another one runs at the same time.
  static _Route? _lastAlone(Iterable<_Route> among) {
    final l = among.toList()..sort((a, b) => b.last.compareTo(a.last));
    return l.isEmpty || l.length > 1 && !l[1].last.isBefore(l[0].first) ? null : l[0];
  }

  _Route? _route(int index) {
    DateTime? first, last;
    final ways = <String>{};
    for (final p in _patternsOf[index] ?? const <int>[]) {
      final pattern = area.patterns[p];
      for (final t in area.tripsOf[p] ?? const <int>[]) {
        final calendar = area.trips[t].calendar;
        final days = _days.putIfAbsent(calendar, () => _daysOf(area.calendars[calendar]));
        if (days == null) continue;
        if (first == null || days.first.isBefore(first)) first = days.first;
        if (last == null || days.last.isAfter(last)) last = days.last;
        ways.add('${pattern.direction} ${pattern.stops.join(' ')}');
      }
    }
    return first == null ? null : _Route(area.routes[index].id, first, last!, ways);
  }

  /// The first and last day the calendar really runs; null if it never does.
  static ({DateTime first, DateTime last})? _daysOf(AreaCalendar c) {
    var from = dateOnly(c.start ?? DateTime.utc(2000));
    var to = dateOnly(c.end ?? DateTime.utc(2100));
    for (final (a, b) in c.added) {
      if (a.isBefore(from)) from = a;
      if (b.isAfter(to)) to = b;
    }
    const day = Duration(days: 1);
    while (!from.isAfter(to) && !c.runsOn(from)) {
      from = from.add(day);
    }
    while (!to.isBefore(from) && !c.runsOn(to)) {
      to = to.subtract(day);
    }
    return from.isAfter(to) ? null : (first: from, last: to);
  }
}
