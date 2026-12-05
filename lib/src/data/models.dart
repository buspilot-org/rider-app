// Read models over the rows the API returns. They wrap the JSON as it comes
// from PostgREST, so the same JSON can be cached and read back offline.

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

  /// An open timetable imported from a GTFS feed (server#46): no live data,
  /// so every time is labelled 時刻表, never live.
  bool get isImported => json['source'] == 'import';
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
}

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

enum AlertTrigger { minutes, stops }

/// Which days a follow is on, like an alarm clock (server#73).
enum FollowDays {
  /// Every day the bus runs (the default).
  serviceDays,

  /// Only on the chosen weekdays ([FollowSchedule.weekdays]).
  weekdays,

  /// Only on one date ([FollowSchedule.date]); then the follow ends.
  once,
}

/// Bit 0 = Monday … bit 6 = Sunday, as in `service_calendar.weekdays`.
const mondayToFriday = 0x1f;
const saturdayAndSunday = 0x60;

class FollowSchedule {
  const FollowSchedule.serviceDays() : days = FollowDays.serviceDays, weekdays = 0x7f, date = null;
  const FollowSchedule.weekdays(this.weekdays) : days = FollowDays.weekdays, date = null;
  FollowSchedule.once(DateTime date) : days = FollowDays.once, weekdays = 0x7f, date = dateOnly(date);

  final FollowDays days;

  /// Bit 0 = Monday … bit 6 = Sunday (for [FollowDays.weekdays]).
  final int weekdays;

  /// A UTC midnight date (for [FollowDays.once]).
  final DateTime? date;

  /// Whether the follow is on for the service day [day] (a date).
  bool covers(DateTime day) => switch (days) {
    FollowDays.serviceDays => true,
    FollowDays.weekdays => weekdays & (1 << (dateOnly(day).weekday - 1)) != 0,
    FollowDays.once => date == dateOnly(day),
  };

  /// A one-time follow whose date is before the service day [today].
  bool isOver(DateTime today) => days == FollowDays.once && date!.isBefore(dateOnly(today));

  @override
  bool operator ==(Object other) =>
      other is FollowSchedule && other.days == days && other.weekdays == weekdays && other.date == date;

  @override
  int get hashCode => Object.hash(days, weekdays, date);
}

/// What a follow covers (server#73). No mix of routes and departures.
enum FollowScope {
  /// Any bus at the stop.
  anyRoute,

  /// The buses of the chosen routes at the stop (one route is the default).
  routes,

  /// One departure (a timetable trip) at the stop.
  trip,

  /// A planned stop of one live trip (staff-made, no timetable).
  liveTrip,

  /// Every live trip of an audience (a team) at the stop, trip after trip
  /// (server#122).
  audience,
}

/// A followed stop (`subscription`): anchored on the stop, narrowed to
/// routes or one departure, on the days of [schedule]. A follow of a live
/// trip's planned stop has [tripInstanceId] and [stopSequence] instead. A
/// team follow has [stopId] and [audienceId]: every live trip of the
/// audience at the stop.
class Subscription {
  Subscription({
    this.id,
    required this.operatorId,
    this.stopId,
    this.routeIds = const [],
    this.tripId,
    this.tripInstanceId,
    this.stopSequence,
    this.schedule = const FollowSchedule.serviceDays(),
    this.trigger = AlertTrigger.minutes,
    this.triggerValue = 5,
    this.notifyPassed = false,
    this.mutedUntil,
    this.audienceId,
    this.stopNameJson,
    this._scope,
  }) : assert(stopId != null || tripInstanceId != null),
       assert(audienceId == null || stopId != null);

