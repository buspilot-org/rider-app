import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'ewkb.dart';
import 'file_cache.dart';
import 'map_data_cache.dart';
import 'models.dart';
import 'public_code.dart';

/// [BuspilotApi] on Supabase (PostgREST + Auth).
class SupabaseApi implements BuspilotApi {
  SupabaseApi(this.client, {FileCache? files}) : _maps = MapDataCache(files ?? MemoryFileCache());

  final SupabaseClient client;

  /// Route lines and stop positions kept on the phone (rider-app#145).
  final MapDataCache _maps;

  static const _timeout = Duration(seconds: 15);

  String get _uid {
    final id = client.auth.currentUser?.id;
    if (id == null) throw StateError('not signed in');
    return id;
  }

  Future<T> _run<T>(Future<T> Function() body) => _mapped(() => body().timeout(_timeout));

  /// [_run] without the time limit, for what may wait for a person: a
  /// sign-in with the captcha box, which has its own limit (rider-app#219).
  /// The calls to the server inside need [_timeout] each.
  Future<T> _mapped<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on SocketException catch (e) {
      throw OfflineException(e);
    } on TimeoutException catch (e) {
      throw OfflineException(e);
    } on AuthRetryableFetchException catch (e) {
      throw OfflineException(e);
    } on http.ClientException catch (e) {
      throw OfflineException(e);
    } on PostgrestException catch (e, stack) {
      // Over a server limit (100 follows, ...): a plain message, not the
      // generic one (rider-app#96).
      final limit = LimitException.fromPostgres(code: e.code, message: e.message, hint: e.hint, cause: e);
      if (limit != null) Error.throwWithStackTrace(limit, stack);
      rethrow;
    }
  }

  /// The current access token for the engine's Live API, refreshed first
  /// when it expires within a minute (or always with [force]: the engine
  /// refused it, e.g. with the phone's clock off); null when not signed in.
  Future<String?> accessToken({bool force = false}) async {
    final auth = client.auth;
    var session = auth.currentSession;
    if (session == null) return null;
    final exp = session.expiresAt;
    final soon = DateTime.now().add(const Duration(minutes: 1)).millisecondsSinceEpoch ~/ 1000;
    if (force || (exp != null && exp <= soon)) {
      try {
        session = (await auth.refreshSession().timeout(_timeout)).session ?? session;
      } catch (_) {
        // The engine answers 401; the next attempt tries again.
      }
    }
    return session?.accessToken;
  }

  @override
  set captchaToken(CaptchaTokenSource? source) => _captchaToken = source;
  CaptchaTokenSource? _captchaToken;

  @override
  Future<String> ensureSignedIn() => _mapped(_signIn);

  /// The sign-in on its way, kept until the server answered it.
  Future<String>? _signingIn;

  /// Set while the sign-in waits for the captcha, which may need a person;
  /// done when that is over (never with an error).
  Completer<void>? _captcha;

  /// One anonymous sign-in at a time: start and a join right after the
  /// first start must not create two anonymous users. The captcha (when
  /// the project needs one) is inside, so every caller waits for the same.
  ///
  /// Each caller waits [_timeout] for the server, not counting the captcha.
  /// The sign-in itself goes on: a retry on a slow link gets its answer
  /// instead of a second user.
  Future<String> _signIn() async {
    final user = client.auth.currentUser;
    if (user != null) return user.id;
    final signingIn = _signingIn ??= _newSignIn();
    // It can fail while nobody listens (between the captcha and the wait).
    signingIn.ignore();
    while (true) {
      await _captcha?.future;
      try {
        return await signingIn.timeout(_timeout);
      } on TimeoutException {
        // The server refused the token, and the captcha is there again.
        if (_captcha == null) rethrow;
      }
    }
  }

  Future<String> _newSignIn() async {
    final source = _captchaToken;
    Future<String?> token() async {
      final waiting = _captcha = Completer<void>();
      try {
        return await source!();
      } finally {
        _captcha = null;
        waiting.complete();
      }
    }

    try {
      return await signInWithCaptcha(source == null ? null : token, (token) async {
        try {
          final res = await client.auth.signInAnonymously(captchaToken: token);
          return res.user!.id;
        } on AuthApiException catch (e) {
          // Supabase Auth with captcha on: no token (a build without the
          // site key), or one that expired or was used already.
          if (e.code == ErrorCode.captchaFailed.code) throw CaptchaRejectedException(e);
          rethrow;
        }
      });
    } finally {
      _signingIn = null;
    }
  }

  @override
  Future<bool> touchDevice({
    required String platform,
    required String language,
  }) => _run(() async {
    final rows = await client
        .from('device')
        .upsert({
          'id': _uid,
          'platform': platform,
          'language': language,
          'last_seen_at': DateTime.now().toUtc().toIso8601String(),
        })
        .select('push_token');
    return rows.isNotEmpty && rows.first['push_token'] != null;
  });

  @override
  Future<bool> setPushToken(String? token) => _run(() async {
    final rows = await client.from('device').update({'push_token': token}).eq('id', _uid).select('id');
    return rows.isNotEmpty;
  });

  @override
  Future<RedeemResult> redeemInviteCode(String code) => _mapped(() async {
    Future<dynamic> call() => client.rpc('redeem_invite_code', params: {'p_code': code}).timeout(_timeout);
    // Signed in first (the call needs the anonymous user), and once more
    // with a fresh session if the server refused the token: right after
    // the first start the session may not be usable yet (#16).
    await _signIn();
    dynamic rows;
    try {
      rows = await call();
    } on PostgrestException catch (e) {
      if (!_isAuthError(e)) rethrow;
      if (client.auth.currentSession == null) {
        await _signIn();
      } else {
        try {
          await client.auth.refreshSession().timeout(_timeout);
        } on AuthRetryableFetchException {
          rethrow; // Offline: retry later.
        } on AuthException {
          // The anonymous user is gone on the server (deleted, refresh
          // token revoked): start as a new one, which has no memberships.
          await client.auth.signOut(scope: SignOutScope.local).timeout(_timeout);
          await _signIn();
        }
      }
      rows = await call();
    }
    final list = rows is List ? rows : const [];
    if (list.isEmpty || list.first is! Map) {
      debugPrint('Redeem: empty answer');
      return const RedeemResult(RedeemStatus.notChecked);
    }
    final row = list.first as Map;
    final status = switch (row['status']) {
      'joined' => RedeemStatus.joined,
      'already_member' => RedeemStatus.alreadyMember,
      'invalid' => RedeemStatus.invalid,
      'revoked' => RedeemStatus.revoked,
      'rate_limited' => RedeemStatus.rateLimited,
      _ => RedeemStatus.notChecked,
    };
    if (status == RedeemStatus.notChecked) debugPrint('Redeem: unexpected answer ${row['status']}');
    return RedeemResult(status, operatorId: row['operator_id'] as String?);
  });

  @override
  Future<PublicTarget?> resolvePublicCode(String code) => _run(() => resolvePublicCodeOn(client, code));

  @override
  Future<PublicJoinStatus> joinPublicRoute(String routeId) => _mapped(() async {
    // Needs the anonymous user (authenticated only).
    await _signIn();
    final call = isImportedId(routeId)
        ? client.rpc('join_public_route_ref', params: {'p_route_ref': routeId})
        : client.rpc('join_public_route', params: {'p_route_id': routeId});
    final rows = await call.timeout(_timeout);
    final list = rows is List ? rows : const [];
    final status = list.isNotEmpty && list.first is Map ? (list.first as Map)['status'] : null;
    return switch (status) {
      'joined' => PublicJoinStatus.joined,
      'already_joined' => PublicJoinStatus.alreadyJoined,
      'not_found' => PublicJoinStatus.notFound,
      'limit_reached' => PublicJoinStatus.limitReached,
      'rate_limited' => PublicJoinStatus.rateLimited,
      _ => PublicJoinStatus.notChecked,
    };
  });

  @override
  Future<void> leavePublicRoute(String routeId) => _run(() async {
    await client
        .from('public_route_member')
        .delete()
        .eq('device_id', _uid)
        .eq(isImportedId(routeId) ? 'route_ref' : 'route_id', routeId);
  });

  @override
  Future<Json?> fetchOperatorContact(String operatorId) => _run(() async {
    final rows = await client
        .from('operator')
        .select('id,name,branding,operator_link(id,label,url,sort_order)')
        .eq('id', operatorId);
    return rows.isEmpty ? null : rows.first;
  });

  /// PostgREST refused the JWT (missing, expired, not yet valid), or the
  /// function found no signed-in user.
  static bool _isAuthError(PostgrestException e) =>
      e.code == '401' || (e.code?.startsWith('PGRST30') ?? false) || e.code == '42501';

  @override
  Future<List<String>> fetchOfficeOperatorIds() => _run(() async {
    // Filtered here: `source` may be null (an SQL `<>` drops those rows).
    final rows = await client.from('operator').select('id,source');
    return [
      for (final r in rows)
        if (r['source'] != 'import') r['id'] as String,
    ];
  });

  @override
  Future<Json> fetchCatalog() => _run(() async {
    var partial = false;
    final results = await Future.wait<List<dynamic>>([
      // Routes of joined operators and followed routes only; reading `route`
      // would return every public route as well. A public route opened from
      // a link is still read from `route` by id.
      client
          .rpc('my_routes')
          .select(_routeColumns),
      client.from('audience_route').select('route_id,can_see_map'),
      client
          .from('membership')
          .select('id,operator_id,audience_id,revoked_at,audience(name)')
          .eq('device_id', _uid),
      _subscriptions(),
      // Public routes added from a link (they can be removed again).
      // A server without the table (before server#65) must not break home.
      client
          .from('public_route_member')
          .select('route_id,route_ref,operator_id')
          .eq('device_id', _uid)
          .then<List<dynamic>>(
            (rows) => rows,
            onError: (Object e) {
              if (e is! PostgrestException) throw e;
              debugPrint('Public routes not read: ${e.message}');
              partial = true;
              return const [];
            },
          ),
      _followNotices(onUnread: () => partial = true),
    ]);
    final routes = results[0];
    final members = {
      for (final m in results[2])
        if ((m as Map)['revoked_at'] == null) m['operator_id'] as String,
    };
    final routeIds = {for (final r in routes) (r as Map)['id'] as String};
    // Only the device's operators (joined, or of its routes) and their
    // calendars (rider-app#140): `operator` and `service_calendar` also
    // return every public operator's rows, which the app drops anyway
    // ([visibleCatalog]).
    final operatorIds = {...members, for (final r in routes) (r as Map)['operator_id'] as String}.toList()..sort();
    // Posts: RLS shows general posts to members only, but also the route
    // posts of every public route; ask for the device's own so those do not
    // crowd them out under the limit.
    final filters = [
      if (members.isNotEmpty) 'operator_id.in.(${members.join(',')})',
      if (routeIds.isNotEmpty) 'route_id.in.(${routeIds.join(',')})',
    ];
    final none = Future<List<dynamic>>.value(const []);
    final more = await Future.wait<List<dynamic>>([
      operatorIds.isEmpty
          ? none
          : client
                .from('operator')
                .select(_operatorColumns)
                .inFilter('id', operatorIds),
      operatorIds.isEmpty
          ? none
          : client
                .from('service_calendar')
                .select(_calendarColumns)
                .inFilter('operator_id', operatorIds),
      filters.isEmpty
          ? none
          : client
                .from('post')
                .select(_postColumns)
                .or(filters.join(','))
                .order('published_at', ascending: false)
                .limit(100),
    ]);
    return {
      'operators': more[0],
      'routes': routes,
      'audience_routes': results[1],
      'calendars': more[1],
      'memberships': results[2],
      'subscriptions': results[3],
      // An imported route has a ref (server#174), as the area files name it;
      // its operator tells which area file (rider-app#144).
      'public_routes': results[4],
      'follow_notices': results[5],
      'posts': more[2],
      // Not everything was read: no timetable goes from the phone for it.
      if (partial) 'partial': true,
    };
  });

  Future<List<dynamic>> _subscriptions() =>
      client.from('subscription').select(_subscriptionColumns).eq('device_id', _uid);

  /// Follows that ended or were narrowed (server#73), until closed.
  Future<List<dynamic>> _followNotices({void Function()? onUnread}) => client
      .from(_noticeTable)
      // All columns: names and a nearby stop where the server has them.
      .select()
      .eq('device_id', _uid)
      .isFilter('read_at', null)
      .order('created_at')
      .then<List<dynamic>>(
        (rows) => rows,
        onError: (Object e) {
          if (e is! PostgrestException) throw e;
          debugPrint('Follow notices not read: ${e.message}');
          onUnread?.call();
          return const [];
        },
      );

  @override
  Future<Json> fetchFollows() => _run(() async {
    final results = await Future.wait([_subscriptions(), _followNotices()]);
    return {'subscriptions': results[0], 'follow_notices': results[1]};
  });

  @override
  Future<Json?> catalogChanges({required String operatorId, required String part, required int since}) => _run(() async {
    final json = await client.rpc<dynamic>(
      'catalog_changes',
      params: {'p_operator': operatorId, 'p_part': part, 'p_since': since},
    );
    return json is Map ? json.cast<String, dynamic>() : null;
  });

  @override
  Future<List<Json>> fetchCatalogRows(CatalogRows rows, List<String> ids) => _run(() async {
    if (ids.isEmpty) return const <Json>[];
    final List<Map<String, dynamic>> out = switch (rows) {
      CatalogRows.routes => await client.rpc('my_routes').inFilter('id', ids).select(_routeColumns),
      CatalogRows.patterns => await client.from('trip_pattern').select('route_id,$_patternColumns').inFilter('id', ids),
      CatalogRows.patternStops =>
        await client.from('pattern_stop').select('pattern_id,$_patternStopColumns').inFilter('pattern_id', ids),
      CatalogRows.trips => await client.from('trip').select('pattern_id,$_tripColumns').inFilter('id', ids),
      CatalogRows.stops => await client.from('stop').select('id,name').inFilter('id', ids),
      CatalogRows.operators => await client.from('operator').select(_operatorColumns).inFilter('id', ids),
      CatalogRows.calendars => await client.from('service_calendar').select(_calendarColumns).inFilter('operator_id', ids),
      CatalogRows.posts => await client.from('post').select(_postColumns).inFilter('id', ids),
    };
    return [for (final r in out) r.cast<String, dynamic>()];
  });

  @override
  Future<Json> fetchServiceDays({
    required List<String> operatorIds,
    required DateTime from,
    required DateTime to,
  }) => _run(() async {
    final results = await Future.wait<List<dynamic>>([
      client
          .from('national_holiday')
          .select('date,name')
          .gte('date', formatDate(from))
          .lte('date', formatDate(to)),
      // Per operator of the device's routes, not every public operator's
      // calendar.
      for (final op in operatorIds)
        client.rpc(
          'service_days',
          params: {'p_from': formatDate(from), 'p_to': formatDate(to), 'p_operator_id': op},
        ).select('calendar_id,service_date'),
    ]);
    return {
      'holidays': results.first,
      'service_days': [for (final days in results.skip(1)) ...days],
    };
  });

  /// Columns of a trip instance without its stop events: which trips
  /// exist, for the timetable's trips and the live state laid over them.
  static const _instanceColumns = 'id,trip_id,pattern_id,route_id,service_date,kind,status,off_route_since,title';

  @override
  Future<List<Json>> fetchTripInstances({
    required List<String> routeIds,
    required List<String> serviceDates,
  }) => _run(() async {
    if (routeIds.isEmpty || serviceDates.isEmpty) return const <Json>[];
    final rows = await client
        .from('trip_instance')
        .select(_instanceColumns)
        .inFilter('route_id', routeIds)
        .inFilter('service_date', serviceDates);
    return [for (final r in rows) r.cast<String, dynamic>()];
  });

  @override
  Future<List<Json>> fetchTripStates({
    required List<String> routeIds,
    required List<String> serviceDates,
  }) => _run(() async {
    if (routeIds.isEmpty || serviceDates.isEmpty) return const <Json>[];
    final rows = await client
        .from('trip_instance')
        .select(
          '$_instanceColumns,'
          'stop_event(stop_sequence,state,eta,arrived_at,departed_at,passed_at)',
        )
        .inFilter('route_id', routeIds)
        .inFilter('service_date', serviceDates)
        // Planned trips have blank stop events: the index has them.
        .neq('status', 'planned');
    return [for (final r in rows) r.cast<String, dynamic>()];
  });

  @override
  Future<List<Json>> fetchLiveTrips({
    required List<String> operatorIds,
    required List<String> serviceDates,
  }) => _run(() async {
    if (operatorIds.isEmpty) return const <Json>[];
    final now = DateTime.now().toUtc().toIso8601String();
    final rows = await client
        .from('trip_instance')
        .select(
          'id,operator_id,route_id,pattern_id,trip_id,service_date,kind,status,'
          'off_route_since,progress_at,title,visible_until,updated_at,'
          // All columns: an older server has no any_order (server#120), and
          // naming it would fail there.
          'trip_instance_stop(*,stop(name)),'
          // The rider's own audiences of the trip (server#127), for team
          // follows; none on an older server.
          'trip_instance_audience(audience_id),'
          'stop_event(stop_sequence,state,eta,arrived_at,departed_at,passed_at,updated_at)',
        )
        .eq('kind', 'live')
        .isFilter('pattern_id', null)
        .inFilter('operator_id', operatorIds)
        .or(
          'visible_until.gt.$now,'
          'and(visible_until.is.null,service_date.in.(${serviceDates.join(',')}))',
        );
    return [for (final r in rows) r.cast<String, dynamic>()];
  });

  @override
  Future<MapData> fetchMapData({
    required String? shapeId,
    required List<String> stopIds,
  }) async {
    try {
      return await _run(() async {
        // Side by side; a failure of either is handled through the await.
        final stops = _stopPositions(stopIds)..ignore();
        final line = shapeId == null ? const <LngLat>[] : await _shapeLine(shapeId);
        return MapData(line: line, stops: await stops);
      });
    } on OfflineException {
      // Weak signal: the map as it was last shown, if it was.
      final kept = await _maps.offline(shapeId: shapeId, stopIds: stopIds);
      if (kept != null) return kept;
      rethrow;
    }
  }

  Future<Map<String, LngLat>> _stopPositions(List<String> stopIds) async {
    if (stopIds.isEmpty) return const {};
    final rows = await client.from('stop_location').select('id,location').inFilter('id', stopIds);
    final stops = {
      for (final r in rows)
        if (decodeEwkb(r['location']) case [final p]) r['id'] as String: p,
    };
    unawaited(stops.isEmpty ? _maps.forgetStops(stopIds) : _maps.saveStops(stopIds, stops));
    return stops;
  }

  /// The line of [shapeId]. A kept line is reused while the shape's
  /// `updated_at` is unchanged (Office edits shapes in place); asking for
  /// the timestamp also checks that the rider still sees the shape. Without
  /// a kept line it is loaded with its timestamp in one query.
  Future<List<LngLat>> _shapeLine(String shapeId) async {
    final kept = await _maps.kept(shapeId);
    if (kept != null) {
      final rows = await client.from('shape').select('updated_at').eq('id', shapeId);
      final version = rows.isEmpty ? null : rows.first['updated_at'];
      if (version == kept.version) return kept.line;
      if (version is! String) {
        unawaited(_maps.forgetLine(shapeId));
        return const [];
      }
    }
    final rows = await client.from('shape').select('geom,updated_at').eq('id', shapeId);
    if (rows.isEmpty) {
      if (kept != null) unawaited(_maps.forgetLine(shapeId));
      return const [];
    }
    final hex = rows.first['geom'];
    final line = decodeEwkb(hex) ?? const <LngLat>[];
    final at = rows.first['updated_at'];
    if (line.isNotEmpty && hex is String && at is String) unawaited(_maps.saveLine(shapeId, at, hex));
    return line;
  }

  @override
  Future<VehiclePosition?> fetchVehicle(String tripInstanceId) => _run(() async {
    final rows = await client
        .from('vehicle_state')
        .select('location,recorded_at')
        .eq('trip_instance_id', tripInstanceId);
    if (rows.isEmpty) return null;
    final p = decodeEwkb(rows.first['location']);
    if (p == null || p.isEmpty) return null;
    return VehiclePosition(
      p.first,
      DateTime.tryParse(rows.first['recorded_at'] as String? ?? ''),
    );
  });

  @override
  Future<void> saveSubscription(Subscription subscription) => _run(() async {
    // Only the settings change; what a follow targets is fixed (server#73).
    await client.from('subscription').update(subscription.settingsJson()).eq('id', subscription.id!);
  });

  @override
  bool isPassing(Object e) => !isRefusal(e);

  /// The database said no to what was asked. Anything else (a connection cut
  /// while it is set up, a login page of a Wi-Fi, an old token, a restart)
  /// says nothing about the change itself.
  static bool isRefusal(Object e) =>
      e is LimitException || e is PostgrestException && _refused.hasMatch(e.code ?? '');

  /// Postgres: bad data, a broken rule, no right, an error raised by one of
  /// our functions. Not a missing row this one points to (`23503`): the
  /// phone itself may not be known yet.
  static final _refused = RegExp(r'^(22...|23(?!503)...|42...|P0...)$');

  @override
  Future<void> createSubscription(Subscription subscription, {String? replaces}) => _run(() async {
    final id = subscription.id!;
    if (subscription.isLive) {
      // The server fills in the scope and the stop. Sent again with the
      // same id: nothing happens.
      await client
          .from('subscription')
          .upsert({
            'id': id,
            'operator_id': subscription.operatorId,
            'device_id': _uid,
            'trip_instance_id': subscription.tripInstanceId,
            'stop_sequence': subscription.stopSequence,
            ...subscription.settingsJson(),
          }, onConflict: 'id', ignoreDuplicates: true);
      if (replaces != null) await client.from('subscription').delete().eq('id', replaces);
      return;
    }
    // The follow and its routes in one call (server#73); an imported stop
    // by its ref (server#174).
    final byRef = isImportedId(subscription.stopId!);
    await client.rpc<Map<String, dynamic>>(
      byRef ? 'follow_stop_ref' : 'follow_stop',
      params: {
        byRef ? 'p_stop_ref' : 'p_stop_id': subscription.stopId,
        'p_scope': subscription.scopeName,
        byRef ? 'p_route_refs' : 'p_route_ids': subscription.scope == FollowScope.routes ? subscription.routeIds : null,
        byRef ? 'p_trip_ref' : 'p_trip_id': subscription.tripId,
        'p_schedule': subscription.scheduleName,
        'p_weekdays': subscription.schedule.days == FollowDays.weekdays ? subscription.schedule.weekdays : null,
        'p_on_date': subscription.schedule.date == null ? null : formatDate(subscription.schedule.date!),
        'p_trigger': subscription.trigger.name,
        'p_trigger_value': subscription.triggerValue,
        'p_notify_passed': subscription.notifyPassed,
        'p_id': id,
        'p_replaces': replaces,
        // Only for a team follow: an older server has no such parameter.
        if (subscription.isTeam) 'p_audience_id': subscription.audienceId,
      },
    );
    // follow_stop takes no pause: set it afterwards.
    if (subscription.mutedUntil != null) {
      await client
          .from('subscription')
          .update({'muted_until': subscription.mutedUntil!.toUtc().toIso8601String()})
          .eq('id', id);
    }
  });

  @override
  Future<void> dismissFollowNotice(String id) => _run(() async {
    // Kept on the server for 30 days; the app shows unread ones.
    await client.from(_noticeTable).update({'read_at': DateTime.now().toUtc().toIso8601String()}).eq('id', id);
  });

  @override
  Future<void> deleteSubscription(String id) => _run(() async {
    await client.from('subscription').delete().eq('id', id);
  });

  @override
  Future<void> leaveOperator(String operatorId) => _run(() async {
    await client
        .from('membership')
        .delete()
        .eq('device_id', _uid)
        .eq('operator_id', operatorId)
        .isFilter('revoked_at', null);
  });

  @override
  Future<void> deleteMyData() => _run(() async {
    // Deletes the anonymous user; device, memberships, subscriptions and the
    // alert log follow by cascade. The session is then invalid, so sign out
    // locally only.
    await client.rpc('delete_my_device');
    await client.auth.signOut(scope: SignOutScope.local);
  });

  @override
  Future<VersionPolicy?> fetchVersionPolicy({required String platform}) => _run(() async {
    Future<VersionPolicy?> read() async {
      final row = await client
          .from('app_version_policy')
          .select('min_build,latest_build')
          .eq('app', 'rider')
          .eq('platform', platform)
          .maybeSingle();
      if (row == null) return null;
      int? build(Object? v) => v is num ? v.toInt() : null;
      return VersionPolicy(minBuild: build(row['min_build']), latestBuild: build(row['latest_build']));
    }

    try {
      return await read();
    } on AuthRetryableFetchException {
      rethrow;
    } on AuthException {
      // The client refreshes an expired session first; a dead one (device
      // deleted after 90 days) is cleared, and the read goes again with the
      // publishable key, as before a first sign-in.
      return read();
    }
  });
}

