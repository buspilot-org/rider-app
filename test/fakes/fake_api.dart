import 'dart:async';

import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/data/models.dart';

import 'fake_areas.dart';

/// Fixed ids, as in the server's seed.
const opId = 'd0000000-0000-4000-8000-000000000001';
const routeId = 'd0000000-0000-4000-8000-000000000101';
const patternId = 'd0000000-0000-4000-8000-000000000301';
const calendarId = 'd0000000-0000-4000-8000-000000000501';
const trip0730 = 'd0000000-0000-4000-8000-000000000801';
const trip0810 = 'd0000000-0000-4000-8000-000000000802';
const demoCode = 'DEMO-KOBE-2026';

/// Public codes (as on buspilot-demo): the route 朝便A and its stop
/// Sannomiya (s3).
const routeCode = 'r5hn21b';
const stopCode = '5f11dww';

/// The demo operator of the server seed: a loop that serves Kitano-zaka twice
/// (sequence 2 and 5), trips at 07:30 and 08:10 on school days.
/// Stop ids of the demo pattern by stop sequence (Kitano-zaka twice).
const demoStopIds = {1: 's1', 2: 's2', 3: 's3', 4: 's4', 5: 's2', 6: 's5'};

/// A follow row as the server returns it (server#73). A fixture in the old
/// shape (pattern_id + stop_sequence) becomes a follow of that stop on the
/// demo route.
Json followRow(Json s) {
  if (s['stop_id'] != null || s['trip_instance_id'] != null || s['pattern_id'] == null) return s;
  final seq = (s['stop_sequence'] as num).toInt();
  return {
    ...s,
    'scope': 'routes',
    'stop_id': demoStopIds[seq],
    'stop_sequence': null,
    'subscription_route': [
      {'route_id': routeId},
    ],
  }..remove('pattern_id');
}

/// A follow of the demo stop at [seq] on the demo route (every day it runs,
/// 5 minutes before).
Json demoFollow(int seq, {String? id, Json extra = const {}}) => {
  'id': id ?? 'sub-$seq',
  'operator_id': opId,
  'scope': 'routes',
  'stop_id': demoStopIds[seq],
  'subscription_route': [
    {'route_id': routeId},
  ],
  ...extra,
};

Json demoCatalog({
  List<Json> subscriptions = const [],
  List<Json> followNotices = const [],
  bool member = true,
  bool publicJoined = false,
}) => _withImported(_demoCatalog(
  subscriptions: subscriptions,
  followNotices: followNotices,
  member: member,
  publicJoined: publicJoined,
), subscriptions);

/// What rpc/my_routes adds for a follow of an imported stop (checked on the
/// local stack): the imported operator (`source: import`), the routes that
/// stop there, from the test area file, and their calendars.
Json _withImported(Json json, List<Json> subscriptions) {
  final stops = {
    for (final s in subscriptions)
      if (s['operator_id'] == toyamaOpRow) s['stop_id'],
  };
  if (stops.isEmpty) return json;
  // Lists of their own: the demo catalog's literals are typed narrower.
  for (final k in ['operators', 'routes', 'calendars']) {
    json[k] = <dynamic>[...json[k] as List];
  }
  final file = areaFile();
  final fileStops = (file['stops'] as List).cast<Json>();
  final routes = (file['routes'] as List).cast<Json>();
  final patterns = (file['patterns'] as List).cast<Json>();
  final trips = (file['trips'] as List).cast<Json>();
  final calendars = (file['calendars'] as List).cast<Json>();
  (json['operators'] as List).add({
    'id': toyamaOpRow,
    'name': {'ja': '富山市', 'en': 'Toyama City'},
    'timezone': 'Asia/Tokyo',
    'languages': ['ja', 'en'],
    'default_visibility': 'public',
    'source': 'import',
  });
  for (final (ri, r) in routes.indexed) {
    final mine = [
      for (final (pi, p) in patterns.indexed)
        if (p['route'] == ri) (pi, p),
    ];
    if (!mine.any((e) => (e.$2['stops'] as List).any((i) => stops.contains(fileStops[i as int]['id'])))) continue;
    (json['routes'] as List).add({
      'id': r['id'],
      'operator_id': toyamaOpRow,
      'name': r['name'],
      'short_name': r['shortName'],
      'color': r['color'],
      'text_color': r['textColor'],
      'visibility': 'public',
      'sort_order': ri,
      'trip_pattern': [
        for (final (pi, p) in mine)
          {
            'id': 'pattern-$pi',
            'name': 'p$pi',
            'shape_id': null,
            'pattern_stop': [
              for (final (pos, i) in (p['stops'] as List).cast<int>().indexed)
                {
                  'stop_sequence': pos + 1,
                  'stop_id': fileStops[i]['id'],
                  'arrival_offset': (p['times'] as List)[2 * pos],
                  'departure_offset': (p['times'] as List)[2 * pos + 1],
                  'stop': {'name': fileStops[i]['name']},
                },
            ],
            'trip': [
              for (final t in trips)
                if (t['pattern'] == pi)
                  {'id': t['id'], 'start_time': t['start'], 'service_calendar_id': 'toyama-cal-${t['calendar']}'},
            ],
          },
      ],
    });
  }
  for (final (ci, c) in calendars.indexed) {
    (json['calendars'] as List).add({
      'id': 'toyama-cal-$ci',
      'operator_id': toyamaOpRow,
      'name': 'c$ci',
      'weekdays': c['weekdays'],
      'start_date': c['start'],
      'end_date': c['end'],
      'skip_national_holidays': false,
      'calendar_exception': const [],
    });
  }
  return json;
}

