// Stop search on the phone: kanji, kana (hiragana or katakana) and romaji.
// What the rider types never leaves the device.

import 'dart:math' as math;

import 'area_data.dart';
import 'area_text.dart';

export 'area_text.dart' show kanaKey, romajiKey, romajiOf;

/// A stop as riders see it: one Japanese name at one place, with all its
/// poles, of every operator that stops there (pole groups in the file are
/// per operator; a station served by three operators is still one stop to
/// a rider, and any of their buses may be the direct one). Stops of the
/// same name far apart (西町 in Toyama and in Kurobe) are separate stops:
/// see [stopPlaces].
class StopGroup {
  StopGroup({required this.area, required this.stopIndexes});

  /// The stops of [area] named [ja].
  factory StopGroup.named(AreaData area, String ja) => StopGroup(
    area: area,
    stopIndexes: [
      for (var i = 0; i < area.stops.length; i++)
        if (area.stops[i].name.ja == ja) i,
    ],
  );

  final AreaData area;

  /// The poles, indexes into [AreaData.stops].
  final List<int> stopIndexes;

  AreaStop get first => area.stops[stopIndexes.first];
  AreaName get name => first.name;

  /// Operators stopping here, in file order.
  List<AreaOperator> get operators => [
    for (final op in {for (final s in stopIndexes) area.stops[s].op}.toList()..sort()) area.operators[op],
  ];

  /// For the service day: all operators of one area share a time zone in
  /// practice (Japan).
  AreaOperator get operator => operators.first;

  /// Number of poles riders can tell apart (per operator's pole group).
  int get poles => stopIndexes.length;

  /// Stable across app starts for the same area version: the name and its
  /// first pole (same-name places elsewhere are other stops).
  String get key => '${area.id}:${name.ja}:${first.id}';

  @override
  bool operator ==(Object other) => other is StopGroup && other.key == key && other.area.version == area.version;

  @override
  int get hashCode => Object.hash(key, area.version);
}

/// Same-name stops closer than this belong to one place. Poles of one stop
/// stand on both sides of a road or around a station square, usually well
/// within 150 m; the bays of a large station bus terminal can be about
/// 300 m apart. Different places sharing a name within a prefecture (town
/// districts like 西町, 本町, 駅前) are kilometres apart. 400 m keeps a
/// terminal together and towns apart.
const samePlaceMetres = 400.0;

double _metres(AreaStop a, AreaStop b) {
  const r = 6371000.0;
  final lat1 = a.lat * math.pi / 180, lat2 = b.lat * math.pi / 180;
  final dLat = lat2 - lat1, dLon = (b.lon - a.lon) * math.pi / 180;
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(lat1) * math.cos(lat2) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(h));
}

/// The stops of [area] as riders see them: same Japanese name and within
/// [samePlaceMetres] of another pole of the place (transitively), across
/// operators.
/// Worked out once per parsed area file (a new version is a new
/// [AreaData]).
List<StopGroup> stopPlaces(AreaData area) => _places[area] ??= _stopPlaces(area);

final _places = Expando<List<StopGroup>>('stop places');

List<StopGroup> _stopPlaces(AreaData area) {
  final byName = <String, List<int>>{};
  for (var i = 0; i < area.stops.length; i++) {
    (byName[area.stops[i].name.ja] ??= []).add(i);
  }
  final places = <StopGroup>[];
  for (final stops in byName.values) {
    // Union-find over the poles of one name (a handful each).
    final parent = [for (var i = 0; i < stops.length; i++) i];
    int root(int i) => parent[i] == i ? i : parent[i] = root(parent[i]);
    for (var i = 0; i < stops.length; i++) {
      for (var j = i + 1; j < stops.length; j++) {
        if (_metres(area.stops[stops[i]], area.stops[stops[j]]) <= samePlaceMetres) parent[root(j)] = root(i);
      }
    }
    final clusters = <int, List<int>>{};
    for (var i = 0; i < stops.length; i++) {
      (clusters[root(i)] ??= []).add(stops[i]);
    }
    for (final c in clusters.values) {
      places.add(StopGroup(area: area, stopIndexes: c));
    }
  }
  return places;
}

