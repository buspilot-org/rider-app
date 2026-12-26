// Operators, routes, patterns and timetable trips; memberships.
import 'core.dart';

enum RouteVisibility { public, invitedMap, invitedEta }

RouteVisibility? parseVisibility(Object? value) => switch (value) {
  'public' => RouteVisibility.public,
  'invited_map' => RouteVisibility.invitedMap,
  'invited_eta' => RouteVisibility.invitedEta,
  _ => null,
};

class OperatorLink {
  OperatorLink(this.json);
  final Json json;
  String get id => json['id'] as String;
  I18nText get label => I18nText.fromJson(json['label']);
  String get url => json['url'] as String;
  int get sortOrder => (json['sort_order'] as num?)?.toInt() ?? 0;
}

class Operator {
  Operator(this.json);
  final Json json;

  String get id => json['id'] as String;
  I18nText get name => I18nText.fromJson(json['name']);
  String get timezone => (json['timezone'] as String?) ?? 'Asia/Tokyo';

  /// An open timetable imported from a GTFS feed (server#46): its times are
  /// labelled 時刻表, except where its publisher tells more
  /// ([publisherRealtime]).
  bool get isImported => json['source'] == 'import';

  /// The publisher of the imported timetable also gives live data (server#47).
  bool get publisherRealtime => json['publisher_realtime'] == true;
  RouteVisibility get defaultVisibility =>
      parseVisibility(json['default_visibility']) ?? RouteVisibility.invitedEta;
  Json get branding => (json['branding'] as Map?)?.cast<String, dynamic>() ?? const {};

  /// Brand colour as RRGGBB, if set.
  String? get colorHex {
    final c = branding['color'];
    if (c is String && RegExp(r'^#?[0-9A-Fa-f]{6}$').hasMatch(c)) {
      return c.replaceFirst('#', '');
    }
    return null;
  }

  /// Logo URL as stored (`branding.logo_url`). Show it only through
  /// [brandingImageUrl], which allows the Buspilot Storage host only.
  String? get logoUrl => _string(branding['logo_url']);

  /// Cover image URL as stored (`branding.cover_url`); see [logoUrl].
  String? get coverUrl => _string(branding['cover_url']);

  static String? _string(Object? v) => v is String && v.isNotEmpty ? v : null;

  List<OperatorLink> get links {
    final list = [
      for (final l in (json['operator_link'] as List? ?? const []))
        OperatorLink((l as Map).cast<String, dynamic>()),
    ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }
}

class PatternStop {
  PatternStop(this.json);
  final Json json;
  int get sequence => (json['stop_sequence'] as num).toInt();
  String get stopId => json['stop_id'] as String;
  int get arrivalOffset => (json['arrival_offset'] as num).toInt();

  /// When the bus leaves the stop, seconds after the trip's start; the
  /// arrival where the data has no departure (an older cached catalogue).
  int get departureOffset => (json['departure_offset'] as num?)?.toInt() ?? arrivalOffset;
  I18nText get stopName =>
      I18nText.fromJson((json['stop'] as Map?)?['name']);
}

class Trip {
  Trip(this.json);
  final Json json;
  String get id => json['id'] as String;
  int get startTime => (json['start_time'] as num).toInt();
  String get calendarId => json['service_calendar_id'] as String;
  I18nText get headsign => I18nText.fromJson(json['headsign']);
}

class TripPattern {
  TripPattern(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get name => (json['name'] as String?) ?? '';
  String? get shapeId => json['shape_id'] as String?;

  /// GTFS direction_id (0 or 1), where the data has one.
  int? get direction => (json['direction'] as num?)?.toInt();

  /// The first and the last day it is used (null: always, rider-app#249).
  /// On the last day no trip starts any more: see `pattern_dates.dart`.
  late final DateTime? validFrom = _day('valid_from');
  late final DateTime? validUntil = _day('valid_until');

  DateTime? _day(String key) => json[key] is String ? parseDate(json[key] as String) : null;

  List<PatternStop> get stops => [
    for (final s in (json['pattern_stop'] as List? ?? const []))
      PatternStop((s as Map).cast<String, dynamic>()),
  ]..sort((a, b) => a.sequence.compareTo(b.sequence));

  List<Trip> get trips => [
    for (final t in (json['trip'] as List? ?? const []))
      Trip((t as Map).cast<String, dynamic>()),
  ]..sort((a, b) => a.startTime.compareTo(b.startTime));

  PatternStop? stopAt(int sequence) {
    for (final s in stops) {
      if (s.sequence == sequence) return s;
    }
    return null;
  }
}

class BusRoute {
  BusRoute(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get operatorId => json['operator_id'] as String;
  I18nText get name => I18nText.fromJson(json['name']);
  String? get shortName => json['short_name'] as String?;
  String? get color => json['color'] as String?;
  String? get textColor => json['text_color'] as String?;
  RouteVisibility? get visibility => parseVisibility(json['visibility']);
  int get sortOrder => (json['sort_order'] as num?)?.toInt() ?? 0;

  List<TripPattern> get patterns => [
    for (final p in (json['trip_pattern'] as List? ?? const []))
      TripPattern((p as Map).cast<String, dynamic>()),
  ];

  /// The timetable editions of this line in order, itself included, where
  /// the publisher gives each edition a route of its own (rider-app#233);
  /// else empty.
  late final List<RouteEdition> editions = [
    for (final e in (json['editions'] as List? ?? const []))
      if (e is Map)
        (
          routeId: e['route_id'] as String,
          first: parseDate(e['first'] as String),
          last: parseDate(e['last'] as String),
        ),
  ];

  /// The first and last day this edition runs; null without [editions].
  DateTime? get firstDay => editions.where((e) => e.routeId == id).firstOrNull?.first;
  DateTime? get lastDay => editions.where((e) => e.routeId == id).firstOrNull?.last;
}

/// One timetable edition of a line: a route and the days it runs from and to.
typedef RouteEdition = ({String routeId, DateTime first, DateTime last});

class Membership {
  Membership(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get operatorId => json['operator_id'] as String;
  bool get active => json['revoked_at'] == null;

  /// The audience (a team, a class) the device joined with its invite.
  String? get audienceId => json['audience_id'] as String?;

  /// Its name, where the server returns it (members read their audiences).
  I18nText get audienceName => I18nText.fromJson((json['audience'] as Map?)?['name']);
}