Json _demoCatalog({
  required List<Json> subscriptions,
  required List<Json> followNotices,
  required bool member,
  required bool publicJoined,
}) => {
  // What the server returns: routes from rpc/my_routes (the operator's
  // routes for members; for others, routes they follow), general posts for
  // members only. The fake has one route, so a non-member sees it only
  // while following a stop on it.
  'operators': [
    {
      'id': opId,
      'name': {'en': 'Kitano Demo International School', 'ja': '北野デモ国際学校'},
      'timezone': 'Asia/Tokyo',
      'languages': ['en', 'ja'],
      'branding': {'color': '1E6FD9'},
      'default_visibility': 'invited_eta',
      'operator_link': [
        {
          'id': 'l1',
          'label': {'en': 'School office', 'ja': '学校事務室'},
          'url': 'mailto:office@example.org',
          'sort_order': 1,
        },
      ],
    },
  ],
  'routes': [
    if (member || subscriptions.any((s) => s['operator_id'] != toyamaOpRow) || publicJoined) {
      'id': routeId,
      'operator_id': opId,
      'name': {'en': 'Morning route A', 'ja': '朝便A'},
      'short_name': 'A',
      'color': '1E6FD9',
      'text_color': 'FFFFFF',
      'visibility': null,
      'sort_order': 0,
      'trip_pattern': [
        {
          'id': patternId,
          'name': 'Morning loop',
          'shape_id': null,
          'valid_from': null,
          'valid_until': null,
          'pattern_stop': [
            _ps(1, 's1', 0, 'Shin-Kobe Station', '新神戸駅'),
            _ps(2, 's2', 300, 'Kitano-zaka', '北野坂'),
            _ps(3, 's3', 540, 'Sannomiya', '三宮'),
            _ps(4, 's4', 900, 'Motomachi', '元町'),
            _ps(5, 's2', 1260, 'Kitano-zaka', '北野坂'),
            _ps(6, 's5', 1500, 'School', '学校'),
          ],
          'trip': [
            {'id': trip0730, 'start_time': 27000, 'service_calendar_id': calendarId},
            {'id': trip0810, 'start_time': 29400, 'service_calendar_id': calendarId},
          ],
        },
      ],
    },
  ],
  'audience_routes': [
    {'route_id': routeId, 'can_see_map': false},
  ],
  'calendars': [
    {
      'id': calendarId,
      'operator_id': opId,
      'name': 'School days',
      'weekdays': 31,
      'start_date': '2026-04-01',
      'end_date': '2027-03-31',
      'skip_national_holidays': true,
      'calendar_exception': [
        {'start_date': '2026-12-24', 'end_date': '2027-01-07', 'type': 'removed', 'reason': 'Winter break'},
      ],
    },
  ],
  'memberships': [
    if (member)
      {
        'id': 'm1',
        'operator_id': opId,
        'audience_id': 'a1',
        'revoked_at': null,
        'audience': {
          'name': {'en': 'U-10', 'ja': 'U-10'},
        },
      },
  ],
  'subscriptions': [for (final s in subscriptions) followRow(s)],
  'follow_notices': followNotices,
  'public_routes': [if (publicJoined) routeId],
  'posts': [
    if (member)
      {
        'id': 'p1',
        'operator_id': opId,
        'route_id': null,
        'category': 'general',
        'title': {'en': 'Welcome to Buspilot', 'ja': 'Buspilot へようこそ'},
        'body': {'en': 'This is a demo operator.', 'ja': 'これはデモ用の事業者です。'},
        'published_at': '2026-11-23T00:00:00Z',
      },
  ],
};

