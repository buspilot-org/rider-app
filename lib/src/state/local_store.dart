import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';
import 'state_cache.dart';

export 'state_cache.dart' show CachedState, CacheFile, MemoryCacheFile;

/// Small on-device store: settings and the last known state for offline use.
/// Nothing here leaves the phone.
class LocalStore {
  LocalStore(this._prefs, [CacheFile? cacheFile]) : _cache = StateCache(cacheFile ?? MemoryCacheFile());

  final SharedPreferencesWithCache _prefs;

  /// The last catalog and trips, in their own file (rider-app#142).
  final StateCache _cache;

  static const _language = 'language';
  static const _theme = 'theme';
  static const _onboarded = 'onboarded';
  static const _newsReadAt = 'news_read_at';
  static const _stopMapView = 'stop_map_view';
  // Where builds before rider-app#142 kept the cache: read once, moved to
  // the cache file and removed.
  static const _catalog = 'cache.catalog';
  static const _instances = 'cache.instances';
  static const _fetchedAt = 'cache.fetched_at';
  static const _deviceTouchedAt = 'device_touched_at';
  static const _deviceTouchedUser = 'device_touched_user';
  static const _deviceTouchedLanguage = 'device_touched_language';
  static const _pushTokenSent = 'push_token_sent';
  static const _pushOptedIn = 'push_opted_in';
  static const _followQueue = 'follow_queue';
  static const _followRefusal = 'follow_refusal';
  static const _hiddenCategories = 'hidden_post_categories';
  static const _routeMapHidden = 'route_map_hidden';
  static const _installReferrerRead = 'install_referrer_read';
  static const _timetableNoteSeen = 'timetable_note_seen';
  static const _betaNoteClosed = 'beta_note_closed';
  static const _estimateLabelRoutes = 'estimate_label_routes';
  static const _updateNoticeClosedAt = 'update_notice_closed_at';
  static const _updateNoticeClosedBuild = 'update_notice_closed_build';

  static const keys = {
    _language,
    _theme,
    _onboarded,
    _newsReadAt,
    _stopMapView,
    _catalog,
    _instances,
    _fetchedAt,
    _deviceTouchedAt,
    _deviceTouchedUser,
    _deviceTouchedLanguage,
    _pushTokenSent,
    _pushOptedIn,
    _followQueue,
    _followRefusal,
    _hiddenCategories,
    _routeMapHidden,
    _installReferrerRead,
    _timetableNoteSeen,
    _betaNoteClosed,
    _estimateLabelRoutes,
    _updateNoticeClosedAt,
    _updateNoticeClosedBuild,
  };

  /// Opens the settings and reads the cache file ([cacheFile]: the app's
  /// support folder).
  static Future<LocalStore> open({CacheFile? cacheFile}) async {
    final store = LocalStore(
      await SharedPreferencesWithCache.create(cacheOptions: const SharedPreferencesWithCacheOptions(allowList: keys)),
      cacheFile ?? FileCacheFile(),
    );
    await store._cache.load();
    await store._moveOldCache();
    return store;
  }

  /// A cache from an older build in SharedPreferences: taken if the file
  /// has none (written with the next write), and removed in any case.
  Future<void> _moveOldCache() async {
    final c = _prefs.getString(_catalog);
    final i = _prefs.getString(_instances);
    final at = _time(_fetchedAt);
    if (c == null && i == null && at == null) return;
    if (_cache.state == null && c != null && i != null && at != null) {
      try {
        _cache.adopt((
          catalog: (jsonDecode(c) as Map).cast<String, dynamic>(),
          instances: [for (final e in jsonDecode(i) as List) (e as Map).cast<String, dynamic>()],
          fetchedAt: at,
        ));
        // In the file before the keys go: an offline start may be killed
        // before any other write.
        await _cache.flush();
      } catch (_) {
        // Unreadable or of another shape: dropped.
      }
    }
    await _prefs.remove(_catalog);
    await _prefs.remove(_instances);
    await _prefs.remove(_fetchedAt);
  }

  /// "ja", "en", or null to follow the phone.
  String? get language => _prefs.getString(_language);
  Future<void> setLanguage(String? value) => value == null
      ? _prefs.remove(_language)
      : _prefs.setString(_language, value);

  /// "light", "dark", or null to follow the phone (Auto).
  String? get theme => _prefs.getString(_theme);
  Future<void> setTheme(String? value) => value == null
      ? _prefs.remove(_theme)
      : _prefs.setString(_theme, value);

  /// The language was chosen on first start.
  bool get onboarded => _prefs.getBool(_onboarded) ?? false;
  Future<void> setOnboarded() => _prefs.setBool(_onboarded, true);

  /// The rider folded the route map away (remembered on this device).
  bool get routeMapHidden => _prefs.getBool(_routeMapHidden) ?? false;
  Future<void> setRouteMapHidden(bool value) => _prefs.setBool(_routeMapHidden, value);

  /// The Play install referrer was read (once, on the first start: Play
  /// keeps it for 90 days, and it must not reopen that stop every time).
  bool get installReferrerRead => _prefs.getBool(_installReferrerRead) ?? false;
  Future<void> setInstallReferrerRead() => _prefs.setBool(_installReferrerRead, true);

  /// Changes to follows that wait for signal (JSON), or null.
  String? get followQueue => _prefs.getString(_followQueue);
  Future<void> setFollowQueue(String? value) =>
      value == null ? _prefs.remove(_followQueue) : _prefs.setString(_followQueue, value);

