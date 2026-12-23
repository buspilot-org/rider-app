import 'ewkb.dart';
import 'models.dart';

/// Result of redeeming an invite code (public.redeem_invite_code).
enum RedeemStatus {
  joined,
  alreadyMember,
  invalid,
  revoked,
  rateLimited,

  /// The server gave no answer the app understands (an empty result): the
  /// code was not checked. Retryable; never shown as "invalid".
  notChecked,
}

class RedeemResult {
  const RedeemResult(this.status, {this.operatorId});
  final RedeemStatus status;
  final String? operatorId;
}

/// A public link's code, resolved (`public.resolve_public_code`).
class PublicTarget {
  const PublicTarget({required this.kind, required this.id, required this.operatorId, required this.routeIds});

  /// "stop" or "route".
  final String kind;

  /// The stop's or route's id.
  final String id;
  final String operatorId;

  /// A route: its own id. A stop: the public routes serving it. Null for a
  /// stop of an imported feed (server#175): the server no longer knows its
  /// routes, so they come from the area files (rider-app#129).
  final List<String>? routeIds;
}

/// Result of adding a public route (`public.join_public_route`).
enum PublicJoinStatus {
  joined,
  alreadyJoined,

  /// Not public (any more) or deleted.
  notFound,

  /// The device has 50 public routes.
  limitReached,
  rateLimited,

  /// No answer the app understands; retryable.
  notChecked,
}

/// Geometry for the route map. Empty when the device may not see the map
/// (RLS returns nothing).
class MapData {
  const MapData({this.line = const [], this.stops = const {}});

  final List<LngLat> line;

  /// stop id → position.
  final Map<String, LngLat> stops;

  bool get isEmpty => line.isEmpty && stops.isEmpty;
}

/// The bus position of an active trip (map level only).
class VehiclePosition {
  const VehiclePosition(this.position, this.recordedAt);
  final LngLat position;
  final DateTime? recordedAt;
}

/// Trip instances from Supabase: which trips exist (ids for the
/// engine's live state and for follows), and the live state itself only
/// when the engine's Live API does not answer (rider-app#140). There are no
/// Supabase Realtime subscriptions.
abstract class LiveSource {
  /// Trip instances of [routeIds] on [serviceDates] ("2026-11-23"), every
  /// status, without stop events: which trips exist. Planned trips change
  /// only when staff change the plan, so this is read with the catalog and
  /// when the engine names a trip the app does not know.
  Future<List<Json>> fetchTripInstances({
    required List<String> routeIds,
    required List<String> serviceDates,
  });

  /// The trips of [routeIds] on [serviceDates] that are not planned
  /// (running, ended or cancelled), with their stop events: the live state
  /// when the engine is not reachable.
  Future<List<Json>> fetchTripStates({
    required List<String> routeIds,
    required List<String> serviceDates,
  });

  /// Live trips with their own planned stops (`kind = live`, no pattern) of
  /// [operatorIds]: shown until `visible_until`, or on [serviceDates] when
  /// that is not set. With planned stops (`trip_instance_stop`, stop names)
  /// and stop events.
  Future<List<Json>> fetchLiveTrips({
    required List<String> operatorIds,
    required List<String> serviceDates,
  });

  /// The bus of an active trip, if the device may see it on a map.
  Future<VehiclePosition?> fetchVehicle(String tripInstanceId);
}

/// Thrown when the network or the server is not reachable.
class OfflineException implements Exception {
  const OfflineException([this.cause]);
  final Object? cause;
  @override
  String toString() => 'OfflineException($cause)';
}

/// Supabase Auth refused the captcha token (missing, expired or used), so
/// the anonymous sign-in did not happen; get a new token and try again.
class CaptchaRejectedException implements Exception {
  const CaptchaRejectedException(this.cause);

  final Object cause;

  @override
  String toString() => 'CaptchaRejectedException($cause)';
}

/// Supabase Auth wants a captcha token and this build cannot get one (it
/// has no site key: an old build, or one built without it). Only a newer
/// version of the app can sign in (rider-app#97).
class UpdateRequiredException implements Exception {
  const UpdateRequiredException(this.cause);

  final Object cause;

  @override
  String toString() => 'UpdateRequiredException($cause)';
}

/// The server refused a write that would go over one of its limits (server
/// README, "Size limits"; rider-app#96).
///
/// [key] is the limit, for example [followsPerDevice]; [max] the most the
/// server allows, when it said so. A key the app does not know is shown as
/// a plain "too much" message, never as the server's text.
class LimitException implements Exception {
  const LimitException(this.key, {this.max, this.cause});