/// A live trip with its own planned stops (no pattern): a tour of the demo
/// operator, stops s1 → s3 → s5; those in [anyOrder] marked as in any order
/// (server#120), a server without the column otherwise.
Json liveTrip({
  String id = 'live-1',
  String status = 'planned',
  String serviceDate = '2026-11-23',
  String? visibleUntil = '2026-11-23T12:00:00Z',
  List<Json> events = const [],
  String? routeId,
  List<String> audienceIds = const [],
  Set<int> anyOrder = const {},
}) => {
  'id': id,
  'operator_id': opId,
  'route_id': routeId,
  'pattern_id': null,
  'trip_id': null,
  'service_date': serviceDate,
  'kind': 'live',
  'status': status,
  'off_route_since': null,
  'title': {'en': 'Museum tour', 'ja': '博物館見学'},
  'visible_until': visibleUntil,
  'trip_instance_stop': [
    _planned(1, 's1', '2026-11-23T01:00:00Z', 'Shin-Kobe Station', '新神戸駅'),
    _planned(2, 's3', '2026-11-23T01:20:00Z', 'Sannomiya', '三宮'),
    _planned(3, 's5', '2026-11-23T01:45:00Z', 'School', '学校'),
  ].map((s) => {...s, if (anyOrder.contains(s['stop_sequence'])) 'any_order': true}).toList(),
  'stop_event': events,
  'trip_instance_audience': [
    for (final a in audienceIds) {'audience_id': a},
  ],
};

Json _planned(int seq, String stopId, String arrival, String en, String ja) => {
  'stop_sequence': seq,
  'stop_id': stopId,
  'planned_arrival': arrival,
  'planned_departure': null,
  'stop': {
    'name': {'en': en, 'ja': ja},
  },
};

Json _ps(int seq, String stopId, int offset, String en, String ja, {int? departure}) => {
  'stop_sequence': seq,
  'stop_id': stopId,
  'arrival_offset': offset,
  'departure_offset': departure ?? offset,
  'stop': {
    'name': {'en': en, 'ja': ja},
  },
};

/// A trip instance of the demo pattern with stop events.
Json instance({
  required String id,
  required String tripId,
  required String serviceDate,
  required String status,
  List<Json> events = const [],
}) => {
  'id': id,
  'trip_id': tripId,
  'pattern_id': patternId,
  'route_id': routeId,
  'service_date': serviceDate,
  'kind': 'scheduled',
  'status': status,
  'off_route_since': null,
  'stop_event': events,
};

Json event(int seq, String state, {DateTime? eta, DateTime? arrived, DateTime? departed}) => {
  'stop_sequence': seq,
  'state': state,
  'eta': eta?.toUtc().toIso8601String(),
  'arrived_at': arrived?.toUtc().toIso8601String(),
  'departed_at': departed?.toUtc().toIso8601String(),
  'passed_at': null,
};

/// In-memory backend. Starts without membership until [demoCode] is redeemed
/// (unless [joined]).
class FakeApi implements BuspilotApi {
  FakeApi({bool joined = false, List<Json>? instances}) : _member = joined {
    this.instances = instances ?? [];
  }

  bool _member;
  bool offline = false;
  late List<Json> instances;

  /// Live trips with planned stops (fetchLiveTrips).
  List<Json> liveTrips = [];
  final subscriptions = <Json>[];

  /// Notes that a follow ended or was narrowed (`subscription_notice`).
  final followNotices = <Json>[];
  final calls = <String>[];
  String? deviceLanguage;
  bool deviceDeleted = false;

  /// device.push_token on the server (the engine may clear it).
  String? pushToken;

  /// National holidays ("2026-11-23" → name). None by default, so tests on
  /// Monday 2026-11-23 (a holiday) keep their buses.
  Map<String, Json> holidays = {};

  /// Calendar exceptions staff added to the demo calendar.
  List<Json> extraExceptions = [];