/// The columns of the catalog's reads ([SupabaseApi.fetchCatalog]), shared
/// with the reads of changed rows ([SupabaseApi.fetchCatalogRows]), so a
/// changed row looks as it would after a full load.
const _patternStopColumns = 'stop_sequence,stop_id,arrival_offset,departure_offset,stop(name)';
const _tripColumns = 'id,start_time,service_calendar_id,headsign';
const _patternColumns = 'id,name,shape_id,direction,valid_from,valid_until,pattern_stop($_patternStopColumns),trip($_tripColumns)';
const _routeColumns =
    'id,operator_id,name,short_name,color,text_color,visibility,sort_order,trip_pattern($_patternColumns)';
const _operatorColumns =
    'id,name,timezone,languages,branding,default_visibility,source,operator_link(id,label,url,sort_order)';
// Exception ids too: a changed exception is found in its calendar.
const _calendarColumns =
    'id,operator_id,name,weekdays,start_date,end_date,skip_national_holidays,'
    'calendar_exception(id,start_date,end_date,type,reason)';
// expires_at: the app hides an expired post itself, also offline and in the
// minute before the server reports the expiry (server#258).
const _postColumns = 'id,operator_id,route_id,category,title,body,published_at,expires_at';

/// The follow columns (server#73), with the chosen routes.
const _subscriptionColumns =
    'id,operator_id,scope,stop_id,trip_id,trip_instance_id,stop_sequence,schedule,weekdays,'
    'on_date,trigger,trigger_value,notify_passed,muted_until,subscription_route(route_id,route_ref),'
    // Live times and alerts are paused (server#260).
    'live_paused_at,'
    // Refs of an imported follow (server#174): the app knows imported stops,
    // routes and trips by them.
    'feed_key,stop_ref,trip_ref,'
    // A team follow (server#122) and the stop's name: a team's stop may be on
    // no route, so the catalog does not know it.
    'audience_id,stop(name)';

/// Notes that a follow ended or was narrowed (server#73).
const _noticeTable = 'follow_notice';
