// Text keys for stop search: kanji, kana (hiragana or katakana) and
// romaji, normalised so that the ways people write one name match.

import 'area_data.dart' show AreaName;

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
  'きゃ': 'kya',
  'きゅ': 'kyu',
  'きょ': 'kyo',
  'しゃ': 'sha',
  'しゅ': 'shu',
  'しょ': 'sho', //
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
  'ぁ': 'a',
  'ぃ': 'i',
  'ぅ': 'u',
  'ぇ': 'e',
  'ぉ': 'o',
  'ゃ': 'ya',
  'ゅ': 'yu',
  'ょ': 'yo',
  'ゔ': 'vu',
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
  var t = _halfWidth(s);
  // Most names are plain ASCII already: skip what cannot match (this runs
  // for every stop name when an area file is read).
  if (!_ascii.hasMatch(t)) {
    t = t
        .replaceAll(_macronA, 'a')
        .replaceAll(_macronI, 'i')
        .replaceAll(_macronU, 'u')
        .replaceAll(_macronE, 'e')
        .replaceAll(_macronO, 'o');
  }
  if (!_lettersOnly.hasMatch(t)) t = t.replaceAll(_notLetter, '');
  String swap(String from, String to) => t.contains(from) ? t.replaceAll(from, to) : t;
  t = swap('tch', 'tt');
  t = swap('sh', 's');
  t = swap('ch', 't');
  t = swap('ts', 't');
  t = swap('ty', 't');
  t = swap('sy', 's');
  t = swap('zy', 'z');
  t = swap('j', 'z');
  t = swap('f', 'h');
  if (t.contains('m')) t = t.replaceAllMapped(_mBeforeLabial, (m) => 'n${m[1]}');
  t = swap('nn', 'n');
  if (t.contains('oh')) t = t.replaceAll(_ohLong, 'o');
  t = swap('ou', 'o');
  t = swap('ei', 'e');
  // A vowel written twice or more counts once ("oo", "aa").
  final b = StringBuffer();
  var prev = -1;
  for (final c in t.codeUnits) {
    if (c == prev && _vowels.contains(c)) continue;
    b.writeCharCode(c);
    prev = c;
  }
  return b.toString();
}

// Compiled once: [romajiKey] runs for every stop name when an area file
// is read (rider-app#175).
final _macronA = RegExp('[āâ]');
final _macronI = RegExp('[īî]');
final _macronU = RegExp('[ūû]');
final _macronE = RegExp('[ēê]');
final _macronO = RegExp('[ōô]');
final _notLetter = RegExp('[^a-z]');
final _lettersOnly = RegExp(r'^[a-z]*$');
final _ascii = RegExp(r'^[\x00-\x7F]*$');
final _mBeforeLabial = RegExp('m([bp])');
final _ohLong = RegExp('oh(?![aeiou])');
final _vowels = 'aeiou'.codeUnits.toSet();
final _latin = RegExp(r'^[\x00-\x7FĀ-ſ！-～\s]+$');

/// Whether [q] is typed in Latin letters (romaji or English), not kana or
/// kanji.
bool isLatinQuery(String q) => _latin.hasMatch(q);

/// The search keys of one stop name, worked out once when the area file
/// is read (in the background, with the file): what the rider types is
/// compared with these on every key press.
class NameKeys {
  NameKeys(AreaName name)
    : ja = kanaKey(name.ja),
      kana = name.reading == null ? null : kanaKey(name.reading!),
      romaji = [
        if (name.reading != null) romajiKey(romajiOf(name.reading!)),
        if (name.en != null) romajiKey(name.en!),
      ].where((k) => k.isNotEmpty).toSet().toList();

  /// The Japanese name ([kanaKey]: katakana as hiragana).
  final String ja;

  /// The reading, if the feed has one.
  final String? kana;

  /// [romajiKey]s of the reading and of the English name.
  final List<String> romaji;
}