  factory Subscription.fromJson(Json json) {
    final days = switch (json['schedule']) {
      'weekdays' => FollowSchedule.weekdays((json['weekdays'] as num?)?.toInt() ?? 0x7f),
      'once' when json['on_date'] is String => FollowSchedule.once(parseDate(json['on_date'] as String)),
      _ => const FollowSchedule.serviceDays(),
    };
    return Subscription(
      id: json['id'] as String?,
      operatorId: json['operator_id'] as String,
      stopId: json['stop_id'] as String?,
      routeIds: [
        for (final r in (json['subscription_route'] as List? ?? const []))
          if (r is Map && r['route_id'] is String) r['route_id'] as String else if (r is String) r,
      ],
      tripId: json['trip_id'] as String?,
      tripInstanceId: json['trip_instance_id'] as String?,
      stopSequence: (json['stop_sequence'] as num?)?.toInt(),
      schedule: days,
      scope: switch (json['scope']) {
        'stop' => FollowScope.anyRoute,
        'routes' => FollowScope.routes,
        'trip' => FollowScope.trip,
        'live_trip' => FollowScope.liveTrip,
        'audience' => FollowScope.audience,
        _ => null,
      },
      audienceId: json['audience_id'] as String?,
      stopNameJson: (json['stop'] as Map?)?['name'],
      trigger: json['trigger'] == 'stops' ? AlertTrigger.stops : AlertTrigger.minutes,
      triggerValue: (json['trigger_value'] as num?)?.toInt() ?? 5,
      notifyPassed: json['notify_passed'] == true,
      mutedUntil: json['muted_until'] == null ? null : DateTime.parse(json['muted_until'] as String),
    );
  }

  final String? id;
  final String operatorId;

  /// The followed stop. For a live trip's planned stop, the server fills it
  /// in (alerts follow [stopSequence]).
  final String? stopId;

  /// The chosen routes; empty means any route (or a departure, [tripId]).
  final List<String> routeIds;

  /// One departure: a timetable trip.
  final String? tripId;

  final String? tripInstanceId;

  /// The planned stop of [tripInstanceId].
  final int? stopSequence;
  final FollowSchedule schedule;
  final AlertTrigger trigger;
  final int triggerValue;
  final bool notifyPassed;
  final DateTime? mutedUntil;

  bool get isLive => tripInstanceId != null;

  /// The audience of a team follow.
  final String? audienceId;

  /// The stop's name as the server returned it with the follow (`stop(name)`);
  /// empty while the rider may not see the stop (a team follow between
  /// trips, once no visible trip of the team plans it).
  final Object? stopNameJson;
  I18nText get stopName => I18nText.fromJson(stopNameJson);

  bool get isTeam => scope == FollowScope.audience;

  /// The server's scope, when read from it.
  final FollowScope? _scope;

  /// What the follow covers: the server's word, else from its fields.
  FollowScope get scope => _scope ?? _derivedScope;

  FollowScope get _derivedScope => isLive
      ? FollowScope.liveTrip
      : audienceId != null
      ? FollowScope.audience
      : tripId != null
      ? FollowScope.trip
      : routeIds.isEmpty
      ? FollowScope.anyRoute
      : FollowScope.routes;

  /// Whether this follow covers buses of [routeId] (any departure of it for
  /// a trip follow: the caller checks the trip).
  bool coversRoute(String routeId, Catalog catalog) => switch (scope) {
    FollowScope.anyRoute => true,
    FollowScope.routes => routeIds.contains(routeId),
    FollowScope.trip => catalog.routeOfTrip(tripId!)?.id == routeId,
    FollowScope.liveTrip || FollowScope.audience => false,
  };

  bool isMuted(DateTime now) => mutedUntil != null && mutedUntil!.isAfter(now);

  /// `follow_scope` of the server.
  String get scopeName => switch (scope) {
    FollowScope.anyRoute => 'stop',
    FollowScope.routes => 'routes',
    FollowScope.trip => 'trip',
    FollowScope.liveTrip => 'live_trip',
    FollowScope.audience => 'audience',
  };

  /// `follow_schedule` of the server.
  String get scheduleName => switch (schedule.days) {
    FollowDays.serviceDays => 'service_days',
    FollowDays.weekdays => 'weekdays',
    FollowDays.once => 'once',
  };

  /// What can change on a follow (server#73); what it targets (stop, routes,
  /// departure, live trip) cannot: that is a new follow.
  Json settingsJson() => {
    'schedule': scheduleName,
    'weekdays': schedule.days == FollowDays.weekdays ? schedule.weekdays : null,
    'on_date': schedule.date == null ? null : formatDate(schedule.date!),
    'trigger': trigger.name,
    'trigger_value': triggerValue,
    'notify_passed': notifyPassed,
    'muted_until': mutedUntil?.toUtc().toIso8601String(),
  };

