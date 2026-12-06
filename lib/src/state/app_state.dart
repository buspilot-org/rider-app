import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../area/area_nearby.dart';
import '../area/area_service.dart';
import '../config.dart';
import '../data/api.dart';
import '../data/live_api.dart';
import '../data/models.dart';
import '../data/public_link.dart';
import '../platform/install_referrer.dart';
import '../push/push_service.dart';
import 'app_version.dart';
import 'captcha_gate.dart';
import 'data_loader.dart';
import 'follow_actions.dart';
import 'live_streams.dart';
import 'local_store.dart';
import 'public_links.dart';
import 'push_registration.dart';

export 'live_streams.dart' show LiveWatch;
export 'public_links.dart' show PublicOpenResult, PublicOpenStatus, maxRoutesPerStopLink;
export 'service_days.dart' show serviceDaysRange;

/// Languages the app is translated into: Japanese and English for the first
/// release. The ARB setup stays, so more languages can come back later.
const supportedLanguages = ['ja', 'en'];

/// [updateRequired]: this build cannot sign in any more (rider-app#97);
/// only a newer version of the app can.
enum StartupState { loading, chooseLanguage, ready, offlineNoData, updateRequired }

/// App-wide state. State management is plain [ChangeNotifier] provided through
/// [AppScope]: the app has one shared state (the device's catalog and live
/// trips) and a handful of screens, so no framework is needed.
///
/// The work is done by parts in their own files (rider-app#130): the app
/// version check ([AppVersion]), the captcha ([CaptchaGate]), push
/// ([PushRegistration]), live streams ([LiveStreams]), loading
/// ([DataLoader], with the service days in `service_days.dart`), follows
/// ([FollowActions]) and public links ([PublicLinks], with the install
/// link). This class keeps the state screens read, the start and the
/// refresh; screens move to the parts in later steps.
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
    if (captchaSiteKey.isNotEmpty) api.captchaToken = _captcha.token;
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

  late final _version = AppVersion(
    api: api,
    store: store,
    platform: platform,
    clock: clock,
    buildNumber: buildNumber,
    onTooOld: (reason) {
      _requireUpdate(reason);
      // A sign-in waiting for its captcha gives up: nothing on top of the
      // update screen.
      captchaFailed();
      notifyListeners();
    },
    onChanged: notifyListeners,
  );
  late final _captcha = CaptchaGate(notifyListeners);
  late final _push = PushRegistration(push: push, api: api, store: store);
  late final _streams = LiveStreams(engine: engine, clock: clock, onData: applyLive, onGone: () => unawaited(refresh()));
  late final _loader = DataLoader(api: api, live: live, areas: areas, streams: _streams, clock: clock);
  late final _follows = FollowActions(this);
  late final _links = PublicLinks(this, _signingIn);

  /// On the very first start only: the public link the app was installed
  /// from (the website's Play button carries it), read once.
  Future<Uri?> installLink() => readInstallLink(store, installReferrer);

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

  /// See [AppVersion.wait].
  static const minBuildWait = AppVersion.wait;

  /// See [AppVersion.recheckEvery].
  static const minBuildRecheck = AppVersion.recheckEvery;

  /// See [AppVersion.noticePause].
  static const updateNoticePause = AppVersion.noticePause;

  /// See [AppVersion.updateAvailable].
  bool get updateAvailable => _version.updateAvailable;

  /// See [AppVersion.newerBuildInStore].
  bool get newerBuildInStore => _version.newerBuildInStore;

  /// The rider closed the "new version" notice.
  Future<void> closeUpdateNotice() async {
    if (await _version.closeNotice()) notifyListeners();
  }

  void _requireUpdate(Object e) {
    debugPrint('This build needs an update: $e');
    startup = StartupState.updateRequired;
  }

  bool refreshing = false;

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

  /// Android notification channels, named in the app's language.
  Future<void> _createChannels() => _push.createChannels(language);

  Future<void> start() async {
    // Before the language screen too: an old build learns it first thing.
    unawaited(_version.check());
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
    if (!_version.answered && !_version.reading) unawaited(_version.check());
    await _version.pending?.timeout(minBuildWait, onTimeout: () {});
    if (_version.tooOld) {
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
      if (startup == StartupState.ready && store.pushOptedIn && !_version.tooOld) _push.listen();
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
    if (_version.tooOld) startup = StartupState.updateRequired;
    notifyListeners();
  }

  /// See [CaptchaGate.pending].
  bool get captchaPending => _captcha.pending;
  int get captchaAttempt => _captcha.attempt;

  /// The captcha's token (from the captcha view).
  void captchaSolved(String token) => _captcha.solved(token);

  /// The captcha could not get a token (from the captcha view).
  void captchaFailed() => _captcha.failed();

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
      if (!hasToken && _push.listening) unawaited(_push.register());
    } catch (e) {
      // Next time.
      if (e is! OfflineException) debugPrint('Device update failed: $e');
    }
  }

  /// The app came back to the foreground.
  Future<void> resumed() async {
    _version.recheck();
    if (!isReady) return;
    _streams.resume();
    unawaited(areas.sync());
    await _touchDevice();
    await refresh();
  }

  /// The app went to the background: no open streams.
  void paused() => _streams.pause();

  /// See [LiveStreams.watch].
  LiveWatch watch(LiveTarget target) => _streams.watch(target);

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
    _streams.remember(byId, now);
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
      final loaded = await _loader.load(catalog.json);
      if (generation != _generation) return;
      catalog = loaded.catalog;
      _areasBuilt = loaded.areasKey;
      instances = loaded.instances.map(TripInstance.new).toList();
      fetchedAt = clock();
      offline = false;
      serverError = false;
      await store.writeCache(loaded.json, loaded.instances, fetchedAt!);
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

  /// See [DataLoader.mapData].
  Future<MapData> mapData({String? routeId, int? direction, String? shapeId, required List<String> stopIds}) =>
      _loader.mapData(routeId: routeId, direction: direction, shapeId: shapeId, stopIds: stopIds);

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
    if (_areasBuilt != null && _loader.areasKey() != _areasBuilt && isReady) unawaited(refresh());
  }

  /// See [PublicLinks.open].
  Future<PublicOpenResult> openPublicLink(PublicLink link) => _links.open(link);

  /// See [FollowActions.leavePublicRoute].
  Future<void> leavePublicRoute(BusRoute route) => _follows.leavePublicRoute(route);

  /// See [FollowActions.save].
  Future<bool> saveSubscription(Subscription s, {Subscription? previous}) => _follows.save(s, previous: previous);

  /// Whether to explain push and ask: push works in this build and the user
  /// has not opted in yet.
  bool get shouldOfferPush => push.available && !store.pushOptedIn;

  /// The user agreed after the explanation: ask the OS, then register.
  Future<void> enablePush() async {
    await store.setPushOptedIn();
    unawaited(_createChannels());
    if (await push.requestPermission()) _push.listen();
  }

  Future<void> unfollow(Subscription s) => _follows.unfollow(s);

  /// The rider closed the note that a follow ended or was narrowed.
  Future<void> dismissFollowNotice(FollowNotice n) => _follows.dismissNotice(n);

  Future<void> leaveOperator(String operatorId) => _follows.leaveOperator(operatorId);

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
    _streams.clear();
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

    await tryTo('stopping token updates', _push.stop);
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
    startup = _version.tooOld ? StartupState.updateRequired : StartupState.chooseLanguage;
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
    _streams.clear();
    _push.dispose();
    super.dispose();
  }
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
