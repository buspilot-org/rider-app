import 'package:material_ui/material_ui.dart';

import '../data/arrivals.dart';
import '../data/models.dart';
import 'follow_text.dart';
import 'widgets.dart';

/// The buses a rider can choose for "only one bus" (#246), and what tells
/// those at the same time apart. Each calendar is worked out once, so keep
/// the object while its inputs stay the same.
class DepartureChoice {
  DepartureChoice(this.catalog, this.all, {required this.today, this.day});

  final Catalog catalog;

  /// The departures of the timetable, also those that don't run any more.
  final List<Departure> all;
  final DateTime today;

  /// The one date the alert is for, if one is chosen.
  final DateTime? day;

  late final Map<String, ServiceCalendar> _calendars = {for (final c in catalog.calendars) c.id: c};
  final Map<(String, DateTime), DateTime?> _nextRuns = {};

  /// Days to look ahead for a run.
  static const _ahead = 92;

  /// Those of [day] if one date is chosen, else all that still run: an
  /// alert for any other bus would never come. A bus of an unknown calendar
  /// stays.
  late final List<Departure> offered = () {
    final runs = <String, bool>{};
    return [
      for (final d in all)
        if (runs.putIfAbsent(d.trip.calendarId, () => _isOffered(_calendars[d.trip.calendarId]))) d,
    ];
  }();

  bool offers(String? tripId) => offered.any((d) => d.trip.id == tripId);

  /// Whether every timetable at hand ends before the chosen date.
  bool get endsBeforeDay =>
      day != null &&
      all.isNotEmpty &&
      all.map((d) => d.trip.calendarId).toSet().every((id) {
        final last = _lastDay(_calendars[id]);
        return last != null && last.isBefore(day!);
      });

  bool _isOffered(ServiceCalendar? c) {
    if (c == null) return true;
    if (day case final day?) return catalog.runsOn(c, day);
    final last = _lastDay(c);
    if (last == null || last.isBefore(today)) return false;
    // Ends soon: maybe no run is left, as on the last weekend of a
    // timetable for weekdays.
    return last.difference(today).inDays >= _ahead || nextRun(c.id, today) != null;
  }

  /// The last day the calendar's rules or added dates allow.
  static DateTime? _lastDay(ServiceCalendar? c) {
    if (c == null) return null;
    DateTime? last = c.weekdays == 0 ? null : c.end;
    for (final e in c.exceptions) {
      if (e.added && (last == null || e.end.isAfter(last))) last = e.end;
    }
    return last;
  }

  /// The first day from [from] on that a calendar runs; null if none is near.
  DateTime? nextRun(String calendarId, DateTime from) => _nextRuns.putIfAbsent((calendarId, from), () {
    final c = _calendars[calendarId];
    if (c == null) return null;
    // Start where the calendar can run at all, not months before.
    DateTime? first = c.weekdays == 0 || c.end.isBefore(from) ? null : _later(c.start, from);
    for (final e in c.exceptions) {
      if (!e.added || e.end.isBefore(from)) continue;
      final start = _later(e.start, from);
      if (first == null || start.isBefore(first)) first = start;
    }
    if (first == null) return null;
    for (var n = 0; n < _ahead; n++) {
      final date = DateTime.utc(first.year, first.month, first.day + n);
      if (catalog.runsOn(c, date)) return date;
    }
    return null;
  });

  static DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

  /// The bus to choose first: the next one today at [seconds] after
  /// midnight; when none is left today, the first of the next days.
  String? first(int seconds) {
    if (day case final day? when day != today) return offered.firstOrNull?.trip.id;
    for (final d in offered) {
      if (d.secondsAtStop >= seconds && nextRun(d.trip.calendarId, today) == today) return d.trip.id;
    }
    final tomorrow = DateTime.utc(today.year, today.month, today.day + 1);
    Departure? best;
    DateTime? bestDay;
    for (final d in day == null ? offered : const <Departure>[]) {
      final next = nextRun(d.trip.calendarId, tomorrow);
      if (next != null && (bestDay == null || next.isBefore(bestDay))) (best, bestDay) = (d, next);
    }
    return (best ?? offered.firstOrNull)?.trip.id;
  }

  /// What tells buses at the same time apart, by trip id: the calendar's
  /// name or its days ("Weekdays"); where that is the same, the
  /// destination, then the date. Imported calendars have no name. Buses
  /// with a time of their own get nothing. With one date chosen all run on
  /// that day, so the days say nothing. A bus of the next timetable always
  /// says from when it runs (rider-app#249).
  Map<String, String> notes(BuildContext context) {
    final l = context.l10n;
    // As the rider reads it: to the minute, 24:05 as 00:05.
    final byTime = <String, List<Departure>>{};
    for (final d in offered) {
      (byTime[formatSeconds(d.secondsAtStop)] ??= []).add(d);
    }
    final notes = <String, String>{
      // Of the next timetable, among those of today's: from when.
      if (day == null)
        for (final d in offered)
          if (d.from?.isAfter(today) ?? false) d.trip.id: l.followDepartureFrom(formatFollowDate(d.from!, context.lang)),
    };

    /// Adds [text] to the notes of those in [group] that still read the same.
    void add(List<Departure> group, String Function(Departure d) text) {
      final alike = <String, List<Departure>>{};
      for (final d in group) {
        (alike[notes[d.trip.id] ?? ''] ??= []).add(d);
      }
      for (final same in alike.values) {
        final texts = {for (final d in same) d.trip.id: text(d)};
        if (texts.values.toSet().length < 2) continue;
        for (final MapEntry(key: id, value: t) in texts.entries) {
          notes[id] = [?notes[id], t].where((p) => p.isNotEmpty).join(' ');
        }
      }
    }

    for (final group in byTime.values) {
      if (group.length < 2) continue;
      if (day == null) add(group, (d) => _daysOf(context, _calendars[d.trip.calendarId]));
      // 24:05 on weekdays comes in the nights to Tuesday until Saturday.
      for (final d in group) {
        if (d.secondsAtStop >= 24 * 3600) notes[d.trip.id] = [?notes[d.trip.id], l.followDepartureNight].join(' ');
      }
      add(group, (d) => d.trip.headsign.resolve(context.lang));
      if (day == null) {
        add(group, (d) {
          final next = nextRun(d.trip.calendarId, today);
          if (next == null) return '';
          final date = formatFollowDate(next, context.lang);
          final c = _calendars[d.trip.calendarId]!;
          return c.weekdays != 0 && c.start.isAfter(today) ? l.followDepartureFrom(date) : l.followDepartureNext(date);
        });
      }
    }
    return notes;
  }

  static String _daysOf(BuildContext context, ServiceCalendar? calendar) => switch (calendar) {
    null => '',
    _ when calendar.name.isNotEmpty => calendar.name,
    _ when calendar.weekdays == 0 => context.l10n.followDepartureSomeDays,
    _ => weekdaysText(context, calendar.weekdays),
  };
}
