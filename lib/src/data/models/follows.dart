// Follows (subscriptions) of stops, their schedules, and follow notices.
import 'catalog.dart';
import 'core.dart';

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
    this.livePausedAt,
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
      livePausedAt: json['live_paused_at'] == null ? null : DateTime.parse(json['live_paused_at'] as String),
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

  /// Since when the operator's live times and alerts are paused for this
  /// follow (server#260); null while they run. Set and cleared by the server
  /// only: the follow itself stays as it is.
  final DateTime? livePausedAt;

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
    'live_paused_at': livePausedAt?.toUtc().toIso8601String(),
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
    livePausedAt: livePausedAt,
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
  /// it, and it goes on for the others, or it [moved].
  bool get ended => json['kind'] != 'narrowed' && !moved;

  /// The followed bus has a new timetable: another follow, of the bus that
  /// comes in its place, goes on for it (server#487).
  bool get moved => json['kind'] == 'moved';

  /// Moved: the follow that goes on, its departure and when that comes to
  /// the stop (seconds after midnight, as [tripStopTime] for the old one).
  String? get newSubscriptionId => json['new_subscription_id'] as String?;
  String? get newTripId => json['new_trip_id'] as String?;
  int? get newTripStopTime => (json['new_trip_stop_time'] as num?)?.toInt();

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

  DateTime? get createdAt => tryParseTime(json['created_at']);
}
