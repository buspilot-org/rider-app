// Shared helpers of the read models: JSON, dates, translatable text.

typedef Json = Map<String, dynamic>;

/// A `date` column ("2026-12-24") as a UTC midnight, so dates compare
/// without time zone effects.
DateTime parseDate(String value) {
  final d = DateTime.parse(value);
  return DateTime.utc(d.year, d.month, d.day);
}

/// [day] as a UTC midnight date.
DateTime dateOnly(DateTime day) => DateTime.utc(day.year, day.month, day.day);

/// Whether [id] is the stable ref of an imported route, stop or trip
/// (`<feed key>:<GTFS id>`) or an imported operator's feed key, not a
/// database row id (rider-app#127).
bool isImportedId(String id) => id.contains(':') || _feedKey.hasMatch(id);

/// A feed key (server `import_feed_key`): never a uuid, never with `:`.
final _feedKey = RegExp(r'^[0-9]{13}-[a-z0-9._~-]{1,80}$');

/// "2026-12-24".
String formatDate(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';


/// An ISO 8601 time from the JSON, or null when missing or not a string.
DateTime? tryParseTime(Object? value) => value is String ? DateTime.tryParse(value) : null;

/// Translatable text: {"ja": "…", "en": "…"}.
class I18nText {
  const I18nText(this.values);

  factory I18nText.fromJson(Object? json) {
    if (json is Map) {
      return I18nText({
        for (final e in json.entries)
          if (e.value is String) e.key as String: e.value as String,
      });
    }
    return const I18nText({});
  }

  final Map<String, String> values;

  /// The text in [language], else English, else Japanese, else any.
  String resolve(String language) {
    if (values.isEmpty) return '';
    final base = language.split(RegExp('[-_]')).first;
    return values[language] ??
        values[base] ??
        values['en'] ??
        values['ja'] ??
        values.values.first;
  }

  /// Whether the text exists in [language] itself (no fallback).
  bool hasLanguage(String language) =>
      values.containsKey(language.split(RegExp('[-_]')).first);
}