  /// Follows of one device (`limit:follows_per_device:100`).
  static const followsPerDevice = 'follows_per_device';

  /// Routes of one follow (`limit:routes_per_follow:50`).
  static const routesPerFollow = 'routes_per_follow';

  /// How early an alert comes: 1–120 minutes or 1–50 stops (constraint
  /// `subscription_trigger_value_size`).
  static const triggerValue = 'trigger_value';

  /// The push token's length, 1024 (constraint `device_push_token_size`).
  static const pushToken = 'push_token';

  final String key;
  final int? max;
  final Object? cause;

  /// The limit a Postgres error names, or null when it is no limit error:
  /// a hint `limit:<key>:<n>` (`54000`, also `22023`), a `54000` without
  /// one, or a `23514` on a `<table>_<column>_size` constraint.
  static LimitException? fromPostgres({String? code, String? message, String? hint, Object? cause}) {
    final m = RegExp(r'^limit:([a-z0-9_]+):(\d+)$').firstMatch(hint?.trim() ?? '');
    if (m != null) return LimitException(m[1]!, max: int.tryParse(m[2]!), cause: cause);
    if (code == '54000') return LimitException('', cause: cause);
    if (code == '23514') {
      final size = RegExp(r'\b([a-z0-9_]+)_size\b').firstMatch(message ?? '');
      if (size == null) return null;
      return switch (size[1]) {
        'subscription_trigger_value' => LimitException(triggerValue, cause: cause),
        'device_push_token' => LimitException(pushToken, max: 1024, cause: cause),
        _ => LimitException('${size[1]}_size', cause: cause),
      };
    }
    return null;
  }

  @override
  String toString() => 'LimitException($key, $max, $cause)';
}

/// Gets a captcha token; null when none can be had (offline, blocked).
typedef CaptchaTokenSource = Future<String?> Function();

/// One anonymous sign-in with a captcha token from [source] (null: none
/// needed): a token Supabase refuses (expired while the person was slow,
/// or used) is replaced once. Without a source, a refusal means Supabase
/// wants a token this build cannot get: [UpdateRequiredException].
Future<T> signInWithCaptcha<T>(CaptchaTokenSource? source, Future<T> Function(String? token) signIn) async {
  if (source == null) {
    try {
      return await signIn(null);
    } on CaptchaRejectedException catch (e) {
      throw UpdateRequiredException(e);
    }
  }
  for (var attempt = 0; ; attempt++) {
    final token = await source();
    // No token: the page did not load (offline) or Turnstile gave up.
    if (token == null) throw const OfflineException('no captcha token');
    try {
      return await signIn(token);
    } on CaptchaRejectedException {
      if (attempt >= 1) rethrow;
    }
  }
}

/// Everything the app reads and writes on the backend. RLS decides what the
/// anonymous device sees, so the app simply reads.
abstract class BuspilotApi implements LiveSource {
  /// Where a new anonymous sign-in gets its captcha token (server#10), for
  /// every sign-in: the first start, and a join or public link that finds
  /// the session gone. Null: the project needs no captcha.
  set captchaToken(CaptchaTokenSource? source);

  /// Signs in anonymously unless a session exists; returns the user id.
  /// With [captchaToken] set, no token throws [OfflineException] and two
  /// refused tokens [CaptchaRejectedException]; without it, a refusal
  /// throws [UpdateRequiredException].
  Future<String> ensureSignedIn();

  /// Creates or refreshes this device's row (`last_seen_at`, language,
  /// platform). Inactive devices are deleted after 90 days. Returns whether
  /// the row has a push token (the engine clears an invalid one).
  Future<bool> touchDevice({required String platform, required String language});

  /// Stores the push token (null removes it). Returns whether this
  /// device's row was there to take it.
  Future<bool> setPushToken(String? token);

  Future<RedeemResult> redeemInviteCode(String code);

  /// The stop or route of a public link's code; null when the code is
  /// unknown, revoked, not public (any more) or deleted.
  Future<PublicTarget?> resolvePublicCode(String code);

  /// Adds a public route to this device, without an invite code.
  Future<PublicJoinStatus> joinPublicRoute(String routeId);

  /// Removes a public route added with [joinPublicRoute].
  Future<void> leavePublicRoute(String routeId);

  /// The operator's name and contact links (`operator_link`), if the device
  /// may see the operator (it has a public route). For "this service is not
  /// shown here any more" with whom to ask.
  Future<Json?> fetchOperatorContact(String operatorId);