  /// More timetable trips of the demo pattern (e.g. after midnight).
  List<Json> extraTrips = [];

  /// Posts the server returns (null: the demo catalog's).
  List<Json>? posts;

  /// stop id → [lng, lat] the server returns from stop_location.
  Map<String, LngLat> stopLocations = {};

  /// The demo route's visibility, e.g. 'public' to show the route map (null:
  /// the operator default, invited_eta).
  String? routeVisibility;

  /// Thrown by every call, like a server error (not offline).
  Object? serverError;

  /// Thrown by [saveSubscription] only, e.g. a [LimitException] as
  /// SupabaseApi maps the server's limit error (rider-app#96).
  Object? saveError;

  void _check() {
    if (offline) throw const OfflineException('fake offline');
    if (serverError != null) throw serverError!;
  }

  /// Extra rows RLS would return from `operator` and `service_calendar`:
  /// another operator with a public route (not in rpc/my_routes).
  bool withForeignPublicRoute = false;

  /// A second route of the demo operator that also stops at Kitano-zaka
  /// (s2) and Sannomiya (s3): "Evening route B", 17:00 and 18:00.
  bool withSecondRoute = false;

  /// Whether a session exists; the first sign-in sets it.
  bool hasSession = false;

  /// Captcha tokens Supabase Auth would refuse (expired or used).
  final Set<String> rejectedCaptchaTokens = {};

  /// Supabase Auth with captcha on: a sign-in without a token is refused.
  bool captchaRequired = false;

  @override
  set captchaToken(CaptchaTokenSource? source) => _captchaToken = source;
  CaptchaTokenSource? _captchaToken;

  /// When set, [ensureSignedIn] waits for it (a link that hangs).
  Completer<void>? signInGate;

  @override
  Future<String> ensureSignedIn() async {
    await signInGate?.future;
    _check();
    if (hasSession) {
      calls.add('signIn');
      return userId;
    }
    return signInWithCaptcha(_captchaToken, (token) async {
      _check();
      if (token != null && rejectedCaptchaTokens.contains(token)) {
        calls.add('signIn:rejected:$token');
        throw CaptchaRejectedException(token);
      }
      if (token == null && captchaRequired) {
        calls.add('signIn:rejected:none');
        throw const CaptchaRejectedException('no token');
      }
      calls.add(token == null ? 'signIn' : 'signIn:$token');
      hasSession = true;
      return userId;
    });
  }

  /// `app_version_policy.min_build` and `latest_build` for the rider app
  /// (both null: no row).
  int? minBuild;
  int? latestBuild;

  /// Thrown by [fetchVersionPolicy] only, e.g. the table not existing yet.
  Object? minBuildError;

  /// Completes [fetchVersionPolicy] when set (a slow server); the read
  /// waits for it.
  Completer<void>? minBuildGate;

  @override
  Future<VersionPolicy?> fetchVersionPolicy({required String platform}) async {
    calls.add('minBuild:$platform');
    final gate = minBuildGate;
    if (gate != null) await gate.future;
    _check();
    if (minBuildError != null) throw minBuildError!;
    if (minBuild == null && latestBuild == null) return null;
    return VersionPolicy(minBuild: minBuild, latestBuild: latestBuild);
  }

  @override
  Future<bool> touchDevice({required String platform, required String language}) async {
    _check();
    calls.add('touchDevice');
    deviceLanguage = language;
    return pushToken != null;
  }

  /// Thrown by setPushToken.
  Object? pushTokenError;

  /// The anonymous user signIn returns.
  String userId = 'user-1';

  /// This device's row exists (false: setPushToken updates nothing).
  bool deviceRow = true;

  @override
  Future<bool> setPushToken(String? token) async {
    if (pushTokenError != null) throw pushTokenError!;
    calls.add('pushToken:$token');
    if (!deviceRow) return false;
    pushToken = token;
    return true;
  }

  /// When set, fetchCatalog waits for it (to test overlapping refreshes).
  Completer<void>? catalogGate;
  int catalogCalls = 0;

  /// Answers for the next redeem calls, before the normal check.
  final List<RedeemResult> redeemAnswers = [];

