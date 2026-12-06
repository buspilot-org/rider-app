import 'dart:convert';

import '../data/api.dart';
import '../data/arrivals.dart';
import '../data/models.dart';

/// Service days change rarely: reuse the last ones for the same range,
/// operators and calendars (rules and exceptions, read with every refresh)
/// for this long, instead of loading 13 months of days with every 30-second
/// poll. A calendar edit loads them again at once.
const serviceDaysMaxAge = Duration(hours: 6);

/// The service days and holidays for [catalogJson], as catalog keys: those
/// of [previous] (the catalog shown now) when still good, else loaded from
/// the server. Part of `AppState` (rider-app#130).
Future<Json> serviceDaysFor(
  Json catalogJson, {
  required Json previous,
  required BuspilotApi api,
  required DateTime Function() clock,
}) async {
  final (from, to) = serviceDaysRange(clock());
  // Not for imported operators (rider-app#127): their calendars come from
  // the area files with their holidays applied, and the server no longer
  // has them.
  final operators = {
    for (final r in (catalogJson['routes'] as List? ?? const []))
      if (!isImportedId((r as Map)['operator_id'] as String)) r['operator_id'] as String,
  }.toList()..sort();
  // Sorted, exceptions too: PostgREST returns embedded rows in no fixed
  // order, which must not change the key.
  final calendars = [
    for (final c in (catalogJson['calendars'] as List? ?? const []))
      if (!isImportedId((c as Map)['operator_id'] as String))
        {
          ...c.cast<String, dynamic>(),
          'calendar_exception': [
            for (final e in (c['calendar_exception'] as List? ?? const [])) jsonEncode(e),
          ]..sort(),
        },
  ]..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
  final key = [
    formatDate(from),
    operators.join(','),
    fnv1a(jsonEncode(calendars)),
  ].join('|');
  final old = previous;
  final at = DateTime.tryParse(old['service_days_at'] as String? ?? '');
  if (at != null &&
      clock().difference(at) < serviceDaysMaxAge &&
      !clock().isBefore(at) &&
      old['service_days_key'] == key) {
    return {
      for (final k in [
        'service_days',
        'holidays',
        'service_days_from',
        'service_days_to',
        'service_days_calendars',
        'service_days_key',
        'service_days_at',
      ])
        k: old[k],
    };
  }
  final days = await api.fetchServiceDays(operatorIds: operators, from: from, to: to);
  return {
    'service_days': days['service_days'] ?? const [],
    'holidays': days['holidays'] ?? const [],
    'service_days_from': formatDate(from),
    'service_days_to': formatDate(to),
    // Calendars the days were loaded for; others use their own rules.
    'service_days_calendars': [for (final c in calendars) c['id']],
    'service_days_key': key,
    'service_days_at': clock().toUtc().toIso8601String(),
  };
}

/// FNV-1a (64 bit) of [text]: a cache key that is stable across starts.
String fnv1a(String text) {
  var hash = 0xcbf29ce484222325;
  for (final unit in utf8.encode(text)) {
    hash ^= unit;
    hash *= 0x100000001b3; // Wraps modulo 2^64 on the Dart VM.
  }
  return hash.toUnsigned(64).toRadixString(16);
}

/// Dates to load service days for: from the first day of this month to 399
/// days later (`rpc/service_days` takes at most 400 days), in Japan's time
/// zone, where all operators are for now. Days outside the range fall back
/// to the calendar's own rules ([Catalog.runsOn]).
(DateTime, DateTime) serviceDaysRange(DateTime now) {
  final today = serviceDay(locationOf(null), now);
  final from = DateTime.utc(today.year, today.month);
  return (from, from.add(const Duration(days: 399)));
}