  /// Why a change to a follow was refused, until the rider has read it.
  String? get followRefusal => _prefs.getString(_followRefusal);
  Future<void> setFollowRefusal(String? value) =>
      value == null ? _prefs.remove(_followRefusal) : _prefs.setString(_followRefusal, value);

  /// The note on what 時刻表 means was shown by itself once (rider-app#79,
  /// D5); afterwards only a tap on the badge opens it.
  bool get timetableNoteSeen => _prefs.getBool(_timetableNoteSeen) ?? false;
  Future<void> setTimetableNoteSeen() => _prefs.setBool(_timetableNoteSeen, true);

  /// The rider closed the public beta note on the home screen
  /// (rider-app#254).
  bool get betaNoteClosed => _prefs.getBool(_betaNoteClosed) ?? false;
  Future<void> setBetaNoteClosed() => _prefs.setBool(_betaNoteClosed, true);

  /// Routes whose map already showed the label 「時刻表での位置（目安）」
  /// under the estimated bus (rider-app#80): it is shown the first time per
  /// route only.
  bool estimateLabelSeen(String routeId) =>
      (_prefs.getStringList(_estimateLabelRoutes) ?? const <String>[]).contains(routeId);
  Future<void> setEstimateLabelSeen(String routeId) async {
    final seen = _prefs.getStringList(_estimateLabelRoutes) ?? const <String>[];
    if (seen.contains(routeId)) return;
    await _prefs.setStringList(_estimateLabelRoutes, [...seen, routeId]);
  }

  /// The user agreed to push notifications in the app's explanation.
  bool get pushOptedIn => _prefs.getBool(_pushOptedIn) ?? false;
  Future<void> setPushOptedIn() => _prefs.setBool(_pushOptedIn, true);

  /// Post categories hidden in the news list (on the phone only).
  Set<PostCategory> get hiddenCategories => {
    for (final name in _prefs.getStringList(_hiddenCategories) ?? const <String>[])
      for (final c in PostCategory.values)
        if (c.name == name) c,
  };
  Future<void> setHiddenCategories(Set<PostCategory> value) =>
      _prefs.setStringList(_hiddenCategories, [for (final c in value) c.name]..sort());

  DateTime? get newsReadAt => _time(_newsReadAt);
  Future<void> setNewsReadAt(DateTime t) =>
      _prefs.setString(_newsReadAt, t.toUtc().toIso8601String());

  /// Where the rider last moved the stop map (rider-app#74), as
  /// `encodeView` writes it; never their position.
  String? get stopMapView => _prefs.getString(_stopMapView);
  Future<void> setStopMapView(String v) => _prefs.setString(_stopMapView, v);

  DateTime? get deviceTouchedAt => _time(_deviceTouchedAt);
  Future<void> setDeviceTouchedAt(DateTime t) =>
      _prefs.setString(_deviceTouchedAt, t.toUtc().toIso8601String());

  /// The user and language of the last device update (rider-app#146): a
  /// new session or language updates the row before the 12 hours.
  ({String? user, String? language}) get deviceTouched =>
      (user: _prefs.getString(_deviceTouchedUser), language: _prefs.getString(_deviceTouchedLanguage));
  Future<void> setDeviceTouched({required DateTime at, required String? user, required String language}) async {
    await setDeviceTouchedAt(at);
    await (user == null ? _prefs.remove(_deviceTouchedUser) : _prefs.setString(_deviceTouchedUser, user));
    await _prefs.setString(_deviceTouchedLanguage, language);
  }

  /// The push token last stored on the server (rider-app#146): the same
  /// token is not sent again.
  String? get pushTokenSent => _prefs.getString(_pushTokenSent);
  Future<void> setPushTokenSent(String? token) =>
      token == null ? _prefs.remove(_pushTokenSent) : _prefs.setString(_pushTokenSent, token);

  /// The "new version" notice on the home screen was closed (rider-app#120):
  /// when, and the newest build in the store at the time.
  ({DateTime at, int build})? get updateNoticeClosed {
    final at = _time(_updateNoticeClosedAt);
    final build = _prefs.getInt(_updateNoticeClosedBuild);
    return at == null || build == null ? null : (at: at, build: build);
  }

  Future<void> setUpdateNoticeClosed(DateTime at, int build) async {
    await _prefs.setString(_updateNoticeClosedAt, at.toUtc().toIso8601String());
    await _prefs.setInt(_updateNoticeClosedBuild, build);
  }

  DateTime? _time(String key) {
    final v = _prefs.getString(key);
    return v == null ? null : DateTime.tryParse(v);
  }

  /// The last catalog and trip instances, with when they were fetched.
  CachedState? readCache() => _cache.state;

  bool get hasCache => _cache.state != null;

  /// Keeps the new state; it reaches the file at most every few minutes,
  /// and only when it changed ([StateCache]). [now]: the app's clock
  /// (default [at]).
  /// [force]: written now (the first `me` hashes, which let the next start
  /// catch up without reading the whole catalog).
  /// [live]: a bus is on its way; written more often.
  Future<void> writeCache(
    Json catalog,
    List<Json> instances,
    DateTime at, {
    DateTime? now,
    bool force = false,
    bool live = false,
  }) => _cache.put(catalog, instances, at, now ?? at, force: force, live: live);

  /// Writes a state not written yet (the app goes to the background).
  Future<void> flushCache() => _cache.flush();

  /// Forgets everything (delete my data), except that the install referrer
  /// was read: the app must not open the stop it was installed for again.
  Future<void> clear() async {
    final referrerRead = installReferrerRead;
    await _cache.clear();
    await _prefs.clear();
    if (referrerRead) await setInstallReferrerRead();
  }
}
