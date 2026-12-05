import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../area/area_catalog.dart';
import '../area/area_nearby.dart';
import '../area/area_service.dart';
import '../config.dart';
import '../data/api.dart';
import '../data/arrivals.dart';
import '../data/ewkb.dart' show LngLat;
import '../data/live_api.dart';
import '../data/models.dart';
import '../data/public_link.dart';
import '../l10n/app_localizations.dart';
import '../platform/install_referrer.dart';
import '../push/push_alert.dart';
import '../push/push_service.dart';
import 'live_feed.dart';
import 'local_store.dart';

/// Languages the app is translated into: Japanese and English for the first
/// release. The ARB setup stays, so more languages can come back later.
const supportedLanguages = ['ja', 'en'];

/// [updateRequired]: this build cannot sign in any more (rider-app#97);
/// only a newer version of the app can.
enum StartupState { loading, chooseLanguage, ready, offlineNoData, updateRequired }

/// App-wide state. State management is plain [ChangeNotifier] provided through
/// [AppScope]: the app has one shared state (the device's catalog and live
/// trips) and a handful of screens, so no framework is needed.
class AppState extends ChangeNotifier {
  AppState({
    required this.api,
    required this.store,
    this.push = const NoPushService(),
    LiveSource? live,
    this.engine,
    DateTime Function()? clock,
    String Function()? phoneLanguage,
    this.platform = 'android',
    this.mapStyleUrl = AppConfig.mapStyleUrl,
    this.mapStyleUrlDark = AppConfig.mapStyleUrlDark,
    this.installReferrer = const NoInstallReferrer(),
    Areas? areas,
    this.position = const NoPositionSource(),
    this.captchaSiteKey = '',
    this.buildNumber,
  }) : live = live ?? api,
       areas = areas ?? Areas.disabled(),
       clock = clock ?? DateTime.now,
       _phoneLanguage = phoneLanguage ?? _systemLanguage {
    this.areas.addListener(notifyListeners);
    this.areas.addListener(_onAreas);
    // Every anonymous sign-in (start, or a join that finds the session gone)
    // asks here for its captcha token (server#10).
    if (captchaSiteKey.isNotEmpty) api.captchaToken = _captchaToken;
  }

  final BuspilotApi api;

  /// Turnstile site key ([AppConfig.turnstileSiteKey]); empty: the project
  /// needs no captcha, and the app signs in without one.
  final String captchaSiteKey;

  /// This build's number (the `+N` in pubspec.yaml), compared with the
  /// server's minimum (server#149). Null, or a null answer: no check.
  final Future<int?> Function()? buildNumber;

  /// Open timetables of whole areas (server#95), searched on the phone.
  final Areas areas;

  /// The phone's position for "stops near you", asked only on a tap; it
  /// never leaves the phone.
  final PositionSource position;

  /// Trip instances, stop events and bus positions from Supabase: which
  /// trips exist, and the live state when the engine is not reachable.
  final LiveSource live;

  /// The engine's Live API (null: not configured). Its live state is laid
  /// over the trips from [live] on every refresh, and streamed while a route
  /// or trip screen is open.
  final EngineLive? engine;
  final LocalStore store;
  final PushService push;
  final DateTime Function() clock;
  final String Function() _phoneLanguage;

  /// "ios" or "android" (device.platform).
  final String platform;

  /// Android: the Play install referrer (the stop or route the app was
  /// installed from).
  final InstallReferrer installReferrer;

  /// On the very first start only: the public link the app was installed
  /// from (the website's Play button carries it), read once.
  Future<Uri?> installLink() async {
    if (store.onboarded || store.installReferrerRead) return null;
    final String? referrer;
    try {
      referrer = await installReferrer.read();
    } catch (e) {
      // Play did not answer (yet): try again on the next start.
      debugPrint('Install referrer not read: $e');
      return null;
    }
    // Play answered (with or without a referrer): never again.
    await store.setInstallReferrerRead();
    return publicLinkFromReferrer(referrer)?.uri;
  }

  /// MapLibre style, with `{lang}` for the map language; empty: no maps in
  /// this build. See [AppConfig.mapStyleUrl].
  final String mapStyleUrl;

  /// Dark MapLibre style for the dark theme (`{lang}` as in [mapStyleUrl]);
  /// empty: [mapStyleUrl] in both.
  final String mapStyleUrlDark;

  /// Whether maps are dark in a theme of [brightness].
  bool mapIsDark(Brightness brightness) =>
      brightness == Brightness.dark && mapStyleUrl.isNotEmpty && mapStyleUrlDark.isNotEmpty;

  /// The map style for a theme of [brightness] and the app's [language]:
  /// Japanese map labels for `ja`, English for everything else.
  String mapStyleFor(Brightness brightness, String language) =>
      (mapIsDark(brightness) ? mapStyleUrlDark : mapStyleUrl).replaceAll('{lang}', language == 'ja' ? 'ja' : 'en');

  StartupState startup = StartupState.loading;
  Catalog catalog = Catalog.empty();
  List<TripInstance> instances = const [];

  /// When [catalog] and [instances] were fetched from the server.
  DateTime? fetchedAt;

  /// When a Live API stream last delivered data (newer than [fetchedAt]
  /// while a route screen is open).
  DateTime? liveAt;

  /// When the data on screen is from: the latest refresh or stream update.
  DateTime? get updatedAt {
    final f = fetchedAt, l = liveAt;
    if (f == null || l == null) return f ?? l;
    return l.isAfter(f) ? l : f;
  }

  /// The last refresh failed for lack of network; data is from the cache.
  bool offline = false;

  /// The last refresh failed on the server side; data is from the cache.
  bool serverError = false;