  /// Whether [other] follows the same thing (stop, routes, departure, live
  /// stop): then it can be updated in place.
  bool sameTarget(Subscription other) =>
      // The server fills in the stop of a live trip follow; the app's draft
      // has none.
      (isLive && other.isLive || stopId == other.stopId) &&
      tripId == other.tripId &&
      tripInstanceId == other.tripInstanceId &&
      stopSequence == other.stopSequence &&
      audienceId == other.audienceId &&
      scope == other.scope &&
      routeIds.toSet().length == other.routeIds.toSet().length &&
      routeIds.toSet().containsAll(other.routeIds);

  /// The row as the server returns it (with the routes), for the cache.
  Json toJson() => {
    if (id != null) 'id': id,
    'operator_id': operatorId,
    'scope': scopeName,
    'stop_id': stopId,
    'trip_id': tripId,
    'trip_instance_id': tripInstanceId,
    'stop_sequence': stopSequence,
    'audience_id': audienceId,
    if (stopNameJson != null) 'stop': {'name': stopNameJson},
    ...settingsJson(),
    'subscription_route': [
      for (final r in routeIds) {'route_id': r},
    ],
  };

  Subscription copyWith({
    String? id,
    List<String>? routeIds,
    String? tripId,
    bool clearTrip = false,
    FollowSchedule? schedule,
    AlertTrigger? trigger,
    int? triggerValue,
    bool? notifyPassed,
    DateTime? mutedUntil,
    bool clearMute = false,
  }) => Subscription(
    id: id ?? this.id,
    operatorId: operatorId,
    stopId: stopId,
    routeIds: routeIds ?? this.routeIds,
    tripId: clearTrip ? null : (tripId ?? this.tripId),
    tripInstanceId: tripInstanceId,
    stopSequence: stopSequence,
    schedule: schedule ?? this.schedule,
    trigger: trigger ?? this.trigger,
    triggerValue: triggerValue ?? this.triggerValue,
    notifyPassed: notifyPassed ?? this.notifyPassed,
    mutedUntil: clearMute ? null : (mutedUntil ?? this.mutedUntil),
    audienceId: audienceId,
    stopNameJson: stopNameJson,
  );
}

/// Why a follow ended or was narrowed (`follow_notice_reason`, server#73).
enum FollowChangeReason {
  /// The operator removed the stop.
  stopRemoved,

  /// Chosen routes no longer stop here (all of them: ended; some: narrowed).
  routeStopped,

  /// The followed departure was taken off the timetable.
  tripRemoved,

  /// The followed departure no longer stops here.
  tripSkipsStop,

  /// The phone can no longer see the route (or live trip).
  noAccess,
}

/// A note for the rider that a follow ended, or that some of its routes no
/// longer stop there. Shown once on home until the rider closes it.
class FollowNotice {
  FollowNotice(this.json);
  final Json json;

  String get id => json['id'] as String;
  String? get subscriptionId => json['subscription_id'] as String?;

  /// True: the follow was removed. False: only some routes were taken off
  /// it, and it goes on for the others.
  bool get ended => json['kind'] != 'narrowed';

  FollowChangeReason get reason => switch (json['reason']) {
    'stop_removed' => FollowChangeReason.stopRemoved,
    'trip_removed' => FollowChangeReason.tripRemoved,
    'trip_skips_stop' => FollowChangeReason.tripSkipsStop,
    'no_access' => FollowChangeReason.noAccess,
    _ => FollowChangeReason.routeStopped,
  };

  String? get stopId => json['stop_id'] as String?;
  String? get tripId => json['trip_id'] as String?;

  /// A team follow that ended: the team's name when the notice was written.
  I18nText get audienceName => I18nText.fromJson(json['audience_name']);

  /// Ended: the routes the follow had; narrowed: the routes taken off it.
  List<String> get routeIds => [
    for (final r in (json['route_ids'] as List? ?? const []))
      if (r is String) r,
  ];

  I18nText get stopName => I18nText.fromJson(json['stop_name']);