  /// Operators, the device's routes (`rpc/my_routes`) with patterns, stops
  /// and trips, calendars, memberships, subscriptions and posts, as raw JSON
  /// for [Catalog].
  Future<Json> fetchCatalog();

  /// What changed in a part of an Office operator's catalog since version
  /// [since] (`rpc/catalog_changes`, server#253): `{version, reset,
  /// holidays, changed: {table: [ids]}, deleted: {table: [ids]}}`, or
  /// `{version, reset: true}` when the server's log cannot tell. Null for an
  /// operator the device may not see (or an unknown or imported one).
  Future<Json?> catalogChanges({required String operatorId, required String part, required int since});

  /// Rows of the catalog by id (at most about 100 per call), read as
  /// [fetchCatalog] reads them, so row-level security decides: an id that
  /// does not come back is gone for this device. [CatalogRows.patternStops]
  /// takes pattern ids, [CatalogRows.calendars] operator ids.
  Future<List<Json>> fetchCatalogRows(CatalogRows rows, List<String> ids);

  /// The ids of the Office operators the device may see now (row-level
  /// security decides, as for [fetchCatalog]): read before a full load, so
  /// their catalog versions are known from before it (rider-app#148).
  Future<List<String>> fetchOfficeOperatorIds();

  /// The device's follows and the notes that a follow ended or was
  /// narrowed, as [fetchCatalog] has them: `{subscriptions,
  /// follow_notices}`.
  Future<Json> fetchFollows();

  /// Service days of [operatorIds]' calendars (`rpc/service_days`, national
  /// holidays applied) and the national holidays from [from] to [to] (at
  /// most 400 days): `{"service_days": [...], "holidays": [...]}`.
  Future<Json> fetchServiceDays({
    required List<String> operatorIds,
    required DateTime from,
    required DateTime to,
  });

  /// Map geometry of a pattern (only returned at map level).
  Future<MapData> fetchMapData({
    required String? shapeId,
    required List<String> stopIds,
  });

  /// Creates a follow with its routes, under the id made by the app
  /// ([Subscription.id]): safe to call again when the answer was lost
  /// (server#358). [replaces] is the follow it takes the place of. A stop
  /// can have several follows (two departures).
  Future<void> createSubscription(Subscription subscription, {String? replaces});

  /// Updates a follow's settings (days, alert, pause; what it follows cannot
  /// change).
  Future<void> saveSubscription(Subscription subscription);

  /// Whether the error [e] of a call may be gone the next time (a broken
  /// connection, a busy server), unlike a refusal.
  bool isPassing(Object e);

  Future<void> deleteSubscription(String id);

  /// The rider closed the note that a follow ended or was narrowed.
  Future<void> dismissFollowNotice(String id);

  /// Leaves an operator: deletes the device's memberships. The server drops
  /// subscriptions the device can no longer see.
  Future<void> leaveOperator(String operatorId);

  /// Deletes this device on the server (`rpc/delete_my_device`: the
  /// anonymous user, device, memberships, subscriptions and alert log) and
  /// signs out.
  Future<void> deleteMyData();

  /// The rider app's row of `public.app_version_policy` for [platform]
  /// ("android" or "ios"): the lowest build the server still supports
  /// (server#149) and the newest build in the store (server#151); null: no
  /// row. Readable without a session, so the app reads it before it signs
  /// in.
  Future<VersionPolicy?> fetchVersionPolicy({required String platform});
}

/// What [BuspilotApi.fetchCatalogRows] reads.
enum CatalogRows {
  /// Routes with their patterns, stops and trips, through `rpc/my_routes`
  /// (only the device's routes).
  routes,

  /// Patterns with their stops and trips, and `route_id`.
  patterns,

  /// The stops of patterns (by pattern id), with `pattern_id`.
  patternStops,

  /// Timetable trips with `pattern_id`.
  trips,

  /// Stops: id and name.
  stops,

  /// Operators with their links.
  operators,

  /// Service calendars with their exceptions, of operators (by operator
  /// id).
  calendars,

  /// Published posts.
  posts,
}

/// One row of `public.app_version_policy`. Either build may be missing
/// (null in the table).
class VersionPolicy {
  const VersionPolicy({this.minBuild, this.latestBuild});

  /// Below it the app cannot be used: the update screen.
  final int? minBuild;

  /// Below it a newer version is in the store: the home screen says so.
  final int? latestBuild;
}