  /// Supabase Auth wants a captcha token this build cannot send (it has no
  /// site key), or the build is older than the server's minimum: the app
  /// says to update it instead of showing a server error (rider-app#97).
  /// Stays until the app is restarted.
  bool get updateRequired => startup == StartupState.updateRequired;

  /// How long the start waits for the minimum build before it signs in.
  /// The read runs while the splash shows; when it is slower, the start
  /// goes on and a late answer still counts.
  static const minBuildWait = Duration(milliseconds: 1500);

  /// The app checks the minimum build again when it comes back to the
  /// foreground, at most this often.
  static const minBuildRecheck = Duration(hours: 6);

  /// The server's minimum build is above this build's.
  bool _buildTooOld = false;

  /// The server answered (with a row or without one): a sign-in after a
  /// failed read (offline at start, then Retry) reads again first.
  bool _minBuildAnswered = false;
  DateTime? _minBuildCheckedAt;
  Future<void>? _minBuildCheck;
  bool _minBuildReading = false;

  /// This build and the newest one in the store, from the last answer of
  /// the server (rider-app#120); null until one came.
  int? _build;
  int? _latestBuild;

  /// After the rider closes the "new version" notice, it stays away this
  /// long, unless an even newer build comes out.
  static const updateNoticePause = Duration(days: 3);

  /// A newer version is in the store: the home screen offers it, unless
  /// the rider closed the notice for this build less than
  /// [updateNoticePause] ago. Never on a failed first read; a failed later
  /// read keeps the last answer. Never with the update screen (below the
  /// minimum).
  bool get updateAvailable {
    if (!newerBuildInStore) return false;
    final latest = _latestBuild!;
    final closed = store.updateNoticeClosed;
    if (closed == null || latest > closed.build) return true;
    // Closed "in the future" (the phone's clock was ahead): over.
    final now = clock();
    return now.isBefore(closed.at) || now.difference(closed.at) >= updateNoticePause;
  }

  /// A newer version is in the store, whether or not the rider closed the
  /// notice: a dot on "What's new" in settings and on the settings button
  /// (rider-app#121). Never with the update screen.
  bool get newerBuildInStore {
    final build = _build;
    final latest = _latestBuild;
    return build != null && latest != null && build < latest && !_buildTooOld;
  }

  /// The rider closed the "new version" notice.
  Future<void> closeUpdateNotice() async {
    final latest = _latestBuild;
    if (latest == null) return;
    await store.setUpdateNoticeClosed(clock(), latest);
    notifyListeners();
  }

  /// Reads the server's minimum and newest build for this app and platform;
  /// below the minimum, the update screen; below the newest, a notice on
  /// the home screen. A failed read (offline, server error, no row, no
  /// table) never blocks and shows nothing new.
  Future<void> _checkMinBuild() {
    final readBuild = buildNumber;
    if (readBuild == null || _buildTooOld) return Future.value();
    _minBuildCheckedAt = clock();
    _minBuildReading = true;
    return _minBuildCheck = () async {
      try {
        final build = await readBuild();
        if (build == null) return;
        final policy = await api.fetchVersionPolicy(platform: platform);
        _minBuildAnswered = true;
        final before = (updateAvailable, newerBuildInStore);
        _build = build;
        _latestBuild = policy?.latestBuild;
        final minBuild = policy?.minBuild;
        if (minBuild == null || build >= minBuild) {
          if ((updateAvailable, newerBuildInStore) != before) notifyListeners();
          return;
        }
        _buildTooOld = true;
        _requireUpdate('build $build is below the minimum $minBuild');
        // A sign-in waiting for its captcha gives up: nothing on top of the
        // update screen.
        captchaFailed();
        notifyListeners();
      } catch (e) {
        if (e is! OfflineException) debugPrint('Minimum build not read: $e');
      } finally {
        _minBuildReading = false;
      }
    }();
  }

  /// Back in the foreground: checks the minimum build again, at most every
  /// [minBuildRecheck].
  void _recheckMinBuild() {
    final last = _minBuildCheckedAt;
    if (last == null || clock().difference(last) < minBuildRecheck) return;
    unawaited(_checkMinBuild());
  }

  void _requireUpdate(Object e) {
    debugPrint('This build needs an update: $e');
    startup = StartupState.updateRequired;
  }

  bool refreshing = false;
  StreamSubscription<String>? _tokenSub;

  static String _systemLanguage() =>
      WidgetsBinding.instance.platformDispatcher.locale.languageCode;

  /// The chosen language, or null to follow the phone. A stored language
  /// that is no longer offered (a device may have chosen German, which is
  /// gone) counts as none, everywhere: MaterialApp, settings, language
  /// screen and the language sent to the engine.
  String? get chosenLanguage {
    final chosen = store.language;
    return chosen != null && supportedLanguages.contains(chosen) ? chosen : null;
  }

  /// The language in use: the chosen one, else the phone's if supported,
  /// else English.
  String get language {
    final chosen = chosenLanguage;
    if (chosen != null) return chosen;
    final phone = _phoneLanguage();
    return supportedLanguages.contains(phone) ? phone : 'en';
  }