  @override
  Future<RedeemResult> redeemInviteCode(String code) async {
    _check();
    calls.add('redeem:$code');
    // Needs the anonymous user: signs in again when the session is gone.
    if (!hasSession) await ensureSignedIn();
    if (redeemAnswers.isNotEmpty) return redeemAnswers.removeAt(0);
    final normal = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (normal != demoCode.replaceAll('-', '')) {
      return const RedeemResult(RedeemStatus.invalid);
    }
    if (_member) return const RedeemResult(RedeemStatus.alreadyMember, operatorId: opId);
    _member = true;
    return const RedeemResult(RedeemStatus.joined, operatorId: opId);
  }

  DateTime? catalogFrom;
  int serviceDaysCalls = 0;

  @override
  Future<Json> fetchCatalog() async {
    catalogCalls++;
    onCatalog?.call();
    await catalogGate?.future;
    _check();
    calls.add('catalog');
    return _serverCatalog();
  }

  /// Answers of rpc/catalog_changes by `operator:part` (null: the operator
  /// is not visible); without one, nothing changed since the version asked.
  final Map<String, Json?> changes = {};

  /// Holds [catalogChanges] until completed.
  Completer<void>? changesGate;

  /// Thrown by [catalogChanges] (after counting the call).
  Object? changesError;

  /// Called when [fetchCatalog] reads (what was read before it).
  void Function()? onCatalog;

  @override
  Future<Json?> catalogChanges({required String operatorId, required String part, required int since}) async {
    _check();
    calls.add('changes:$part:$since');
    await changesGate?.future;
    if (changesError case final e?) throw e;
    final key = '$operatorId:$part';
    if (changes.containsKey(key)) return changes[key];
    return {'version': since, 'reset': false, 'holidays': false, 'changed': {}, 'deleted': {}};
  }

  /// The ids of each read of changed rows ([fetchCatalogRows]).
  final rowReads = <(CatalogRows, List<String>)>[];

  @override
  Future<List<Json>> fetchCatalogRows(CatalogRows rows, List<String> ids) async {
    _check();
    rowReads.add((rows, List.of(ids)));
    calls.add('rows:${rows.name}:${ids.length}');
    final json = _serverCatalog();
    List<Json> list(Object? v) => [for (final e in v as List? ?? const []) (e as Map).cast<String, dynamic>()];
    final routes = list(json['routes']);
    final patterns = [
      for (final r in routes)
        for (final p in list(r['trip_pattern'])) {...p, 'route_id': r['id']},
    ];
    return switch (rows) {
      CatalogRows.routes => [for (final r in routes) if (ids.contains(r['id'])) r],
      CatalogRows.patterns => [for (final p in patterns) if (ids.contains(p['id'])) p],
      CatalogRows.patternStops => [
        for (final p in patterns)
          if (ids.contains(p['id']))
            for (final s in list(p['pattern_stop'])) {...s, 'pattern_id': p['id']},
      ],
      CatalogRows.trips => [
        for (final p in patterns)
          for (final t in list(p['trip']))
            if (ids.contains(t['id'])) {...t, 'pattern_id': p['id']},
      ],
      CatalogRows.stops => {
        for (final p in patterns)
          for (final s in list(p['pattern_stop']))
            if (ids.contains(s['stop_id'])) s['stop_id']: {'id': s['stop_id'], 'name': (s['stop'] as Map?)?['name']},
      }.values.toList(),
      CatalogRows.operators => [for (final o in list(json['operators'])) if (ids.contains(o['id'])) o],
      CatalogRows.calendars => [for (final c in list(json['calendars'])) if (ids.contains(c['operator_id'])) c],
      CatalogRows.posts => [for (final p in list(json['posts'])) if (ids.contains(p['id'])) p],
    };
  }

  int followCalls = 0;

  /// Operators that join the catalog after [fetchOfficeOperatorIds] was
  /// read (a join during a full load).
  List<String> hiddenFromOperatorIds = [];

  @override
  Future<List<String>> fetchOfficeOperatorIds() async {
    _check();
    calls.add('operator ids');
    return [
      for (final o in (_serverCatalog()['operators'] as List).cast<Map>())
        if (o['source'] != 'import' && !hiddenFromOperatorIds.contains(o['id'])) o['id'] as String,
    ];
  }

  @override
  Future<Json> fetchFollows() async {
    _check();
    followCalls++;
    calls.add('follows');
    final json = _serverCatalog();
    return {'subscriptions': json['subscriptions'], 'follow_notices': json['follow_notices']};
  }

