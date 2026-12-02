// Stop search on the phone: kanji, kana (hiragana or katakana) and romaji.
// What the rider types never leaves the device.

import 'dart:math' as math;

import 'area_data.dart';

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
List<StopGroup> stopPlaces(AreaData area) {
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

/// Full-width ASCII and the ideographic space become half-width; letters
/// become lower case.
String _halfWidth(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0xFF01 && r <= 0xFF5E) {
      b.writeCharCode(r - 0xFEE0);
    } else if (r == 0x3000) {
      b.write(' ');
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString().toLowerCase();
}

/// Katakana become hiragana; the long vowel mark, spaces and punctuation go.
String kanaKey(String s) {
  final b = StringBuffer();
  for (final r in _halfWidth(s).runes) {
    if (r >= 0x30A1 && r <= 0x30F6) {
      b.writeCharCode(r - 0x60);
    } else if (r == 0x30FC || r == 0x30FB || r == 0x3001 || r == 0x3002 || r == 0x20 || r == 0x2D) {
      // ー ・ 、 。 space -
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

const _kana = {
  'きゃ': 'kya', 'きゅ': 'kyu', 'きょ': 'kyo', 'しゃ': 'sha', 'しゅ': 'shu', 'しょ': 'sho', //
  'ちゃ': 'cha', 'ちゅ': 'chu', 'ちょ': 'cho', 'にゃ': 'nya', 'にゅ': 'nyu', 'にょ': 'nyo',
  'ひゃ': 'hya', 'ひゅ': 'hyu', 'ひょ': 'hyo', 'みゃ': 'mya', 'みゅ': 'myu', 'みょ': 'myo',
  'りゃ': 'rya', 'りゅ': 'ryu', 'りょ': 'ryo', 'ぎゃ': 'gya', 'ぎゅ': 'gyu', 'ぎょ': 'gyo',
  'じゃ': 'ja', 'じゅ': 'ju', 'じょ': 'jo', 'ぢゃ': 'ja', 'ぢゅ': 'ju', 'ぢょ': 'jo',
  'びゃ': 'bya', 'びゅ': 'byu', 'びょ': 'byo', 'ぴゃ': 'pya', 'ぴゅ': 'pyu', 'ぴょ': 'pyo',
  'あ': 'a', 'い': 'i', 'う': 'u', 'え': 'e', 'お': 'o',
  'か': 'ka', 'き': 'ki', 'く': 'ku', 'け': 'ke', 'こ': 'ko',
  'さ': 'sa', 'し': 'shi', 'す': 'su', 'せ': 'se', 'そ': 'so',
  'た': 'ta', 'ち': 'chi', 'つ': 'tsu', 'て': 'te', 'と': 'to',
  'な': 'na', 'に': 'ni', 'ぬ': 'nu', 'ね': 'ne', 'の': 'no',
  'は': 'ha', 'ひ': 'hi', 'ふ': 'fu', 'へ': 'he', 'ほ': 'ho',
  'ま': 'ma', 'み': 'mi', 'む': 'mu', 'め': 'me', 'も': 'mo',
  'や': 'ya', 'ゆ': 'yu', 'よ': 'yo',
  'ら': 'ra', 'り': 'ri', 'る': 'ru', 'れ': 're', 'ろ': 'ro',
  'わ': 'wa', 'ゐ': 'i', 'ゑ': 'e', 'を': 'o', 'ん': 'n',
  'が': 'ga', 'ぎ': 'gi', 'ぐ': 'gu', 'げ': 'ge', 'ご': 'go',
  'ざ': 'za', 'じ': 'ji', 'ず': 'zu', 'ぜ': 'ze', 'ぞ': 'zo',
  'だ': 'da', 'ぢ': 'ji', 'づ': 'zu', 'で': 'de', 'ど': 'do',
  'ば': 'ba', 'び': 'bi', 'ぶ': 'bu', 'べ': 'be', 'ぼ': 'bo',
  'ぱ': 'pa', 'ぴ': 'pi', 'ぷ': 'pu', 'ぺ': 'pe', 'ぽ': 'po',
  'ぁ': 'a', 'ぃ': 'i', 'ぅ': 'u', 'ぇ': 'e', 'ぉ': 'o', 'ゃ': 'ya', 'ゅ': 'yu', 'ょ': 'yo', 'ゔ': 'vu',
};

/// Hepburn romaji of a kana reading ("そうごうびょういん" → "sougoubyouin").
/// Characters that are not kana are dropped.
String romajiOf(String reading) {
  final s = kanaKey(reading);
  final b = StringBuffer();
  var doubleNext = false;
  for (var i = 0; i < s.length; i++) {
    final two = i + 1 < s.length ? s.substring(i, i + 2) : null;
    String? r;
    if (two != null && _kana.containsKey(two)) {
      r = _kana[two];
      i++;
    } else if (s[i] == 'っ') {
      doubleNext = true;
      continue;
    } else {
      r = _kana[s[i]];
    }
    if (r == null) continue;
    if (doubleNext) {
      b.write(r.startsWith('ch') ? 't' : r[0]);
      doubleNext = false;
    }
    b.write(r);
  }
  return b.toString();
}

/// A lossy romaji key, the same for the ways people write one name:
/// Hepburn or Kunrei, long vowels written or not, macrons, hyphens.
/// "Sōgō Byōin", "sogobyoin" and "sougou-byouin" all give "sogobyoin".
String romajiKey(String s) {
  var t = _halfWidth(s)
      .replaceAll(RegExp('[āâ]'), 'a')
      .replaceAll(RegExp('[īî]'), 'i')
      .replaceAll(RegExp('[ūû]'), 'u')
      .replaceAll(RegExp('[ēê]'), 'e')
      .replaceAll(RegExp('[ōô]'), 'o')
      .replaceAll(RegExp('[^a-z]'), '');
  t = t
      .replaceAll('tch', 'tt')
      .replaceAll(RegExp('sh'), 's')
      .replaceAll(RegExp('ch'), 't')
      .replaceAll(RegExp('ts'), 't')
      .replaceAll(RegExp('ty'), 't')
      .replaceAll(RegExp('sy'), 's')
      .replaceAll(RegExp('zy'), 'z')
      .replaceAll('j', 'z')
      .replaceAll('f', 'h')
      .replaceAllMapped(RegExp('m([bp])'), (m) => 'n${m[1]}')
      .replaceAll('nn', 'n')
      .replaceAllMapped(RegExp('oh(?![aeiou])'), (m) => 'o')
      .replaceAll('ou', 'o')
      .replaceAll('ei', 'e')
      .replaceAllMapped(RegExp('([aeiou])\\1+'), (m) => m[1]!);
  return t;
}

bool _isLatin(String q) => RegExp(r'^[\x00-\x7FĀ-ſ！-～\s]+$').hasMatch(q);

class _Keys {
  /// Keys from every pole's name: operators may give one place different
  /// readings or English names, and each must find it.
  _Keys(Iterable<AreaName> names)
    : ja = kanaKey(names.first.ja),
      kana = {
        for (final n in names)
          if (n.reading != null) kanaKey(n.reading!),
      },
      romaji = {
        for (final n in names) ...[
          if (n.reading != null) romajiKey(romajiOf(n.reading!)),
          if (n.en != null) romajiKey(n.en!),
        ],
      }..remove('');

  final String ja;
  final Set<String> kana;
  final Set<String> romaji;

  /// 0: no match; higher is better (starts with the query, then contains).
  int score(String q, {required bool latin}) {
    if (latin) {
      final k = romajiKey(q);
      if (k.isEmpty) return 0;
      if (romaji.any((r) => r.startsWith(k))) return 2;
      if (romaji.any((r) => r.contains(k))) return 1;
      return 0;
    }
    final k = kanaKey(q);
    if (k.isEmpty) return 0;
    if (ja.startsWith(k) || kana.any((r) => r.startsWith(k))) return 2;
    if (ja.contains(k) || kana.any((r) => r.contains(k))) return 1;
    return 0;
  }
}

/// Search over the stops of the downloaded areas. Build once per set of
/// area files; [search] is cheap enough to run on every key press.
class StopIndex {
  StopIndex(List<AreaData> areas) {
    for (final a in areas) {
      for (final g in stopPlaces(a)) {
        _entries.add((group: g, keys: _Keys([for (final s in g.stopIndexes) a.stops[s].name])));
      }
    }
  }

  final _entries = <({StopGroup group, _Keys keys})>[];

  bool get isEmpty => _entries.isEmpty;

  /// Stop groups matching [query], best first, at most [limit].
  List<StopGroup> search(String query, {int limit = 50}) {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final latin = _isLatin(q);
    final hits = <({StopGroup group, int score})>[];
    for (final e in _entries) {
      final s = e.keys.score(q, latin: latin);
      if (s > 0) hits.add((group: e.group, score: s));
    }
    hits.sort((a, b) {
      final c = b.score.compareTo(a.score);
      if (c != 0) return c;
      final l = a.group.name.ja.length.compareTo(b.group.name.ja.length);
      return l != 0 ? l : a.group.name.ja.compareTo(b.group.name.ja);
    });
    return [for (final h in hits.take(limit)) h.group];
  }
}