  /// Auto (follow the phone), light or dark; remembered on this phone only.
  /// Anything else stored counts as Auto.
  ThemeMode get themeMode => switch (store.theme) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  Future<void> setThemeMode(ThemeMode mode) async {
    await store.setTheme(switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => null,
    });
    notifyListeners();
  }

  Future<void> setLanguage(String? value) async {
    await store.setLanguage(value);
    notifyListeners();
    unawaited(_createChannels());
    // The engine writes notification texts in device.language.
    if (startup == StartupState.ready) unawaited(_touchDevice(force: true));
  }

  /// Android notification channels, named in the app's language. Only once
  /// the user opted in to push: before that nothing is sent to this phone.
  Future<void> _createChannels() async {
    if (!push.available || !store.pushOptedIn) return;
    final l = lookupAppLocalizations(Locale(language));
    await push.createChannels({
      arrivalAlertsChannel: l.channelArrivalAlerts,
      tripChangesChannel: l.channelTripChanges,
      newsChannel: l.channelNews,
    });
  }

  Future<void> start() async {
    // Before the language screen too: an old build learns it first thing.
    unawaited(_checkMinBuild());
    final cached = store.readCache();
    if (cached != null) {
      catalog = Catalog(cached.catalog);
      instances = cached.instances.map(TripInstance.new).toList();
      fetchedAt = cached.fetchedAt;
    }
    if (!store.onboarded) {
      startup = StartupState.chooseLanguage;
      notifyListeners();
      return;
    }
    unawaited(_createChannels());
    await _connect(hasCache: cached != null);
  }

  /// First start: the language is chosen.
  Future<void> finishOnboarding(String? languageCode) async {
    await store.setLanguage(languageCode);
    await store.setOnboarded();
    unawaited(_createChannels());
    startup = StartupState.loading;
    notifyListeners();
    await _connect(hasCache: false);
  }

  Future<void> _connect({required bool hasCache}) async {
    // Public files, independent of the device: they load from the phone's
    // copy even when the server is not reachable.
    unawaited(areas.start());
    // Too old a build should not sign in (and solve a captcha) for nothing.
    if (!_minBuildAnswered && !_minBuildReading) unawaited(_checkMinBuild());
    await _minBuildCheck?.timeout(minBuildWait, onTimeout: () {});
    if (_buildTooOld) {
      startup = StartupState.updateRequired;
      notifyListeners();
      return;
    }
    try {
      await api.ensureSignedIn();
      await _touchDevice(force: true);
      await refresh();
      // Nothing loaded and nothing cached: say so rather than showing an
      // empty home.
      startup = fetchedAt == null ? StartupState.offlineNoData : StartupState.ready;
      if (startup == StartupState.ready && store.pushOptedIn && !_buildTooOld) _listenForPushTokens();
    } on UpdateRequiredException catch (e) {
      // Not the cache either: without a session nothing refreshes.
      _requireUpdate(e);
    } catch (e) {
      // Offline, or the server refused (5xx, auth): show the cache if there
      // is one, else a retry screen.
      if (e is! OfflineException) debugPrint('Start failed: $e');
      offline = e is OfflineException;
      serverError = !offline;
      startup = hasCache ? StartupState.ready : StartupState.offlineNoData;
    }
    // The minimum build arrived while signing in.
    if (_buildTooOld) startup = StartupState.updateRequired;
    notifyListeners();
  }

  Completer<String?>? _captcha;

  /// Whether a sign-in waits for a captcha token: the app shows the captcha
  /// over everything ([captchaAttempt] keys it, so each request gets a new
  /// page and a new token).
  bool get captchaPending => _captcha != null;
  int captchaAttempt = 0;

  /// A captcha token for the next anonymous sign-in; null when none can be
  /// had (offline, blocked).
  Future<String?> _captchaToken() async {
    final previous = _captcha;
    if (previous != null && !previous.isCompleted) previous.complete(null);
    final c = _captcha = Completer<String?>();
    captchaAttempt++;
    notifyListeners();
    try {
      return await c.future;
    } finally {
      if (identical(_captcha, c)) {
        _captcha = null;
        notifyListeners();
      }
    }
  }

  /// The captcha's token (from the captcha view).
  void captchaSolved(String token) {
    final c = _captcha;
    if (c != null && !c.isCompleted) c.complete(token);
  }

  /// The captcha could not get a token (from the captcha view).
  void captchaFailed() {
    final c = _captcha;
    if (c != null && !c.isCompleted) c.complete(null);
  }

  /// Retry after starting without network.
  Future<void> retry() async {
    startup = StartupState.loading;
    notifyListeners();
    await _connect(hasCache: store.readCache() != null);
  }

  /// Keeps `device.last_seen_at` fresh: on every start and at most twice a
  /// day while the app is used.
  Future<void> _touchDevice({bool force = false}) async {
    final last = store.deviceTouchedAt;
    final now = clock();
    if (!force && last != null && now.difference(last) < const Duration(hours: 12)) {
      return;
    }
    try {
      final hasToken = await api.touchDevice(platform: platform, language: language);
      await store.setDeviceTouchedAt(now);
      // The engine clears a token FCM rejected: register again. (On start
      // the app registers anyway once the catalog is loaded.)
      if (!hasToken && _tokenSub != null) unawaited(_registerPushToken());
    } catch (e) {
      // Next time.
      if (e is! OfflineException) debugPrint('Device update failed: $e');
    }
  }

  /// Registers for push. Only after the user opted in (the explanation
  /// before the permission prompt), whatever the OS permission says: on
  /// Android 12 and older notifications are allowed by default.
  void _listenForPushTokens() {
    if (!store.pushOptedIn) return;
    _tokenSub ??= push.tokenRefresh.listen((t) async {
      try {
        await api.setPushToken(t);
      } catch (e) {
        // Registered again on the next start.
        debugPrint('Push token not stored: $e');
      }
    });
    unawaited(_registerPushToken());
  }

  /// Registers with FCM and stores the current token.
  Future<void> _registerPushToken() async {
    final token = await push.token();
    if (token == null) return;
    try {
      await api.setPushToken(token);
    } catch (e) {
      // Registered again on the next start.
      debugPrint('Push token not stored: $e');
    }
  }

  /// The app came back to the foreground.
  Future<void> resumed() async {
    _recheckMinBuild();
    if (!isReady) return;
    for (final f in _feeds.values) {
      f.feed.start();
    }
    unawaited(areas.sync());
    await _touchDevice();
    await refresh();
  }

  bool get _inBackground => WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused;

  /// The app went to the background: no open streams.
  void paused() {
    for (final f in _feeds.values) {
      f.feed.pause();
    }
  }

  final Map<LiveTarget, ({LiveFeed feed, int users})> _feeds = {};

  /// Streams [target] from the engine while the returned watch is open
  /// (a route or trip screen). Nothing without an engine.
  LiveWatch watch(LiveTarget target) {
    final engine = this.engine;
    if (engine == null) return LiveWatch._(() {});
    final entry = _feeds[target];
    if (entry != null) {
      _feeds[target] = (feed: entry.feed, users: entry.users + 1);
      if (!_inBackground) entry.feed.start();
    } else {
      late final LiveFeed feed;
      feed = LiveFeed(
        engine: engine,
        target: target,
        onData: applyLive,
        onGone: (_) {
          // Not visible any more, or the trip is over: no stream until a
          // screen opens it again (after a refresh shows it again).
          if (identical(_feeds[target]?.feed, feed)) _feeds.remove(target);
          unawaited(refresh());
        },
      );
      _feeds[target] = (feed: feed, users: 1);
      if (!_inBackground) feed.start();
    }
    var open = true;
    return LiveWatch._(() {
      if (!open) return;
      open = false;
      final e = _feeds[target];
      if (e == null) return;
      if (e.users <= 1) {
        e.feed.stop();
        _feeds.remove(target);
      } else {
        _feeds[target] = (feed: e.feed, users: e.users - 1);
      }
    });
  }

  /// The latest trip views from streams, so a refresh that read the engine
  /// earlier (or could not reach it) does not roll them back.
  final Map<String, ({Json view, DateTime at})> _streamViews = {};

  /// Stream views at most this old stand in for a failed engine request.
  static const _streamViewMaxAge = Duration(minutes: 2);

  /// Trip ids a stream reported that the app does not know yet (a trip
  /// just started), already asked for with a refresh.
  final Set<String> _unknownTrips = {};

  /// Lays trip views from a stream over the known trips. An unknown trip
  /// (just created) loads with one refresh.
  @visibleForTesting
  void applyLive(List<Json> views) {
    // Not before start or after "delete my data".
    if (views.isEmpty || !isReady) return;
    final now = clock();
    final byId = {for (final v in views) if (v['id'] is String) v['id'] as String: v};
    for (final e in byId.entries) {
      _streamViews[e.key] = (view: e.value, at: now);
    }
    final known = {for (final i in instances) i.id};
    final unknown = byId.keys.where((id) => !known.contains(id) && _unknownTrips.add(id)).toList();
    instances = [
      for (final i in instances)
        if (byId[i.id] case final v?) TripInstance(overlayLiveTrip(i.json, v, receivedAt: now)) else i,
    ];
    liveAt = now;
    notifyListeners();
    if (unknown.isNotEmpty) unawaited(refresh());
  }

  Future<void>? _inflight;
  bool _again = false;

  /// Reloads the catalog and today's trips. Keeps the old data when that
  /// fails. A call during a running refresh runs once more afterwards (so a
  /// change just made is never missed) and completes with it.
  Future<void> refresh() {
    // Signed out after "delete my data", before the language screen; or
    // too old to sign in: nothing to refresh until the app is updated.
    if (_erased || updateRequired) return Future.value();
    if (_inflight != null) {
      _again = true;
      return _inflight!;
    }
    return _inflight = () async {
      try {
        do {
          _again = false;
          await _refreshOnce();
        } while (_again);
      } finally {
        _inflight = null;
      }
    }();
  }

  /// Bumped by [eraseMyData]: a refresh that started before must not write
  /// the deleted device's data back.
  int _generation = 0;

  Future<void> _refreshOnce() async {
    final generation = _generation;
    refreshing = true;
    notifyListeners();
    try {
      // Imported timetables from the area files, by ref (rider-app#127).
      // The stored area files first (a moment at a cold start), so that a
      // catalog without the imported routes is never shown or cached.
      if (!areas.isStoredLoaded) await areas.stored.timeout(const Duration(seconds: 5), onTimeout: () {});
      final raw = await api.fetchCatalog();
      final areasKey = _areasKey();
      final catalogJson = visibleCatalog(withAreaTimetables(raw, areas.refIndex));
      catalogJson.addAll(await _serviceDays(catalogJson));
      final next = Catalog(catalogJson);
      final days = {for (final op in next.operators) serviceDay(locationOf(op), clock())};
      final dates = [for (final d in days) formatDate(d)];
      final results = await Future.wait([
        // Yesterday's too: its trips after midnight (times past 24:00) are
        // still on.
        // Imported routes have no trips on the server, only timetables.
        live.fetchTripInstances(
          routeIds: [
            for (final r in next.routes)
              if (!isImportedId(r.id)) r.id,
          ],
          serviceDates: {...dates, for (final d in days) formatDate(previousDay(d))}.toList(),
        ),
        live.fetchLiveTrips(
          operatorIds: [
            for (final o in next.operators)
              if (!isImportedId(o.id)) o.id,
          ],
          serviceDates: dates,
        ),
      ]);
      final routeIds = {for (final r in next.routes) r.id};
      final members = next.memberOperatorIds;
      final seen = <String>{};
      final yesterdays = {for (final d in days) formatDate(previousDay(d))}.difference(dates.toSet());
      final instanceJson = [
        // Yesterday's: only trips of a pattern (after midnight on a stop's
        // list); not live trips with their own stops, which come with
        // their visibility from fetchLiveTrips.
        for (final t in results[0])
          if (t['pattern_id'] != null || !yesterdays.contains(t['service_date'])) t,
        // Live trips of joined operators, and of the device's (followed
        // public) routes; not every live trip a public route has.
        for (final t in results[1])
          if (members.contains(t['operator_id']) || routeIds.contains(t['route_id'])) t,
      ].where((t) => seen.add(t['id'] as String)).toList();
      final withLive = await _withEngine(next, instanceJson);
      if (generation != _generation) return;
      catalog = next;
      _areasBuilt = areasKey;
      instances = withLive.map(TripInstance.new).toList();
      fetchedAt = clock();
      offline = false;
      serverError = false;
      await store.writeCache(catalogJson, withLive, fetchedAt!);
    } on OfflineException {
      offline = true;
      serverError = false;
    } catch (e) {
      debugPrint('Refresh failed: $e');
      serverError = true;
      offline = false;
    } finally {
      refreshing = false;
      notifyListeners();
    }
  }

  /// [rows] (trip instances from Supabase) with the engine's live state:
  /// one request per route (`ETag`, so mostly `304`) and one per live trip
  /// without a route pattern that is not over. A route or trip the engine
  /// does not answer for keeps the Supabase data (fallback).
  Future<List<Json>> _withEngine(Catalog next, List<Json> rows) async {
    final engine = this.engine;
    if (engine == null) return rows;
    final started = clock();
    final views = <String, Json>{};
    Future<void> ask(Future<void> Function() body) async {
      try {
        await body();
      } on EngineUnavailable catch (e) {
        debugPrint('Live API: $e');
      } catch (e) {
        debugPrint('Live API failed: $e');
      }
    }

    final routeIds = {for (final r in next.routes) r.id};
    await Future.wait([
      // Imported routes have no buses (timetables only).
      for (final r in next.routes)
        if (!isImportedId(r.id))
          ask(() async {
            for (final t in (await engine.route(r.id))?.trips ?? const <Json>[]) {
              if (t['id'] is String) views[t['id'] as String] = t;
            }
          }),
      // Live trips the route requests do not cover: without a pattern, or
      // on a route the device reaches only through the trip's audience.
      for (final t in rows)
        if (t['kind'] == 'live' &&
            (t['pattern_id'] == null || !routeIds.contains(t['route_id'])) &&
            t['status'] != 'completed' &&
            t['status'] != 'cancelled')
          ask(() async {
            final v = await engine.trip(t['id'] as String);
            if (v != null) views[t['id'] as String] = v;
          }),
    ]);
    final now = clock();
    return [
      for (final r in rows) _overlay(r, views[r['id']], started: started, now: now),
    ];
  }

  /// [row] with the newest live state: a stream view received after the
  /// refresh asked the engine, else the refresh's own [view], else a recent
  /// stream view (the request failed while the stream works), else none.
  Json _overlay(Json row, Json? view, {required DateTime started, required DateTime now}) {
    final streamed = _streamViews[row['id']];
    if (streamed != null && (streamed.at.isAfter(started) || (view == null && now.difference(streamed.at) < _streamViewMaxAge))) {
      return overlayLiveTrip(row, streamed.view, receivedAt: streamed.at);
    }
    return view == null ? row : overlayLiveTrip(row, view, receivedAt: now);
  }

  /// Map geometry of a pattern or a stop. Imported routes and stops
  /// (refs, rider-app#127) are not in the database: their stops come from
  /// the area files and their line from the engine's shapes, the shape of
  /// the pattern's direction that passes closest to its stops.
  Future<MapData> mapData({String? routeId, int? direction, String? shapeId, required List<String> stopIds}) async {
    final imported = routeId != null ? isImportedId(routeId) : stopIds.isNotEmpty && stopIds.every(isImportedId);
    if (!imported) return api.fetchMapData(shapeId: shapeId, stopIds: stopIds);
    final index = areas.refIndex;
    final stops = <String, LngLat>{
      for (final id in stopIds)
        if (index.stop(id) case final s?) id: LngLat(s.lon, s.lat),
    };
    var line = const <LngLat>[];
    final engine = this.engine;
    if (routeId != null && engine != null) {
      try {
        line = closestShape(await engine.routeShapes(routeId), direction, [
          for (final id in stopIds) ?stops[id],
        ]);
      } catch (e) {
        // No line, the stops still show.
        debugPrint('Shapes not loaded: $e');
      }
    }
    return MapData(line: line, stops: stops);
  }

  /// Service days change rarely: reuse the last ones for the same range,
  /// operators and calendars (rules and exceptions, read with every refresh)
  /// for [_serviceDaysMaxAge], instead of loading 13 months of days with
  /// every 30-second poll. A calendar edit loads them again at once.
  static const _serviceDaysMaxAge = Duration(hours: 6);

  Future<Json> _serviceDays(Json catalogJson) async {
    final (from, to) = serviceDaysRange(clock());
    // Not for imported operators (rider-app#127): their calendars come from
    // the area files with their holidays applied, and the server no longer
    // has them.
    final operators = {
      for (final r in (catalogJson['routes'] as List? ?? const []))
        if (!isImportedId((r as Map)['operator_id'] as String)) r['operator_id'] as String,
    }.toList()..sort();
    // Sorted, exceptions too: PostgREST returns embedded rows in no fixed
    // order, which must not change the key.
    final calendars = [
      for (final c in (catalogJson['calendars'] as List? ?? const []))
        if (!isImportedId((c as Map)['operator_id'] as String))
          {
            ...c.cast<String, dynamic>(),
            'calendar_exception': [
              for (final e in (c['calendar_exception'] as List? ?? const [])) jsonEncode(e),
            ]..sort(),
          },
    ]..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
    final key = [
      formatDate(from),
      operators.join(','),
      _fnv1a(jsonEncode(calendars)),
    ].join('|');
    final old = catalog.json;
    final at = DateTime.tryParse(old['service_days_at'] as String? ?? '');
    if (at != null &&
        clock().difference(at) < _serviceDaysMaxAge &&
        !clock().isBefore(at) &&
        old['service_days_key'] == key) {
      return {
        for (final k in [
          'service_days',
          'holidays',
          'service_days_from',
          'service_days_to',
          'service_days_calendars',
          'service_days_key',
          'service_days_at',
        ])
          k: old[k],
      };
    }
    final days = await api.fetchServiceDays(operatorIds: operators, from: from, to: to);
    return {
      'service_days': days['service_days'] ?? const [],
      'holidays': days['holidays'] ?? const [],
      'service_days_from': formatDate(from),
      'service_days_to': formatDate(to),
      // Calendars the days were loaded for; others use their own rules.
      'service_days_calendars': [for (final c in calendars) c['id']],
      'service_days_key': key,
      'service_days_at': clock().toUtc().toIso8601String(),
    };
  }

  /// FNV-1a (64 bit) of [text]: a cache key that is stable across starts.
  static String _fnv1a(String text) {
    var hash = 0xcbf29ce484222325;
    for (final unit in utf8.encode(text)) {
      hash ^= unit;
      hash *= 0x100000001b3; // Wraps modulo 2^64 on the Dart VM.
    }
    return hash.toUnsigned(64).toRadixString(16);
  }

  /// Runs [call], which may sign in again (the session was gone); a build
  /// too old to sign in switches the app to the update screen.
  Future<T> _signingIn<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on UpdateRequiredException catch (e) {
      _requireUpdate(e);
      notifyListeners();
      rethrow;
    }
  }

  Future<RedeemResult> redeem(String code) async {
    final result = await _signingIn(() => api.redeemInviteCode(code));
    if (result.status == RedeemStatus.joined ||
        result.status == RedeemStatus.alreadyMember) {
      await refresh();
    }
    return result;
  }

  /// The area files the catalog was built from (id@version).
  String? _areasBuilt;

  /// Imported timetables come from the area files (rider-app#127): build the
  /// catalog again when another version arrives (first start, an update).
  void _onAreas() {
    if (_areasBuilt != null && _areasKey() != _areasBuilt && isReady) unawaited(refresh());
  }

  String _areasKey() => [for (final a in areas.areas) '${a.id}@${a.version}'].join(',');

  /// Opens a public link (a printed QR code): resolves the code, adds the
  /// public route (for a stop, every public route serving it) without an
  /// invite code, and says where to go. Throws [OfflineException] without
  /// network and other errors when the server did not answer usefully, so
  /// the caller can offer to try again.
  Future<PublicOpenResult> openPublicLink(PublicLink link) async {
    final target = await api.resolvePublicCode(link.code);
    final kind = link.kind == PublicLinkKind.stop ? 'stop' : 'route';
    // A route's code under /s/ is not found on the web page either.
    if (target == null || target.kind != kind || target.routeIds.isEmpty) {
      return _endedLink(link, operatorId: target?.operatorId);
    }
    // An imported route is shown from its area file (rider-app#127): on a
    // first start it may still be on its way.
    if (isImportedId(target.operatorId) && areas.refIndex.routes[target.routeIds.first] == null) {
      await areas.sync(force: true);
    }
    PublicJoinStatus? problem;
    var changed = false;
    // A stop served by many public routes: the first few (the server allows
    // 30 additions an hour and 50 in all), enough to show the stop.
    for (final id in target.routeIds.take(maxRoutesPerStopLink)) {
      // Seen already (joined operator, added before): nothing to add.
      if (catalog.route(id) != null) continue;
      final status = await _signingIn(() => api.joinPublicRoute(id));
      switch (status) {
        case PublicJoinStatus.joined || PublicJoinStatus.alreadyJoined:
          changed = true;
        case PublicJoinStatus.notFound:
          break; // Made private just now; another route may still serve it.
        case PublicJoinStatus.limitReached || PublicJoinStatus.rateLimited || PublicJoinStatus.notChecked:
          problem ??= status;
      }
    }
    if (changed || _publicTarget(target) == null) await refresh();
    final opened = _publicTarget(target);
    if (opened != null) return opened;
    if (offline) throw const OfflineException('refresh after joining');
    return switch (problem) {
      PublicJoinStatus.limitReached => const PublicOpenResult(PublicOpenStatus.limitReached),
      PublicJoinStatus.rateLimited => const PublicOpenResult(PublicOpenStatus.rateLimited),
      PublicJoinStatus.notChecked => throw StateError('join_public_route: no answer'),
      _ when serverError => throw StateError('refresh after joining failed'),
      _ => _endedLink(link, operatorId: target.operatorId),
    };
  }

  /// Where [target] is in the catalog: the route, or for a stop the first
  /// route and pattern that serve it, at its first visit.
  PublicOpenResult? _publicTarget(PublicTarget target) {
    if (target.kind == 'route') {
      final route = catalog.route(target.id);
      return route == null ? null : PublicOpenResult.opened(routeId: route.id);
    }
    for (final id in target.routeIds) {
      final route = catalog.route(id);
      if (route == null) continue;
      for (final p in route.patterns) {
        for (final s in p.stops) {
          if (s.stopId == target.id) {
            return PublicOpenResult.opened(routeId: route.id, patternId: p.id, stopSequence: s.sequence);
          }
        }
      }
    }
    return null;
  }

  /// "Not shown here any more", with the operator's contact where the
  /// server names the operator (the public page's 404 does while the
  /// operator has a public route; a school's never).
  Future<PublicOpenResult> _endedLink(PublicLink link, {String? operatorId}) async {
    Operator? contact;
    try {
      final id = operatorId ?? await engine?.endedLinkOperator(stop: link.kind == PublicLinkKind.stop, code: link.code);
      // An imported operator (feed key) is in the area files, not the
      // database; it has no contact links.
      final json = id == null
          ? null
          : isImportedId(id)
          ? areaOperatorJson(areas.refIndex, id)
          : await api.fetchOperatorContact(id);
      if (json != null) contact = Operator(json);
    } catch (e) {
      // The notice shows without a contact.
      debugPrint('Operator contact not loaded: $e');
    }
    return PublicOpenResult(PublicOpenStatus.ended, contact: contact);
  }

  /// Removes a public route added from a link, with the stops followed on it
  /// (a followed stop would keep the route on this phone).
  Future<void> leavePublicRoute(BusRoute route) async {
    // The route first: if that fails, the followed stops are still there.
    // If a stop fails afterwards, the route still shows and Remove finishes
    // the job.
    await api.leavePublicRoute(route.id);
    // A follow that covers only this route goes; one that also covers
    // other routes keeps them.
    // This catalog, not the one each save refreshes (it may lack the route).
    final known = catalog;
    for (final s in known.subscriptions) {
      if (s.id == null || s.isLive) continue;
      if (s.scope == FollowScope.routes && s.routeIds.contains(route.id)) {
        final rest = [
          for (final r in s.routeIds)
            if (r != route.id) r,
        ];
        if (rest.isEmpty) {
          await api.deleteSubscription(s.id!);
        } else {
          await saveSubscription(s.copyWith(routeIds: rest));
        }
      } else if (s.scope == FollowScope.trip && known.routeOfTrip(s.tripId!)?.id == route.id) {
        await api.deleteSubscription(s.id!);
      } else if (s.scope == FollowScope.anyRoute && known.routesAt(s.stopId!).every((r) => r.id == route.id)) {
        await api.deleteSubscription(s.id!);
      }
    }
    await refresh();
  }

  /// Follows a stop or changes its alert settings. [previous] is the follow
  /// being edited: if what it follows changed (routes, departure), the new
  /// follow is made first and then the old one removed, so the rider never
  /// ends up with neither. Returns true when this was a new follow (time to
  /// ask for notification permission).
  Future<bool> saveSubscription(Subscription s, {Subscription? previous}) async {
    final old = previous ?? (s.id == null ? null : catalog.subscriptions.where((f) => f.id == s.id).firstOrNull);
    if (old?.id != null && !old!.sameTarget(s)) {
      // A follow of this trip's stop that is already there takes the
      // settings (one per planned stop on the server).
      final twin = s.isLive ? catalog.liveSubscriptionFor(s.tripInstanceId!, s.stopSequence!) : null;
      if (twin?.id != null) {
        await api.saveSubscription(s.copyWith(id: twin!.id));
        await api.deleteSubscription(old.id!);
        await refresh();
        return false;
      }
      await api.saveSubscription(Subscription(
        operatorId: s.operatorId,
        stopId: s.stopId,
        routeIds: s.routeIds,
        tripId: s.tripId,
        tripInstanceId: s.tripInstanceId,
        stopSequence: s.stopSequence,
        audienceId: s.audienceId,
        stopNameJson: s.stopNameJson,
        schedule: s.schedule,
        trigger: s.trigger,
        triggerValue: s.triggerValue,
        notifyPassed: s.notifyPassed,
        mutedUntil: s.mutedUntil,
      ));
      await api.deleteSubscription(old.id!);
      await _endCoveredLiveFollows(s);
      await refresh();
      return false;
    }
    final isNew = s.id == null;
    await api.saveSubscription(s);
    await _endCoveredLiveFollows(s);
    await refresh();
    return isNew;
  }

  /// After a team follow is saved: the rider's follows of single trips of
  /// the team at the same stop go, so the bus does not alert twice.
  Future<void> _endCoveredLiveFollows(Subscription team) async {
    if (!team.isTeam) return;
    for (final f in catalog.subscriptions) {
      if (f.id == null || !f.isLive) continue;
      final trip = liveTrip(f.tripInstanceId!);
      if (trip == null || !trip.audienceIds.contains(team.audienceId)) continue;
      if (trip.plannedStopAt(f.stopSequence!)?.stopId == team.stopId) await api.deleteSubscription(f.id!);
    }
  }

  /// Whether to explain push and ask: push works in this build and the user
  /// has not opted in yet.
  bool get shouldOfferPush => push.available && !store.pushOptedIn;

  /// The user agreed after the explanation: ask the OS, then register.
  Future<void> enablePush() async {
    await store.setPushOptedIn();
    unawaited(_createChannels());
    if (await push.requestPermission()) _listenForPushTokens();
  }

  Future<void> unfollow(Subscription s) async {
    if (s.id != null) await api.deleteSubscription(s.id!);
    await refresh();
  }

  /// The rider closed the note that a follow ended or was narrowed.
  Future<void> dismissFollowNotice(FollowNotice n) async {
    await api.dismissFollowNotice(n.id);
    await refresh();
  }

  Future<void> leaveOperator(String operatorId) async {
    await api.leaveOperator(operatorId);
    await refresh();
  }

  /// Deletes this device on the server and everything stored on the phone,
  /// then shows the language screen. Settings calls the two steps
  /// separately ([eraseMyData], then [showLanguageScreenAfterDelete]) so it
  /// can go back to home first (#59); this one is for tests.
  @visibleForTesting
  Future<void> deleteMyData() async {
    await eraseMyData();
    showLanguageScreenAfterDelete();
  }

  /// Set between [eraseMyData] and [showLanguageScreenAfterDelete]: the
  /// device is gone and signed out, no refresh may run.
  bool _erased = false;

  /// Started, signed in and the data not deleted: server calls, alerts and
  /// links may run. False in the moment after "delete my data" while
  /// Settings goes back, when startup is still ready but the device is gone.
  bool get isReady => startup == StartupState.ready && !_erased;

  /// Deletes this device on the server, stops push and clears the phone's
  /// store and caches. The screen stays as it is (startup is unchanged) until
  /// [showLanguageScreenAfterDelete], so home can still be shown while
  /// Settings goes back.
  Future<void> eraseMyData() async {
    // Let a running refresh finish; anything still in flight afterwards is
    // discarded through the generation.
    await _inflight;
    await api.deleteMyData();
    _erased = true;
    _generation++;
    for (final f in _feeds.values) {
      f.feed.stop();
    }
    _feeds.clear();
    _streamViews.clear();
    _unknownTrips.clear();
    liveAt = null;
    engine?.clearCache();
    // The device is gone on the server: the rest is cleanup on the phone and
    // must not stop the way to the language screen.
    Future<void> tryTo(String what, Future<void> Function() step) async {
      try {
        await step();
      } catch (e) {
        debugPrint('Delete my data: $what failed: $e');
      }
    }

    await tryTo('stopping token updates', () async => _tokenSub?.cancel());
    _tokenSub = null;
    await tryTo('push unregister', push.unregister);
    await tryTo('clearing the store', store.clear);
    await tryTo('clearing the area files', areas.clear);
  }

  /// After [eraseMyData], once no page is on top of home: forgets what is
  /// still shown and switches to the language screen.
  void showLanguageScreenAfterDelete() {
    _erased = false;
    catalog = Catalog.empty();
    instances = const [];
    fetchedAt = null;
    // Found too old meanwhile: the update screen stays.
    startup = _buildTooOld ? StartupState.updateRequired : StartupState.chooseLanguage;
    notifyListeners();
  }

  /// Live trips with their own planned stops that are still shown.
  List<TripInstance> get liveTrips {
    final now = clock();
    return [
      for (final i in instances)
        if (i.isStandaloneLive && i.visibleAt(now)) i,
    ];
  }

  TripInstance? liveTrip(String id) {
    for (final t in liveTrips) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Post categories the rider hid in the news list.
  Set<PostCategory> get hiddenCategories => store.hiddenCategories;

  Future<void> setCategoryHidden(PostCategory category, bool hidden) async {
    final next = {...store.hiddenCategories};
    hidden ? next.add(category) : next.remove(category);
    await store.setHiddenCategories(next);
    notifyListeners();
  }

  /// Posts to show: newest first, without hidden categories.
  List<Post> get shownPosts {
    final hidden = hiddenCategories;
    return [
      for (final p in catalog.posts)
        if (!hidden.contains(p.category)) p,
    ];
  }

  /// Number of shown posts published after the news screen was last opened.
  int get unreadPosts {
    final read = store.newsReadAt;
    return shownPosts
        .where((p) => read == null || p.publishedAt.isAfter(read))
        .length;
  }

  Future<void> markNewsRead() async {
    await store.setNewsReadAt(clock());
    notifyListeners();
  }

  @override
  void dispose() {
    areas.removeListener(notifyListeners);
    areas.removeListener(_onAreas);
    for (final f in _feeds.values) {
      f.feed.stop();
    }
    _feeds.clear();
    _tokenSub?.cancel();
    super.dispose();
  }
}