  /// Changes what the server has, e.g. a second timetable.
  void Function(Json catalog)? editCatalog;

  /// What the server's reads return now (fetchCatalog without counting).
  Json _serverCatalog() {
    final json = _withExceptions(
      demoCatalog(
        subscriptions: List.of(subscriptions),
        followNotices: List.of(followNotices),
        member: _member,
        publicJoined: publicJoined,
      ),
    );
    if (posts != null && _member) json['posts'] = List.of(posts!);
    editCatalog?.call(json);
    if (publicRefs.isNotEmpty) json['public_routes'] = [...json['public_routes'] as List, ...publicRefs];
    if (extraTrips.isNotEmpty) {
      for (final r in json['routes'] as List) {
        if ((r as Json)['id'] != routeId) continue;
        final pattern = (r['trip_pattern'] as List).first as Json;
        pattern['trip'] = <dynamic>[...(pattern['trip'] as List), ...extraTrips];
      }
    }
    final visibility = routeVisibility ?? (publicJoined ? 'public' : null);
    if (visibility != null) {
      for (final r in json['routes'] as List) {
        (r as Json)['visibility'] = visibility;
      }
    }
    if (withSecondRoute && _member) {
      (json['routes'] as List).add(secondRoute());
    }
    if (withForeignPublicRoute) {
      (json['operators'] as List).add({
        'id': 'hotel',
        'name': {'en': 'Harbour Hotel'},
        'timezone': 'Asia/Tokyo',
        'default_visibility': 'public',
      });
      (json['calendars'] as List).add({
        'id': 'hotel-daily',
        'operator_id': 'hotel',
        'weekdays': 127,
        'start_date': '2026-01-01',
        'end_date': '2027-12-31',
        'skip_national_holidays': false,
      });
    }
    return json;
  }

  /// rpc/service_days and national_holiday, as the server computes them.
  @override
  Future<Json> fetchServiceDays({
    required List<String> operatorIds,
    required DateTime from,
    required DateTime to,
  }) async {
    _check();
    serviceDaysCalls++;
    catalogFrom = from;
    final json = _withExceptions(demoCatalog(subscriptions: List.of(subscriptions), member: _member));
    editCatalog?.call(json);
    final serviceDays = <Json>[];
    for (final c in (json['calendars'] as List).cast<Json>()) {
      if (!operatorIds.contains(c['operator_id'])) continue;
      final cal = ServiceCalendar(c);
      for (var d = from; !d.isAfter(to); d = d.add(const Duration(days: 1))) {
        final key = formatDate(d);
        final added = cal.exceptions.any((e) => e.added && e.covers(d));
        final holiday = holidays.containsKey(key) && cal.skipNationalHolidays && !added;
        if (cal.runsOn(d) && !holiday) {
          serviceDays.add({'calendar_id': cal.id, 'service_date': key});
        }
      }
    }
    return {
      'service_days': serviceDays,
      'holidays': [
        for (final e in holidays.entries)
          if (!parseDate(e.key).isBefore(from) && !parseDate(e.key).isAfter(to))
            {'date': e.key, 'name': e.value},
      ],
    };
  }

  Json _withExceptions(Json json) {
    for (final c in (json['calendars'] as List).cast<Json>()) {
      c['calendar_exception'] = [...(c['calendar_exception'] as List? ?? const []), ...extraExceptions];
    }
    return json;
  }

  /// Reads of live trips with their own stops ([fetchLiveTrips]).
  int liveTripCalls = 0;

  @override
  Future<List<Json>> fetchLiveTrips({
    required List<String> operatorIds,
    required List<String> serviceDates,
  }) async {
    _check();
    liveTripCalls++;
    if (!_member) return const [];
    return liveTrips.where((t) => operatorIds.contains(t['operator_id'])).toList();
  }

  /// Reads of trip instances ([fetchTripInstances]) and of their live state
  /// ([fetchTripStates]).
  int tripCalls = 0;
  int stateCalls = 0;

  /// Without stop events, like the server's.
  @override
  Future<List<Json>> fetchTripInstances({
    required List<String> routeIds,
    required List<String> serviceDates,
  }) async {
    _check();
    tripCalls++;
    calls.add('trips');
    return [
      for (final i in instances)
        if (routeIds.contains(i['route_id']) && serviceDates.contains(i['service_date']))
          {...i}..remove('stop_event'),
    ];
  }

