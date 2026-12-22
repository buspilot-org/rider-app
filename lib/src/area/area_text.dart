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

/// The one key for the ways a Japanese name is written (rider-app#177):
/// - katakana become hiragana, half-width katakana and separate voiced
///   marks (゛゜) become full kana;
/// - the long vowel mark and dashes used as it, spaces, ・ 、 。 and
///   brackets go;
/// - ヶ and ヵ are が (ひばりヶ丘, ひばりが丘); ケ (け) and が count as one
///   after a kanji (桔梗ケ原) or between kana and a kanji (ひばりケ丘);
///   之 after a kanji is の (久之浜, 久の浜; ノ is の already);
/// - common old kanji forms become the everyday ones (澤 → 沢), and kanji
///   numerals 〇–九 become digits (一丁目, １丁目).
/// Small kana stay: [romajiOf] reads them.
String kanaKey(String s) {
  // Full kana, katakana as hiragana, without what does not count.
  final k = <int>[];
  for (var r in _halfWidth(s).runes) {
    if (r >= 0xFF61 && r <= 0xFF9F) r = _halfKana.codeUnitAt(r - 0xFF61);
    if (r == 0x309B || r == 0x309C || r == 0x3099 || r == 0x309A) {
      // A voiced mark of its own: onto the kana before it.
      final voiced = k.isEmpty ? null : _voice(k.last, semi: r == 0x309C || r == 0x309A);
      if (voiced != null) k.last = voiced;
      continue;
    }
    if (r >= 0x30A1 && r <= 0x30F6) r -= 0x60;
    if (_dropped.contains(r)) continue;
    k.add(r);
  }
  final b = StringBuffer();
  for (var i = 0; i < k.length; i++) {
    var r = k[i];
    final afterKanji = i > 0 && _isKanji(k[i - 1]);
    final beforeKanji = i + 1 < k.length && _isKanji(k[i + 1]);
    if (r == 0x3096 || r == 0x3095) {
      r = 0x304C; // ゖ ゕ (ヶ ヵ) → が, wherever: ひばりヶ丘
    } else if ((r == 0x3051 || r == 0x304C) && (afterKanji || (i > 0 && _isKana(k[i - 1]) && beforeKanji))) {
      // け が → が: 桔梗ケ原, 夜明けの里 (whatever follows a kanji, so that
      // typing 夜明け still finds it), ひばりケ丘 (see [StopIndex.search]
      // for typing ひばりケ).
      r = 0x304C;
    } else if (afterKanji && r == 0x4E4B) {
      r = 0x306E; // 之 → の: 久之浜
    } else {
      r = _kanjiFolds[r] ?? r;
    }
    b.writeCharCode(r);
  }
  return b.toString();
}

/// Half-width katakana U+FF61–U+FF9F as full-width (゛ ゜ for the marks).
const _halfKana = '。「」、・ヲァィゥェォャュョッーアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワン゛゜';

// Hiragana only: [kanaKey] has turned katakana into hiragana already.
const _voiceable = 'かきくけこさしすせそたちつてとはひふへほ';
const _semiVoiceable = 'はひふへほ';

/// [c] with a voiced (or, with [semi], semi-voiced) mark, or null when it
/// takes none.
int? _voice(int c, {required bool semi}) {
  final ch = String.fromCharCode(c);
  if (semi) return _semiVoiceable.contains(ch) ? c + 2 : null;
  if (_voiceable.contains(ch)) return c + 1;
  if (c == 0x3046) return 0x3094; // う → ゔ
  return null;
}

final _dropped = {...'ー・、。 -―‐‑‒–—−·'.runes, ...'()（）「」『』［］[]【】〈〉〔〕｢｣'.runes};

bool _isKana(int c) => c >= 0x3041 && c <= 0x3096;

bool _isKanji(int c) =>
    (c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF) || (c >= 0xF900 && c <= 0xFAFF) || c == 0x3005;

/// Old or variant kanji forms seen in stop names, and kanji numerals:
/// pairs of (written, everyday).
final _kanjiFolds = () {
  const pairs =
      '髙高﨑崎嵜崎邊辺邉辺澤沢濱浜廣広國国齋斎槇槙曾曽縣県龍竜瀨瀬德徳櫻桜澁渋藏蔵驛駅黑黒關関寶宝靜静嶋島冨富舘館\uFA10塚'
      '〇0一1二2三3四4五5六6七7八8九9';
  final r = pairs.runes.toList();
  return {for (var i = 0; i < r.length; i += 2) r[i]: r[i + 1]};
}();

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
/// Latin letters stay; other characters that are not kana are dropped.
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
    if (r == null) {
      // Latin letters in a reading ("JAまえ") stay.
      final c = s.codeUnitAt(i);
      if (c >= 0x61 && c <= 0x7A) {
        b.writeCharCode(c);
        doubleNext = false;
      }
      continue;
    }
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