/// Dates to load service days for: from the first day of this month to 399
/// days later (`rpc/service_days` takes at most 400 days), in Japan's time
/// zone, where all operators are for now. Days outside the range fall back
/// to the calendar's own rules ([Catalog.runsOn]).
(DateTime, DateTime) serviceDaysRange(DateTime now) {
  final today = serviceDay(locationOf(null), now);
  final from = DateTime.utc(today.year, today.month);
  return (from, from.add(const Duration(days: 399)));
}

/// Public routes added at most from one stop's QR code.
const maxRoutesPerStopLink = 5;

enum PublicOpenStatus {
  /// Added (or seen already): open [PublicOpenResult.routeId].
  opened,

  /// Unknown, revoked, not public (any more) or deleted.
  ended,

  /// The phone has the most public routes the server allows.
  limitReached,
  rateLimited,
}

/// What opening a public link found.
class PublicOpenResult {
  const PublicOpenResult(this.status, {this.routeId, this.patternId, this.stopSequence, this.contact});

  const PublicOpenResult.opened({required String this.routeId, this.patternId, this.stopSequence})
    : status = PublicOpenStatus.opened,
      contact = null;

  final PublicOpenStatus status;
  final String? routeId;
  final String? patternId;

  /// For a stop link: the stop's (first) place on [patternId].
  final int? stopSequence;

  /// For [PublicOpenStatus.ended]: the operator, with its contact links.
  final Operator? contact;
}

/// An open Live API stream ([AppState.watch]); [cancel] closes it.
class LiveWatch {
  LiveWatch._(this._cancel);

  /// Watches nothing (an imported route has no live data).
  LiveWatch.none() : _cancel = _noop;
  static void _noop() {}

  final void Function() _cancel;
  void cancel() => _cancel();
}

/// Provides [AppState] to the widget tree.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Without rebuilding when the state changes (for callbacks).
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
