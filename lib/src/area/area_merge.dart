// One area from two files (rider-app#199): the public one, the one for
// signed-in clients and the one of the Office operators listed in search
// (server#113) can have the same area (jp-13), with different operators.
// Search, nearby stops and changes between buses then see one area. Indexes
// and pole groups count only inside their own file, so those of the second
// file are moved behind the first's.
//
// This runs on the UI thread, and the two files of a large city have
// hundreds of thousands of trips and visits: those are not copied, each is
// moved when it is first read, and kept for the next time: planning a ride
// reads the same ones over and over (rider-app#205).

import 'dart:collection';
import 'dart:math' as math;

import 'area_data.dart';
import 'area_text.dart' show NameKeys;

/// [a] and [b], two files of one area, as one. [dropA], [dropB]: operators
/// (indexes) left out of each with everything that is theirs.
AreaData mergeAreas(AreaData a, AreaData b, {Set<int> dropA = const {}, Set<int> dropB = const {}}) {
  final version = '${a.version}+${b.version}';
  a = _without(a, dropA);
  b = _without(b, dropB);
  final operators = a.operators.length, routes = a.routes.length, stops = a.stops.length;
  final patterns = a.patterns.length, calendars = a.calendars.length, trips = a.trips.length;
  final groups = a.stops.fold(0, (n, s) => math.max(n, s.group + 1));
  return AreaData.joined(
    id: a.id,
    name: a.name,
    version: version,
    credit: a.credit,
    operators: [
      for (final file in [a, b])
        for (final o in file.operators)
          o.attribution.provider == null && !o.isOffice ? _withSource(o, file.credit) : o,
    ],
    routes: [...a.routes, for (final r in b.routes) r.movedTo(operators + r.op)],
    stops: [...a.stops, for (final s in b.stops) s.movedTo(operators + s.op, groups + s.group)],
    stopKeys: [...a.stopKeys, ...b.stopKeys],
    calendars: [...a.calendars, ...b.calendars],
    patterns: _Joined(
      a.patterns,
      b.patterns,
      (p) => p.movedTo(routes + p.route, [for (final s in p.stops) stops + s]),
    ),
    tripFiles: [a.trips, b.trips],
    trips: _Joined(a.trips, b.trips, (t) => t.movedTo(patterns + t.pattern, calendars + t.calendar)),
    visits: _JoinedLookup(a.visits, b.visits, stops, (v) => (pattern: patterns + v.pattern, position: v.position)),
    tripsOf: _JoinedLookup(a.tripsOf, b.tripsOf, patterns, (t) => trips + t),
  );
}

/// [head], then [tail] with each entry [move]d when it is first read.
class _Joined<T extends Object> extends ListBase<T> {
  _Joined(this.head, this.tail, this.move) : _split = head.length, length = head.length + tail.length;

  final List<T> head;
  final List<T> tail;
  final T Function(T) move;
  final int _split;
  late final List<T?> _moved = List.filled(tail.length, null);

  @override
  final int length;
  @override
  T operator [](int index) {
    if (index < _split) return head[index];
    final i = index - _split;
    return _moved[i] ??= move(tail[i]);
  }

  @override
  set length(int _) => throw UnsupportedError('read only');
  @override
  void operator []=(int _, T _) => throw UnsupportedError('read only');
}

/// [head], and [tail] with its keys behind [offset] and the entries of
/// a list [move]d when it is first read.
class _JoinedLookup<T> extends UnmodifiableMapBase<int, List<T>> {
  _JoinedLookup(this.head, this.tail, this.offset, this.move);

  final Map<int, List<T>> head;
  final Map<int, List<T>> tail;
  final int offset;
  final T Function(T) move;
  final Map<int, List<T>> _moved = {};

  @override
  Iterable<int> get keys => head.keys.followedBy(tail.keys.map((k) => offset + k));

  @override
  List<T>? operator [](Object? key) {
    if (key is! int) return null;
    if (key < offset) return head[key];
    final kept = _moved[key];
    if (kept != null) return kept;
    final list = tail[key - offset];
    return list == null ? null : _moved[key] = List.generate(list.length, (i) => move(list[i]), growable: false);
  }
}

/// [file] without the operators [drop]: seldom (an operator that is just
/// moving from one catalogue to the other), so this one copies.
AreaData _without(AreaData file, Set<int> drop) {
  if (drop.isEmpty) return file;
  // Old index → new index, -1 for what is left out.
  final operators = <AreaOperator>[];
  final ops = List.filled(file.operators.length, -1);
  for (final (i, o) in file.operators.indexed) {
    if (drop.contains(i)) continue;
    ops[i] = operators.length;
    operators.add(o);
  }
  final routes = <AreaRoute>[];
  final routeAt = List.filled(file.routes.length, -1);
  for (final (i, r) in file.routes.indexed) {
    if (ops[r.op] < 0) continue;
    routeAt[i] = routes.length;
    routes.add(r.movedTo(ops[r.op]));
  }
  final stops = <AreaStop>[];
  final stopKeys = <NameKeys>[];
  final stopAt = List.filled(file.stops.length, -1);
  for (final (i, s) in file.stops.indexed) {
    if (ops[s.op] < 0) continue;
    stopAt[i] = stops.length;
    stops.add(s.movedTo(ops[s.op], s.group));
    stopKeys.add(file.stopKeys[i]);
  }
  final patterns = <AreaPattern>[];
  final patternAt = List.filled(file.patterns.length, -1);
  for (final (i, p) in file.patterns.indexed) {
    if (routeAt[p.route] < 0 || p.stops.any((s) => stopAt[s] < 0)) continue;
    patternAt[i] = patterns.length;
    patterns.add(p.movedTo(routeAt[p.route], [for (final s in p.stops) stopAt[s]]));
  }
  return AreaData(
    id: file.id,
    name: file.name,
    version: file.version,
    credit: file.credit,
    operators: operators,
    routes: routes,
    stops: stops,
    stopKeys: stopKeys,
    patterns: patterns,
    calendars: file.calendars,
    trips: [
      for (final t in file.trips)
        if (patternAt[t.pattern] >= 0) t.movedTo(patternAt[t.pattern], t.calendar),
    ],
  );
}

/// A file from before server#213 names its source once for all operators:
/// next to another file's operators each names its own.
AreaOperator _withSource(AreaOperator o, AreaCredit credit) => o.withSource(
  DataSource(name: credit.providerName, url: credit.providerUrl, licenceId: credit.providerLicence),
);