  @override
  Future<List<Json>> fetchTripStates({
    required List<String> routeIds,
    required List<String> serviceDates,
  }) async {
    _check();
    stateCalls++;
    calls.add('states:${routeIds.join(',')}');
    // The server's columns only.
    const columns = {
      'id', 'trip_id', 'pattern_id', 'route_id', 'service_date', 'kind', 'status', 'off_route_since', 'title', 'stop_event',
    };
    return [
      for (final i in instances)
        if (routeIds.contains(i['route_id']) && serviceDates.contains(i['service_date']) && i['status'] != 'planned')
          {for (final e in i.entries) if (columns.contains(e.key)) e.key: e.value},
    ];
  }

  @override
  Future<MapData> fetchMapData({
    required String? shapeId,
    required List<String> stopIds,
  }) async {
    _check();
    calls.add('mapData:${stopIds.join(',')}');
    return MapData(stops: {
      for (final id in stopIds) id: ?stopLocations[id],
    });
  }

  @override
  Future<VehiclePosition?> fetchVehicle(String tripInstanceId) async => null;

  @override
  bool isPassing(Object e) => e is OfflineException || passingErrors.contains(e);

  /// Errors the server may not give the next time.
  final passingErrors = <Object>{};

  /// The next follow reaches the server, but its answer does not come back.
  bool loseAnswer = false;

  @override
  Future<void> saveSubscription(Subscription s) async {
    _check();
    if (saveError != null) throw saveError!;
    calls.add('saveSubscription:${s.tripInstanceId ?? ''}${s.stopSequence ?? s.stopId}');
    // As on the server: only the settings change; nothing for an unknown id.
    final i = subscriptions.indexWhere((e) => e['id'] == s.id);
    if (i >= 0) subscriptions[i] = {...subscriptions[i], ...s.settingsJson()};
  }

  @override
  Future<void> createSubscription(Subscription s, {String? replaces}) async {
    _check();
    if (saveError != null) throw saveError!;
    calls.add('saveSubscription:${s.tripInstanceId ?? ''}${s.stopSequence ?? s.stopId}');
    // As on the server (server#358): the same id again changes nothing.
    if (!subscriptions.any((e) => e['id'] == s.id)) {
      _create(s);
      subscriptions.removeWhere((e) => e['id'] == replaces);
    }
    if (loseAnswer) {
      loseAnswer = false;
      throw const OfflineException('answer lost');
    }
  }

  void _create(Subscription s) {
    // As on the server: one follow per planned stop of a live trip
    // (`subscription_device_trip_instance_stop_key`), and it fills in the stop.
    if (s.isLive &&
        subscriptions.any((e) => e['trip_instance_id'] == s.tripInstanceId && e['stop_sequence'] == s.stopSequence)) {
      throw StateError('duplicate key value violates unique constraint');
    }
    String? stopOf(Json trip) {
      for (final p in (trip['trip_instance_stop'] as List? ?? const [])) {
        if ((p as Map)['stop_sequence'] == s.stopSequence) return p['stop_id'] as String?;
      }
      return null;
    }
    final liveStop = !s.isLive
        ? null
        : [for (final t in liveTrips) if (t['id'] == s.tripInstanceId) stopOf(t)].firstOrNull;
    final id = s.id;
    if (isImportedId(s.stopId ?? '')) {
      // As follow_stop_ref (server#174): the rows by id, the refs next to
      // them.
      subscriptions.add({
        ...s.toJson(),
        'id': id,
        'operator_id': toyamaOpRow,
        'stop_id': toyamaRow(s.stopId!),
        'trip_id': s.tripId == null ? null : toyamaRow(s.tripId!),
        'subscription_route': [
          for (final r in s.routeIds) {'route_id': toyamaRow(r), 'route_ref': r},
        ],
        'feed_key': toyamaOp,
        'stop_ref': s.stopId,
        'trip_ref': s.tripId,
      });
      return;
    }
    subscriptions.add({...s.toJson(), 'id': id, 'stop_id': ?liveStop ?? s.stopId});
  }

  @override
  Future<void> deleteSubscription(String id) async {
    _check();
    subscriptions.removeWhere((e) => e['id'] == id);
  }

  @override
  Future<void> dismissFollowNotice(String id) async {
    _check();
    calls.add('dismissFollowNotice:$id');
    // Marked read: the app reads unread ones only.
    followNotices.removeWhere((e) => e['id'] == id);
  }