  /// Names of [routeIds] when the notice was written, where the server
  /// keeps them (the routes may be gone).
  List<I18nText> get routeNames => [for (final n in (json['route_names'] as List? ?? const [])) I18nText.fromJson(n)];

  /// The followed departure's first time at the stop (seconds after
  /// midnight of the service day); null when it no longer stops there.
  int? get tripStopTime => (json['trip_stop_time'] as num?)?.toInt();

  /// When the followed departure starts (seconds after midnight).
  int? get tripStartTime => (json['trip_start_time'] as num?)?.toInt();

  /// A stop nearby that the same buses still serve, if there is one.
  String? get nearbyStopId => json['nearby_stop_id'] as String?;
  I18nText get nearbyStopName => I18nText.fromJson(json['nearby_stop_name']);

  DateTime? get createdAt => _time(json['created_at']);
}

/// `post.category`. Riders hide categories in the news list.
enum PostCategory { cancellation, delay, general, event }

PostCategory parsePostCategory(Object? value) => switch (value) {
  'cancellation' => PostCategory.cancellation,
  'delay' => PostCategory.delay,
  'event' => PostCategory.event,
  _ => PostCategory.general,
};

class Post {
  Post(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get operatorId => json['operator_id'] as String;
  String? get routeId => json['route_id'] as String?;
  I18nText get title => I18nText.fromJson(json['title']);
  I18nText get body => I18nText.fromJson(json['body']);
  PostCategory get category => parsePostCategory(json['category']);
  DateTime get publishedAt => DateTime.parse(json['published_at'] as String);
}

enum TripStatus { planned, active, completed, cancelled }

enum StopState { upcoming, approaching, arrived, departed, passed }

class StopEvent {
  StopEvent(this.json);
  final Json json;
  int get sequence => (json['stop_sequence'] as num).toInt();
  StopState get state =>
      StopState.values.byName((json['state'] as String?) ?? 'upcoming');
  DateTime? _t(String key) =>
      json[key] == null ? null : DateTime.parse(json[key] as String);
  DateTime? get eta => _t('eta');
  DateTime? get arrivedAt => _t('arrived_at');
  DateTime? get departedAt => _t('departed_at');
  DateTime? get passedAt => _t('passed_at');
  DateTime? get updatedAt => _t('updated_at');
}

/// A planned stop of a live trip (`trip_instance_stop`).
class PlannedStop {
  PlannedStop(this.json);
  final Json json;
  int get sequence => (json['stop_sequence'] as num).toInt();
  String get stopId => json['stop_id'] as String;
  DateTime? get plannedArrival => _time(json['planned_arrival']);
  DateTime? get plannedDeparture => _time(json['planned_departure']);
  I18nText get stopName => I18nText.fromJson((json['stop'] as Map?)?['name']);

  /// The planned time at the stop: arrival, else departure.
  DateTime? get planned => plannedArrival ?? plannedDeparture;
}

DateTime? _time(Object? value) => value is String ? DateTime.tryParse(value) : null;

class TripInstance {
  TripInstance(this.json);
  final Json json;
  String get id => json['id'] as String;
  String? get operatorId => json['operator_id'] as String?;

  /// A trip started or planned by staff outside the timetable.
  bool get isLive => json['kind'] == 'live';

  /// A live trip with its own planned stops (no pattern), shown on its own.
  bool get isStandaloneLive => isLive && patternId == null;

  /// Live trips are hidden after this.
  DateTime? get visibleUntil => _time(json['visible_until']);
  String? get tripId => json['trip_id'] as String?;
  String? get patternId => json['pattern_id'] as String?;
  String? get routeId => json['route_id'] as String?;
  String get serviceDate => json['service_date'] as String;
  TripStatus get status =>
      TripStatus.values.byName((json['status'] as String?) ?? 'planned');
  DateTime? get offRouteSince => json['off_route_since'] == null
      ? null
      : DateTime.parse(json['off_route_since'] as String);
  I18nText get title => I18nText.fromJson(json['title']);

  List<StopEvent> get events => [
    for (final e in (json['stop_event'] as List? ?? const []))
      StopEvent((e as Map).cast<String, dynamic>()),
  ];

