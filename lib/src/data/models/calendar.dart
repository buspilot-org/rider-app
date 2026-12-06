// Service calendars and their exceptions.
import 'core.dart';

class CalendarException {
  CalendarException(this.json);
  final Json json;
  DateTime get start => parseDate(json['start_date'] as String);
  DateTime get end => parseDate(json['end_date'] as String);
  bool get added => json['type'] == 'added';
  String? get reason => json['reason'] as String?;
  bool covers(DateTime day) => !day.isBefore(start) && !day.isAfter(end);
}

class ServiceCalendar {
  ServiceCalendar(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get operatorId => json['operator_id'] as String;
  String get name => (json['name'] as String?) ?? '';

  /// Bit 0 = Monday … bit 6 = Sunday.
  int get weekdays => (json['weekdays'] as num).toInt();
  DateTime get start => parseDate(json['start_date'] as String);
  DateTime get end => parseDate(json['end_date'] as String);
  bool get skipNationalHolidays => json['skip_national_holidays'] == true;

  List<CalendarException> get exceptions => [
    for (final e in (json['calendar_exception'] as List? ?? const []))
      CalendarException((e as Map).cast<String, dynamic>()),
  ];

  /// Whether the calendar's weekdays, dates and exceptions include [day] (a
  /// date; time is ignored). National holidays are not applied here: use
  /// [Catalog.runsOn], which has the server's service days.
  bool runsOn(DateTime day) {
    final d = dateOnly(day);
    for (final e in exceptions) {
      if (e.covers(d)) return e.added;
    }
    if (d.isBefore(start) || d.isAfter(end)) return false;
    return weekdays & (1 << (d.weekday - 1)) != 0;
  }
}