  @override
  Future<void> leaveOperator(String operatorId) async {
    _check();
    calls.add('leave:$operatorId');
    _member = false;
    subscriptions.clear();
  }

  /// When set, deleteMyData waits for it (to act while the server deletes).
  Completer<void>? deleteGate;

  @override
  Future<void> deleteMyData() async {
    _check();
    if (deleteGate != null) await deleteGate!.future;
    calls.add('deleteMyDevice');
    deviceDeleted = true;
    pushToken = null;
    _member = false;
    publicJoined = false;
    subscriptions.clear();
  }

  /// The demo route is public (its codes resolve, it can be added).
  bool routePublic = true;

  /// Holds the answer of `joinPublicRoute` back until it completes.
  Completer<void>? joinGate;

  /// The device added the demo route from a link.
  bool publicJoined = false;

  /// Answers for the next join_public_route calls, before the normal one.
  final List<PublicJoinStatus> joinAnswers = [];

  /// Operator ids whose contact the device may read (a public route).
  Set<String> contactVisible = {opId};

  /// Codes of imported stops and routes, answered by ref (server#174).
  final importedCodes = <String, PublicTarget>{};

  /// Imported routes the device added from a link, by ref.
  final publicRefs = <String>{};

  @override
  Future<PublicTarget?> resolvePublicCode(String code) async {
    _check();
    calls.add('resolve:$code');
    final imported = importedCodes[code.toLowerCase()];
    if (imported != null) return imported;
    if (!routePublic) return null;
    return switch (code.toLowerCase()) {
      routeCode => const PublicTarget(kind: 'route', id: routeId, operatorId: opId, routeIds: [routeId]),
      stopCode => const PublicTarget(kind: 'stop', id: 's3', operatorId: opId, routeIds: [routeId]),
      _ => null,
    };
  }

  @override
  Future<PublicJoinStatus> joinPublicRoute(String id) async {
    _check();
    calls.add('joinPublic:$id');
    await joinGate?.future;
    // Needs the anonymous user: signs in again when the session is gone.
    if (!hasSession) await ensureSignedIn();
    if (joinAnswers.isNotEmpty) return joinAnswers.removeAt(0);
    if (id.startsWith('$toyamaOp:')) {
      return publicRefs.add(id) ? PublicJoinStatus.joined : PublicJoinStatus.alreadyJoined;
    }
    if (id != routeId || !routePublic) return PublicJoinStatus.notFound;
    if (publicJoined) return PublicJoinStatus.alreadyJoined;
    publicJoined = true;
    return PublicJoinStatus.joined;
  }

  @override
  Future<void> leavePublicRoute(String id) async {
    _check();
    calls.add('leavePublic:$id');
    if (id == routeId) publicJoined = false;
    publicRefs.remove(id);
  }

  @override
  Future<Json?> fetchOperatorContact(String operatorId) async {
    _check();
    calls.add('contact:$operatorId');
    if (!contactVisible.contains(operatorId)) return null;
    for (final o in demoCatalog()['operators'] as List) {
      if ((o as Json)['id'] == operatorId) return o;
    }
    return null;
  }
}

const routeB = 'route-b';
const patternB = 'pattern-b';
const tripB1700 = 'trip-b-1700';
const tripB1800 = 'trip-b-1800';

/// "Evening route B": Sannomiya → Kitano-zaka → School, school days.
Json secondRoute() => {
  'id': routeB,
  'operator_id': opId,
  'name': {'en': 'Evening route B', 'ja': '夕便B'},
  'short_name': 'B',
  'color': 'D97A1E',
  'text_color': 'FFFFFF',
  'visibility': null,
  'sort_order': 1,
  'trip_pattern': [
    {
      'id': patternB,
      'name': 'Evening',
      'shape_id': null,
      'valid_from': null,
      'valid_until': null,
      'pattern_stop': [
        _ps(1, 's3', 0, 'Sannomiya', '三宮'),
        _ps(2, 's2', 300, 'Kitano-zaka', '北野坂'),
        _ps(3, 's5', 600, 'School', '学校'),
      ],
      'trip': [
        {'id': tripB1700, 'start_time': 61200, 'service_calendar_id': calendarId},
        {'id': tripB1800, 'start_time': 64800, 'service_calendar_id': calendarId},
      ],
    },
  ],
};