/// One stop (place) in the index, with the keys of all its poles' names:
/// operators may give one place different readings or English names, and
/// each must find it.
class _Entry {
  _Entry(this.group, List<NameKeys> keys)
    : name = group.name.ja,
      ja = keys.first.ja,
      kana = {for (final k in keys) ?k.kana}.toList(),
      romaji = {for (final k in keys) ...k.romaji}.toList();

  final StopGroup group;

  /// The Japanese name as shown (for the order of results).
  final String name;
  final String ja;
  final List<String> kana;
  final List<String> romaji;

  /// 0: no match; higher is better (starts with the query, then contains).
  /// [k] is the query's key, worked out once per search.
  int score(String k, {required bool latin}) {
    if (latin) {
      for (final r in romaji) {
        if (r.startsWith(k)) return 2;
      }
      for (final r in romaji) {
        if (r.contains(k)) return 1;
      }
      return 0;
    }
    if (ja.startsWith(k)) return 2;
    for (final r in kana) {
      if (r.startsWith(k)) return 2;
    }
    if (ja.contains(k)) return 1;
    for (final r in kana) {
      if (r.contains(k)) return 1;
    }
    return 0;
  }
}

/// Search over the stops of the downloaded areas. Build once per set of
/// area files (cheap: the name keys come with each file, see
/// [AreaData.stopKeys]); [search] is cheap enough to run on every key
/// press (rider-app#175).
class StopIndex {
  StopIndex(List<AreaData> areas) {
    for (final a in areas) {
      final keys = a.stopKeys;
      for (final g in stopPlaces(a)) {
        _entries.add(_Entry(g, [for (final s in g.stopIndexes) keys[s]]));
      }
    }
  }

  final _entries = <_Entry>[];

  /// Romaji at the end of a kana query, not yet turned into kana.
  static final _converting = RegExp(r'(?<=[^\x00-\x7f])[a-z]+$');

  bool get isEmpty => _entries.isEmpty;

  /// Stop groups matching [query], best first, at most [limit].
  List<StopGroup> search(String query, {int limit = 50}) {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final latin = isLatinQuery(q);
    // The query's key once, not once per stop.
    // Typed with a Japanese keyboard, the field holds what is still being
    // converted: "とやm" is "とや" so far (rider-app#177).
    final k = latin ? romajiKey(q) : kanaKey(q).replaceFirst(_converting, '');
    if (k.isEmpty) return const [];
    // A trailing け may become が once a kanji follows (ひばりケ丘 is
    // ひばりが丘): while typing ひばりケ, look for both.
    final alt = !latin && k.endsWith('け') ? '${k.substring(0, k.length - 1)}が' : null;
    final starts = <_Entry>[];
    final contains = <_Entry>[];
    for (final e in _entries) {
      var score = e.score(k, latin: latin);
      if (alt != null && score < 2) score = math.max(score, e.score(alt, latin: false));
      switch (score) {
        case 2:
          starts.add(e);
        case 1:
          contains.add(e);
      }
    }
    // Names that start with the query first, then the others; shorter
    // names first within each. A short query matches thousands of stops:
    // sort only what can make the list.
    int byName(_Entry a, _Entry b) {
      final l = a.name.length.compareTo(b.name.length);
      return l != 0 ? l : a.name.compareTo(b.name);
    }

    final out = <StopGroup>[for (final e in _best(starts, limit, byName)) e.group];
    if (out.length < limit) {
      out.addAll([for (final e in _best(contains, limit - out.length, byName)) e.group]);
    }
    return out;
  }

  /// The [n] smallest of [list] by [compare], in order, without sorting
  /// all of it.
  static List<_Entry> _best(List<_Entry> list, int n, int Function(_Entry, _Entry) compare) {
    final out = <_Entry>[];
    if (n <= 0) return out;
    for (final e in list) {
      if (out.length == n && compare(e, out.last) >= 0) continue;
      // Insert after equal ones: ties keep the index order, as a stable
      // sort would.
      var lo = 0, hi = out.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (compare(out[mid], e) <= 0) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      out.insert(lo, e);
      if (out.length > n) out.removeLast();
    }
    return out;
  }
}
