// Stop search on the phone: kanji, kana (hiragana or katakana) and romaji.
// What the rider types never leaves the device.

import 'area_data.dart';

/// A stop as riders see it: one Japanese name in one area, with all its
/// poles, of every operator that stops there (pole groups in the file are
/// per operator; a station served by three operators is still one stop to
/// a rider, and any of their buses may be the direct one).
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

  /// Stable across app starts for the same area.
  String get key => '${area.id}:${name.ja}';

  @override
  bool operator ==(Object other) => other is StopGroup && other.key == key && other.area.version == area.version;

  @override
  int get hashCode => Object.hash(key, area.version);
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
  _Keys(AreaName n)
    : ja = kanaKey(n.ja),
      kana = n.reading == null ? null : kanaKey(n.reading!),
      romaji = {if (n.reading != null) romajiKey(romajiOf(n.reading!)), if (n.en != null) romajiKey(n.en!)}..remove('');

  final String ja;
  final String? kana;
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
    if (ja.startsWith(k) || (kana?.startsWith(k) ?? false)) return 2;
    if (ja.contains(k) || (kana?.contains(k) ?? false)) return 1;
    return 0;
  }
}

/// Search over the stops of the downloaded areas. Build once per set of
/// area files; [search] is cheap enough to run on every key press.
class StopIndex {
  StopIndex(List<AreaData> areas) {
    for (final a in areas) {
      final byName = <String, List<int>>{};
      for (var i = 0; i < a.stops.length; i++) {
        (byName[a.stops[i].name.ja] ??= []).add(i);
      }
      for (final stops in byName.values) {
        final g = StopGroup(area: a, stopIndexes: stops);
        _entries.add((group: g, keys: _Keys(g.name)));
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