  StopEvent? eventAt(int sequence) {
    for (final e in events) {
      if (e.sequence == sequence) return e;
    }
    return null;
  }

  List<PlannedStop> get plannedStops => [
    for (final s in (json['trip_instance_stop'] as List? ?? const []))
      PlannedStop((s as Map).cast<String, dynamic>()),
  ]..sort((a, b) => a.sequence.compareTo(b.sequence));

  /// The rider's own audiences this trip is for (server#127: riders read
  /// only those); empty on an older server.
  List<String> get audienceIds => [
    for (final a in (json['trip_instance_audience'] as List? ?? const []))
      if (a is Map && a['audience_id'] is String) a['audience_id'] as String,
  ];

  PlannedStop? plannedStopAt(int sequence) {
    for (final s in plannedStops) {
      if (s.sequence == sequence) return s;
    }
    return null;
  }

  /// Whether a live trip is still shown at [now].
  bool visibleAt(DateTime now) => visibleUntil == null || visibleUntil!.isAfter(now);

  /// The engine's live state laid over this trip (Live API), or null when
  /// the data comes from Supabase only (engine not reachable).
  LiveState? get live {
    final l = json['live'];
    return l is Map ? LiveState(l.cast<String, dynamic>()) : null;
  }
}

/// What only the engine knows about an active trip ([TripInstance.live]).
class LiveState {
  LiveState(this.json);
  final Json json;

  /// When the app received it.
  DateTime? get receivedAt => _time(json['received_at']);

  /// "map" or "eta": what this device may see of the trip.
  bool get mapAccess => json['access'] == 'map';

  /// The engine follows the trip (states, ETAs and position are live).
  bool get tracked => json['tracked'] == true;

  /// Active, but no position for more than 2 minutes: ETAs uncertain.
  bool get stale => json['stale'] == true;

  /// When the bus last sent a position (without the position).
  DateTime? get lastSeenAt => _time(json['last_seen_at']);

  /// ETA minus scheduled arrival at the next stop.
  Duration? get delay {
    final s = json['delay_s'];
    return s is num ? Duration(seconds: s.round()) : null;
  }

  /// The bus position: map level, active, on route and fresh only.
  ({double lng, double lat, double? heading, DateTime? recordedAt})? get vehicle {
    final v = json['vehicle'];
    if (v is! Map || v['lon'] is! num || v['lat'] is! num) return null;
    return (
      lng: (v['lon'] as num).toDouble(),
      lat: (v['lat'] as num).toDouble(),
      heading: (v['heading'] as num?)?.toDouble(),
      recordedAt: _time(v['recorded_at']),
    );
  }

  /// Stop locations the engine shows to this device, by stop sequence:
  /// (lng, lat).
  Map<int, (double, double)> get stopLocations {
    final m = json['stop_locations'];
    if (m is! Map) return const {};
    return {
      for (final e in m.entries)
        if (int.tryParse('${e.key}') case final seq?)
          if (e.value case [final num lng, final num lat]) seq: (lng.toDouble(), lat.toDouble()),
    };
  }
}

/// Everything the device may see, as one snapshot: what RLS returns for the
/// anonymous user. Cached as JSON for offline use.
/// One place where buses of a route stop at a stop.
typedef StopPosition = ({BusRoute route, TripPattern pattern, int sequence});

class Catalog {
  Catalog(this.json);

  factory Catalog.empty() => Catalog({});

  final Json json;

  List<Json> _list(String key) => [
    for (final e in (json[key] as List? ?? const []))
      (e as Map).cast<String, dynamic>(),
  ];

  late final List<Operator> operators = _list('operators').map(Operator.new).toList();
  late final List<BusRoute> routes =
      _list('routes').map(BusRoute.new).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  late final List<ServiceCalendar> calendars =
      _list('calendars').map(ServiceCalendar.new).toList();
  late final List<Membership> memberships =
      _list('memberships').map(Membership.new).toList();
  late final List<Subscription> subscriptions =
      _list('subscriptions').map(Subscription.fromJson).toList();

  /// Follows that ended or were narrowed, until the rider closes the note.
  late final List<FollowNotice> followNotices = _list('follow_notices').map(FollowNotice.new).toList();

