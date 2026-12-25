import 'package:material_ui/material_ui.dart';

import '../data/arrivals.dart';
import '../data/models.dart';
import 'follow_text.dart';
import 'widgets.dart';

/// Whether [calendar] has no day left from [today] on: a timetable that is
/// over, or dates that have passed.
bool calendarIsOver(ServiceCalendar calendar, DateTime today) =>
    (calendar.weekdays == 0 || calendar.end.isBefore(today)) &&
    !calendar.exceptions.any((e) => e.added && !e.end.isBefore(today));

/// The departures a rider can choose for "only one bus" (#246): those of
/// [day] if one date is chosen, else all that still run from [today] on.
/// An alert for any other bus would never come.
List<Departure> departuresToOffer(
  Catalog catalog,
  List<Departure> departures, {
  required DateTime today,
  DateTime? day,
}) => [
  for (final d in departures)
    if (catalog.calendar(d.trip.calendarId) case final calendar?)
      if (day == null ? !calendarIsOver(calendar, today) : catalog.runsOn(calendar, day)) d,
];

/// What tells buses at the same time apart, by trip id: the calendar's name
/// or its days ("Weekdays"); where that is the same, the destination, then
/// the next date. Imported calendars have no name. Buses with a time of
/// their own get nothing. With [day] all run on that day, so the days say
/// nothing.
Map<String, String> departureNotes(
  BuildContext context,
  Catalog catalog,
  List<Departure> departures, {
  required DateTime today,
  DateTime? day,
}) {
  final byTime = <int, List<Departure>>{};
  for (final d in departures) {
    (byTime[d.secondsAtStop] ??= []).add(d);
  }
  final notes = <String, String>{};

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
    if (day == null) add(group, (d) => _daysOf(context, catalog.calendar(d.trip.calendarId)));
    add(group, (d) => d.trip.headsign.resolve(context.lang));
    if (day == null) {
      add(group, (d) {
        final next = _nextRun(catalog, d, today);
        return next == null ? '' : context.l10n.followDepartureFrom(formatFollowDate(next, context.lang));
      });
    }
  }
  return notes;
}

String _daysOf(BuildContext context, ServiceCalendar? calendar) => switch (calendar) {
  null => '',
  _ when calendar.name.isNotEmpty => calendar.name,
  _ when calendar.weekdays == 0 => context.l10n.followDepartureSomeDays,
  _ => weekdaysText(context, calendar.weekdays),
};

/// The first day from [today] on that the bus runs, within about a quarter.
DateTime? _nextRun(Catalog catalog, Departure d, DateTime today) {
  final calendar = catalog.calendar(d.trip.calendarId);
  if (calendar == null) return null;
  for (var n = 0; n < 92; n++) {
    final day = DateTime.utc(today.year, today.month, today.day + n);
    if (catalog.runsOn(calendar, day)) return day;
  }
  return null;
}
