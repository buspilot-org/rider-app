import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';

/// Small on-device store: settings and the last known state for offline use.
/// Nothing here leaves the phone.
class LocalStore {
  LocalStore(this._prefs);

  final SharedPreferencesWithCache _prefs;

  static const _language = 'language';
  static const _theme = 'theme';
  static const _onboarded = 'onboarded';
  static const _newsReadAt = 'news_read_at';
  static const _catalog = 'cache.catalog';
  static const _instances = 'cache.instances';
  static const _fetchedAt = 'cache.fetched_at';
  static const _deviceTouchedAt = 'device_touched_at';
  static const _deviceTouchedUser = 'device_touched_user';
  static const _deviceTouchedLanguage = 'device_touched_language';
  static const _pushTokenSent = 'push_token_sent';
  static const _pushOptedIn = 'push_opted_in';
  static const _hiddenCategories = 'hidden_post_categories';
  static const _routeMapHidden = 'route_map_hidden';
  static const _installReferrerRead = 'install_referrer_read';
  static const _timetableNoteSeen = 'timetable_note_seen';
  static const _estimateLabelRoutes = 'estimate_label_routes';
  static const _updateNoticeClosedAt = 'update_notice_closed_at';
  static const _updateNoticeClosedBuild = 'update_notice_closed_build';

  static const keys = {
    _language,
    _theme,
    _onboarded,
    _newsReadAt,
    _catalog,
    _instances,
    _fetchedAt,
    _deviceTouchedAt,
    _deviceTouchedUser,
    _deviceTouchedLanguage,
    _pushTokenSent,
    _pushOptedIn,
    _hiddenCategories,
    _routeMapHidden,
    _installReferrerRead,
    _timetableNoteSeen,
    _estimateLabelRoutes,
    _updateNoticeClosedAt,
    _updateNoticeClosedBuild,
  };

  static Future<LocalStore> open() async => LocalStore(
    await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(allowList: keys),
    ),
  );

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

  /// The note on what 時刻表 means was shown by itself once (rider-app#79,
  /// D5); afterwards only a tap on the badge opens it.
  bool get timetableNoteSeen => _prefs.getBool(_timetableNoteSeen) ?? false;
  Future<void> setTimetableNoteSeen() => _prefs.setBool(_timetableNoteSeen, true);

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
  ({Json catalog, List<Json> instances, DateTime fetchedAt})? readCache() {
    final c = _prefs.getString(_catalog);
    final i = _prefs.getString(_instances);
    final at = _time(_fetchedAt);
    if (c == null || i == null || at == null) return null;
    try {
      return (
        catalog: (jsonDecode(c) as Map).cast<String, dynamic>(),
        instances: [
          for (final e in jsonDecode(i) as List) (e as Map).cast<String, dynamic>(),
        ],
        fetchedAt: at,
      );
    } on FormatException {
      return null;
    }
  }

  Future<void> writeCache(Json catalog, List<Json> instances, DateTime at) async {
    await _prefs.setString(_catalog, jsonEncode(catalog));
    await _prefs.setString(_instances, jsonEncode(instances));
    await _prefs.setString(_fetchedAt, at.toUtc().toIso8601String());
  }

  /// Forgets everything (delete my data), except that the install referrer
  /// was read: the app must not open the stop it was installed for again.
  Future<void> clear() async {
    final referrerRead = installReferrerRead;
    await _prefs.clear();
    if (referrerRead) await setInstallReferrerRead();
  }
}
