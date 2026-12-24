// One area from two files (rider-app#199): the public one and the one for
// signed-in clients can both have an area (jp-13), with different operators.
// Search, nearby stops and changes between buses then see one area. Indexes
// and pole groups count only inside their own file, so those of the second
// file are moved behind the first's.

import 'dart:math' as math;

import 'area_data.dart';
import 'area_text.dart' show NameKeys;

/// [a] and [b], two files of one area, as one. [dropA], [dropB]: operators
/// (indexes) left out of each with everything that is theirs.
AreaData mergeAreas(AreaData a, AreaData b, {Set<int> dropA = const {}, Set<int> dropB = const {}}) {
  final operators = <AreaOperator>[];
  final routes = <AreaRoute>[];
  final stops = <AreaStop>[];
  final stopKeys = <NameKeys>[];
  final patterns = <AreaPattern>[];
  final calendars = <AreaCalendar>[];
  final trips = <AreaTrip>[];
  var groups = 0;

  for (final (file, drop) in [(a, dropA), (b, dropB)]) {
    // Old index → new index, -1 for what is left out.
    final ops = List.filled(file.operators.length, -1);
    for (final (i, o) in file.operators.indexed) {
      if (drop.contains(i)) continue;
      ops[i] = operators.length;
      operators.add(o.attribution.provider == null ? _withSource(o, file.credit) : o);
    }
    final routeAt = List.filled(file.routes.length, -1);
    for (final (i, r) in file.routes.indexed) {
      if (ops[r.op] < 0) continue;
      routeAt[i] = routes.length;
      routes.add(r.movedTo(ops[r.op]));
    }
    final stopAt = List.filled(file.stops.length, -1);
    final firstGroup = groups;
    for (final (i, s) in file.stops.indexed) {
      if (ops[s.op] < 0) continue;
      stopAt[i] = stops.length;
      stops.add(s.movedTo(ops[s.op], firstGroup + s.group));
      stopKeys.add(file.stopKeys[i]);
      groups = math.max(groups, firstGroup + s.group + 1);
    }
    final patternAt = List.filled(file.patterns.length, -1);
    for (final (i, p) in file.patterns.indexed) {
      if (routeAt[p.route] < 0 || p.stops.any((s) => stopAt[s] < 0)) continue;
      patternAt[i] = patterns.length;
      patterns.add(p.movedTo(routeAt[p.route], [for (final s in p.stops) stopAt[s]]));
    }
    final firstCalendar = calendars.length;
    calendars.addAll(file.calendars);
    for (final t in file.trips) {
      if (patternAt[t.pattern] < 0) continue;
      trips.add(t.movedTo(patternAt[t.pattern], firstCalendar + t.calendar));
    }
  }
  return AreaData(
    id: a.id,
    name: a.name,
    version: '${a.version}+${b.version}',
    credit: a.credit,
    operators: operators,
    routes: routes,
    stops: stops,
    patterns: patterns,
    calendars: calendars,
    trips: trips,
    stopKeys: stopKeys,
  );
}

/// A file from before server#213 names its source once for all operators:
/// next to another file's operators each names its own.
AreaOperator _withSource(AreaOperator o, AreaCredit credit) => o.withSource(
  DataSource(name: credit.providerName, url: credit.providerUrl, licenceId: credit.providerLicence),
);