  /// Public routes the device added from a link (`public_route_member`).
  late final Set<String> publicRouteIds = {
    for (final id in (json['public_routes'] as List? ?? const []))
      if (id is String) id,
  };

  late final List<Post> posts = _list('posts').map(Post.new).toList()
    ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));

  /// calendar id → dates it runs ("2026-11-24"), from `rpc/service_days`
  /// (national holidays applied on the server), for
  /// [serviceDaysFrom]..[serviceDaysTo].
  late final Map<String, Set<String>> serviceDays = () {
    final map = <String, Set<String>>{};
    for (final d in _list('service_days')) {
      map.putIfAbsent(d['calendar_id'] as String, () => {}).add(d['service_date'] as String);
    }
    return map;
  }();

  DateTime? get serviceDaysFrom => _date(json['service_days_from']);

  /// Calendars [serviceDays] were loaded for (null: all of them).
  late final Set<String>? serviceDaysCalendars = (json['service_days_calendars'] as List?)
      ?.whereType<String>()
      .toSet();
  DateTime? get serviceDaysTo => _date(json['service_days_to']);

  static DateTime? _date(Object? v) => v is String ? parseDate(v) : null;

  /// Japanese national holidays ("2026-11-23" → name) in the same range.
  late final Map<String, I18nText> holidays = {
    for (final h in _list('holidays')) h['date'] as String: I18nText.fromJson(h['name']),
  };

  /// Whether [calendar] runs on [day]: the server's answer where loaded,
  /// else the calendar's rules with the holidays the app knows.
  bool runsOn(ServiceCalendar calendar, DateTime day) {
    final d = dateOnly(day);
    final from = serviceDaysFrom;
    final to = serviceDaysTo;
    final covered = serviceDaysCalendars?.contains(calendar.id) ?? true;
    if (covered && from != null && to != null && !d.isBefore(from) && !d.isAfter(to)) {
      return serviceDays[calendar.id]?.contains(formatDate(d)) ?? false;
    }
    if (!calendar.runsOn(d)) return false;
    // An added exception wins over a holiday, as on the server.
    final added = calendar.exceptions.any((e) => e.added && e.covers(d));
    return added || !calendar.skipNationalHolidays || !holidays.containsKey(formatDate(d));
  }

  /// route_id → can_see_map for any audience the device is a member of.
  late final Map<String, bool> _routeMap = {
    for (final ar in _list('audience_routes'))
      ar['route_id'] as String: false,
    for (final ar in _list('audience_routes'))
      if (ar['can_see_map'] == true) ar['route_id'] as String: true,
  };

  Operator? operator(String id) {
    for (final o in operators) {
      if (o.id == id) return o;
    }
    return null;
  }

  BusRoute? route(String id) {
    for (final r in routes) {
      if (r.id == id) return r;
    }
    return null;
  }

  ServiceCalendar? calendar(String id) {
    for (final c in calendars) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// The route and pattern a pattern id belongs to.
  (BusRoute, TripPattern)? pattern(String patternId) {
    for (final r in routes) {
      for (final p in r.patterns) {
        if (p.id == patternId) return (r, p);
      }
    }
    return null;
  }

  RouteVisibility visibilityOf(BusRoute route) =>
      route.visibility ??
      operator(route.operatorId)?.defaultVisibility ??
      RouteVisibility.invitedEta;

  /// Same rule as private.route_access on the server: public routes, and
  /// invited_map routes for members of an audience with can_see_map.
  bool canSeeMap(BusRoute route) => switch (visibilityOf(route)) {
    RouteVisibility.public => true,
    RouteVisibility.invitedMap => _routeMap[route.id] ?? false,
    RouteVisibility.invitedEta => false,
  };

  /// Operators the device is an active member of.
  Set<String> get memberOperatorIds => {
    for (final m in memberships)
      if (m.active) m.operatorId,
  };

  /// Where buses stop at [stopId]: every route, pattern and stop sequence
  /// (a loop serves a stop twice).
  List<StopPosition> positionsOf(String stopId) => [
    for (final r in routes)
      for (final p in r.patterns)
        for (final s in p.stops)
          if (s.stopId == stopId) (route: r, pattern: p, sequence: s.sequence),
  ];

  /// The routes that stop at [stopId], in route order.
  List<BusRoute> routesAt(String stopId) {
    final seen = <String>{};
    return [
      for (final p in positionsOf(stopId))
        if (seen.add(p.route.id)) p.route,
    ];
  }

  /// The stop's name, from the first pattern that serves it.
  I18nText? stopName(String stopId) {
    for (final p in positionsOf(stopId)) {
      return p.pattern.stopAt(p.sequence)?.stopName;
    }
    return null;
  }

  /// The route and pattern of the timetable trip [tripId].
  (BusRoute, TripPattern)? patternOfTrip(String tripId) {
    for (final r in routes) {
      for (final p in r.patterns) {
        for (final t in p.trips) {
          if (t.id == tripId) return (r, p);
        }
      }
    }
    return null;
  }

  BusRoute? routeOfTrip(String tripId) => patternOfTrip(tripId)?.$1;

  /// The follows of the stop at [stopId] that cover buses of [routeId].
  List<Subscription> followsAt(String stopId, {String? routeId}) => [
    for (final s in subscriptions)
      if (!s.isLive && !s.isTeam && s.stopId == stopId && (routeId == null || s.coversRoute(routeId, this))) s,
  ];

  Subscription? liveSubscriptionFor(String tripInstanceId, int sequence) {
    for (final s in subscriptions) {
      if (s.tripInstanceId == tripInstanceId && s.stopSequence == sequence) return s;
    }
    return null;
  }

  /// The team follow of [stopId] for one of [audienceIds], if any.
  Subscription? teamFollowAt(String stopId, Iterable<String> audienceIds) {
    for (final s in subscriptions) {
      if (s.isTeam && s.stopId == stopId && audienceIds.contains(s.audienceId)) return s;
    }
    return null;
  }

  /// The follow that covers [trip] at its planned stop [sequence]: of this
  /// trip, else of the trip's team at that stop.
  Subscription? followOfLiveStop(TripInstance trip, int sequence) {
    final own = liveSubscriptionFor(trip.id, sequence);
    if (own != null) return own;
    final stop = trip.plannedStopAt(sequence);
    return stop == null ? null : teamFollowAt(stop.stopId, trip.audienceIds);
  }

  /// Audiences the device is an active member of.
  Set<String> get memberAudienceIds => {
    for (final m in memberships)
      if (m.active && m.audienceId != null) m.audienceId!,
  };

  /// The name of an audience the device is a member of.
  I18nText? audienceName(String audienceId) {
    for (final m in memberships) {
      if (m.audienceId == audienceId && m.audienceName.values.isNotEmpty) return m.audienceName;
    }
    return null;
  }

  List<ServiceCalendar> calendarsOfRoute(BusRoute route) {
    final ids = {
      for (final p in route.patterns)
        for (final t in p.trips) t.calendarId,
    };
    return calendars.where((c) => ids.contains(c.id)).toList();
  }
}

/// Narrows the catalog to what belongs to the device's routes.
///
/// Routes come from `rpc/my_routes` (joined operators plus followed routes)
/// and posts are filtered by RLS (general posts for members only), so this
/// only drops operators and calendars that no route of the device uses:
/// `operator` and `service_calendar` also return every public operator's
/// rows.
Json visibleCatalog(Json raw) {
  List<Json> list(String key) => [
    for (final e in (raw[key] as List? ?? const [])) (e as Map).cast<String, dynamic>(),
  ];
  final members = {
    for (final m in list('memberships'))
      if (m['revoked_at'] == null) m['operator_id'] as String,
  };
  final routes = list('routes');
  final operatorIds = {...members, for (final r in routes) r['operator_id'] as String};
  final calendarIds = {
    for (final r in routes)
      for (final p in (r['trip_pattern'] as List? ?? const []))
        for (final t in ((p as Map)['trip'] as List? ?? const []))
          (t as Map)['service_calendar_id'] as String,
  };
  return {
    ...raw,
    'operators': [
      for (final o in list('operators'))
        if (operatorIds.contains(o['id'])) o,
    ],
    'calendars': [
      for (final c in list('calendars'))
        if (calendarIds.contains(c['id'])) c,
    ],
  };
}
