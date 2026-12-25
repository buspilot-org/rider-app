// The ways a route runs, as a rider chooses between them on the route page
// (rider-app#231). Imported timetables have one pattern for each difference,
// also for the driving times alone, and name it "first stop → last stop".

import 'models.dart';

/// What tells a choice from others with the same [PatternChoice.name].
enum PatternTraitKind {
  /// It stops at [PatternTrait.stop], the others do not.
  via,

  /// It does not stop at [PatternTrait.stop], the others do.
  notVia,

  /// It comes to [PatternTrait.stop] before [PatternTrait.then].
  order,

  /// It comes to [PatternTrait.stop] [PatternTrait.count] times, the others
  /// more or less often.
  times,
}

typedef PatternTrait = ({PatternTraitKind kind, String stop, String? then, int count});

/// One choice: the patterns with the same name and the same stops in the
/// same order. They differ only in driving times (or in the pole at a stop),
/// so their buses belong together.
class PatternChoice {
  const PatternChoice({required this.patterns, required this.name, this.traits = const [], this.number});

  final List<TripPattern> patterns;

  /// "First stop → last stop" in the app's language for imported routes,
  /// else the name the operator gave.
  final String name;

  /// How it differs from the other choices with the same [name]; empty when
  /// the name is enough.
  final List<PatternTrait> traits;

  /// Its place among choices no stop name tells apart (rare), else null.
  final int? number;

  bool has(String? patternId) => patterns.any((p) => p.id == patternId);
}

String _ja(PatternStop s) => s.stopName.values['ja'] ?? s.stopName.resolve('ja');

/// The choices for [patterns] of one route, in the timetable's order.
List<PatternChoice> patternChoices(List<TripPattern> patterns, String lang) {
  final groups = <String, List<_Way>>{};
  for (final p in patterns) {
    final way = _Way(p, lang);
    // Control characters, which no name holds, keep the parts apart.
    (groups[[p.name, for (final s in way.stops) '${s.sequence}\u0001${_ja(s)}'].join('\u0002')] ??= []).add(way);
  }
  final byName = <String, List<List<_Way>>>{};
  for (final g in groups.values) {
    (byName[g.first.name] ??= []).add(g);
  }
  return [
    for (final g in groups.values)
      if (byName[g.first.name]! case final same)
        _choice(g, [
          for (final o in same)
            if (!identical(o, g)) o.first,
        ], same.indexOf(g) + 1),
  ];
}

PatternChoice _choice(List<_Way> group, List<_Way> others, int place) {
  final way = group.first;
  final (traits, left) = _traits(way, others);
  return PatternChoice(
    patterns: [for (final w in group) w.pattern],
    name: way.name,
    traits: traits,
    number: left ? place : null,
  );
}

/// The fewest traits (greedily) that together fit [way] and none of
/// [others], and whether some other is still not told apart.
(List<PatternTrait>, bool) _traits(_Way way, List<_Way> others) {
  var left = others;
  final out = <PatternTrait>[];
  while (left.isNotEmpty) {
    final found = <(PatternTrait, List<_Way>)>[];
    var best = left.length;
    void consider(PatternTraitKind kind, String stop, bool Function(_Way) sharedBy, {String? then, int count = 1}) {
      final rest = left.where(sharedBy).toList();
      if (rest.length > best || rest.length == left.length) return;
      if (rest.length < best) found.clear();
      best = rest.length;
      found.add(((kind: kind, stop: stop, then: then, count: count), rest));
    }

    for (final s in way.counts.keys) {
      consider(PatternTraitKind.via, s, (o) => o.counts.containsKey(s));
    }
    for (final s in {for (final o in left) ...o.counts.keys}) {
      if (!way.counts.containsKey(s)) consider(PatternTraitKind.notVia, s, (o) => !o.counts.containsKey(s));
    }
    // Only where the stops themselves say nothing: the order they come in,
    // then how often one is served.
    if (found.isEmpty) {
      for (final o in left) {
        final (a, b) = way.partsFrom(o);
        if (a == null || b == null || !way.before(a, b)) continue;
        consider(PatternTraitKind.order, a, (x) => x.before(a, b), then: b);
      }
      for (final MapEntry(key: s, value: n) in way.counts.entries) {
        consider(PatternTraitKind.times, s, (o) => o.counts[s] == n, count: n);
      }
    }
    if (found.isEmpty) return (out, true);
    // Of equal ones the kind named first, and of a stretch of stops the one
    // in the middle: it says more about the way than where it turns off.
    final kind = found.first.$1.kind;
    final alike = [
      for (final f in found)
        if (f.$1.kind == kind) f,
    ];
    final (trait, rest) = alike[alike.length ~/ 2];
    out.add(trait);
    left = rest;
  }
  // An order names its stops: "via" one of them says nothing more.
  bool ordered(String stop) => out.any((t) => t.kind == PatternTraitKind.order && (t.stop == stop || t.then == stop));
  out.removeWhere((t) => t.kind == PatternTraitKind.via && ordered(t.stop));
  return (out, false);
}

/// A pattern with its stop names, read once.
class _Way {
  _Way(this.pattern, String lang) : stops = pattern.stops {
    names = [for (final s in stops) s.stopName.resolve(lang)];
    for (final (i, n) in names.indexed) {
      counts[n] = (counts[n] ?? 0) + 1;
      first[n] ??= i;
    }
    // The importer's name is Japanese: say the same in the app's language.
    name = stops.isNotEmpty && pattern.name == '${_ja(stops.first)} → ${_ja(stops.last)}'
        ? '${names.first} → ${names.last}'
        : pattern.name;
  }

  final TripPattern pattern;
  final List<PatternStop> stops;
  late final List<String> names;
  late final String name;

  /// How often each stop is served, in the order of the way.
  final counts = <String, int>{};
  final first = <String, int>{};

  bool before(String a, String b) => first.containsKey(a) && first.containsKey(b) && first[a]! < first[b]!;

  /// The stops this way and [other] have where they first differ.
  (String?, String?) partsFrom(_Way other) {
    for (var i = 0; i < names.length && i < other.names.length; i++) {
      if (names[i] != other.names[i]) return (names[i], other.names[i]);
    }
    return (null, null);
  }
}
