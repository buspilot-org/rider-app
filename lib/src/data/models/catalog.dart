// The catalog: everything the device may see, as one snapshot.
import 'calendar.dart';
import 'core.dart';
import 'follows.dart';
import 'live.dart';
import 'network.dart';
import 'posts.dart';

/// One place where buses of a route stop at a stop.
typedef StopPosition = ({BusRoute route, TripPattern pattern, int sequence});

/// Everything the device may see, as one snapshot: what RLS returns for the
/// anonymous user. Cached as JSON for offline use.
class Catalog {
  Catalog(this.json);

  factory Catalog.empty() => Catalog({});

  final Json json;

  List<Json> _list(String key) => [
    for (final e in (json[key] as List? ?? const []))
      (e as Map).cast<String, dynamic>(),
  ];

  late final List<Operator> operators = _list('operators').map(Operator.new).toList();
  /// By `sort_order`, then id: the same order whether the catalog
  /// was read whole or changed rows were merged in (rider-app#148).
  late final List<BusRoute> routes = _list('routes').map(BusRoute.new).toList()
    ..sort((a, b) {
      final c = a.sortOrder.compareTo(b.sortOrder);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  late final List<ServiceCalendar> calendars =
      _list('calendars').map(ServiceCalendar.new).toList();
  late final List<Membership> memberships =
      _list('memberships').map(Membership.new).toList();
  late final List<Subscription> subscriptions =
      _list('subscriptions').map(Subscription.fromJson).toList();

  /// Follows that ended or were narrowed, until the rider closes the note.
  /// Not of a follow that moved when the one that goes on is gone by now:
  /// "your alerts continue" would be wrong.
  late final List<FollowNotice> followNotices = _list('follow_notices')
      .map(FollowNotice.new)
      .where((n) => !n.moved || subscriptions.any((s) => s.id == n.newSubscriptionId))
      .toList();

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
