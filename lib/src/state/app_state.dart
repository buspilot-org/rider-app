import 'dart:async';

import 'package:flutter/widgets.dart';

import '../area/area_catalog.dart';
import '../area/area_nearby.dart';
import '../area/area_service.dart';
import '../config.dart';
import '../data/api.dart';
import '../data/channel_client.dart';
import '../data/ewkb.dart' show LngLat;
import '../data/file_cache.dart';
import '../data/live_api.dart';
import '../data/models.dart';
import '../data/publisher_notices.dart';
import '../platform/install_referrer.dart';
import '../platform/map_tile_cache.dart';
import '../platform/stop_map_store.dart';
import '../push/push_service.dart';
import 'app_version.dart';
import 'captcha_gate.dart';
import 'catalog_updates.dart';
import 'data_loader.dart';
import 'device_registration.dart';
import 'follow_actions.dart';
import 'follow_queue.dart' show followIds;
import 'live_streams.dart';
import 'local_store.dart';
import 'map_style.dart';
import 'news.dart';
import 'preferences.dart';
import 'public_links.dart';
import 'refresh_queue.dart';
import 'stop_maps.dart';

export 'live_streams.dart' show LiveWatch;
export 'preferences.dart' show supportedLanguages;
export 'public_links.dart' show PublicOpenResult, PublicOpenStatus, maxRoutesPerStopLink;
export 'service_days.dart' show serviceDaysRange;

/// [updateRequired]: this build cannot sign in any more (rider-app#97);
/// only a newer version of the app can.
enum StartupState { loading, chooseLanguage, ready, offlineNoData, updateRequired }

/// App-wide state. State management is plain [ChangeNotifier] provided through
/// [AppScope]: the app has one shared state (the device's catalog and live
/// trips) and a handful of screens, so no framework is needed.
///
/// The work is done by parts in their own files (rider-app#130), which
/// screens use directly: [version], [captcha], [preferences], [maps],
/// [news], [follows] and [links]. Live streams ([watch]), loading
/// ([mapData]), the device row and push ([DeviceRegistration]) and the
/// service days stay inside. This class keeps
/// the data screens read, the start and the refresh.
class AppState extends ChangeNotifier {
  AppState({
    required this.api,
    required this.store,
    this.push = const NoPushService(),
    LiveSource? live,
    this.engine,
    this.channels,
    DateTime Function()? clock,
    String Function()? phoneLanguage,
    this.platform = 'android',
    String mapStyleUrl = AppConfig.mapStyleUrl,
    String mapStyleUrlDark = AppConfig.mapStyleUrlDark,
    this.installReferrer = const NoInstallReferrer(),
    Areas? areas,
    this.position = const NoPositionSource(),
    this.mapTiles = const NoMapTileCache(),
    StopMapStore stopMapStore = const NoStopMapStore(),
    FileCache? files,
    this.captchaSiteKey = '',
    this.buildNumber,
  }) : live = live ?? api,
       areas = areas ?? Areas.disabled(),
       files = files ?? MemoryFileCache(),
       clock = clock ?? DateTime.now,
       maps = MapStyle(url: mapStyleUrl, urlDark: mapStyleUrlDark),
       stopMaps = StopMaps(stopMapStore, clock: clock ?? DateTime.now),
       _phoneLanguage = phoneLanguage ?? _systemLanguage {
    this.areas.addListener(notifyListeners);
    this.areas.addListener(_onAreas);
    // Every anonymous sign-in (start, or a join that finds the session gone)
    // asks here for its captcha token (server#10).
    if (captchaSiteKey.isNotEmpty) api.captchaToken = captcha.token;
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

  /// The phone's position, for "stops near you" and to find the prefecture
  /// whose timetables to get; it never leaves the phone.
  final PositionSource position;

  /// MapLibre's tile cache on the phone, cleared by [eraseMyData].
  final MapTileCache mapTiles;

  /// The map around each followed stop, kept on the phone after each full
  /// catalog load (rider-app#145).
  final StopMaps stopMaps;

  /// Logos, covers and route lines kept on the phone (rider-app#145),
  /// cleared by [eraseMyData]. The same store as the API's.
  final FileCache files;

  /// Trip instances, stop events and bus positions from Supabase: which
  /// trips exist, and the live state when the engine is not reachable.
  final LiveSource live;

  /// The engine's Live API (null: not configured). Its live state is laid
  /// over the trips from [live] on every refresh ([refreshLive]), and
  /// streamed with the catalog's changes while the app is in the
  /// foreground (one topic stream, rider-app#148).
  final EngineLive? engine;

  /// Opens Centrifugo connections for route channels (rider-app#169); null:
  /// routes only on the topic stream.
  final ChannelConnect? channels;
  final LocalStore store;
  final PushService push;
  final DateTime Function() clock;
  final String Function() _phoneLanguage;

  /// "ios" or "android" (device.platform).
  final String platform;

  /// Android: the Play install referrer (the stop or route the app was
  /// installed from).
  final InstallReferrer installReferrer;

  /// The minimum and newest build, and the update notice.
  late final version = AppVersion(
    api: api,
    store: store,
    platform: platform,
    clock: clock,
    buildNumber: buildNumber,
    onTooOld: (reason) {
      _requireUpdate(reason);
      // A sign-in waiting for its captcha gives up: nothing on top of the
      // update screen.
      captcha.failed();
      notifyListeners();
    },
    onChanged: notifyListeners,
  );

  /// The captcha for anonymous sign-in.
  late final captcha = CaptchaGate(notifyListeners);
  late final preferences = Preferences(store: store, phoneLanguage: _phoneLanguage, onChanged: notifyListeners);

  /// The map styles of this build ([AppConfig.mapStyleUrl]).
  final MapStyle maps;
  late final news = News(store: store, catalog: () => catalog, clock: clock, onChanged: notifyListeners);
  late final follows = FollowActions(this);
  late final links = PublicLinks(this, _signingIn);

  late final _streams = LiveStreams(
    engine: engine,
    channels: channels,
    clock: clock,
    onData: applyLive,
    // Access lost (not_found): the catalog changed. A trip is over: the
    // trips once more.
    onGone: (reason) => unawaited(reason == 'not_found' ? refresh() : refreshLive(trips: true)),
    onWatched: (views) {
      if (!isReady) return;
      // One of them can be the device's all the same (a trip for its group).
      final known = {for (final i in _own) i.id};
      final own = [for (final v in views) if (known.contains(v['id'])) v];
      own.isEmpty ? notifyListeners() : applyLive(own);
    },
    onPublisher: () {
      if (!isReady) return;
      liveAt = clock();
      // The network works again, if it did not.
      applyLive(const []);
      notifyListeners();
    },
    onSearch: areas.hasListed ? (version) => unawaited(areas.listedChanged(version)) : null,
    onOperator: (id, versions) {
      if (isReady) _updates.operatorVersions(id, versions, catalog);
    },
    onMe: (hashes) {
      if (!isReady || !_updates.me(hashes, catalog)) return;
      // The first hashes, kept with the catalog for the next start.
      if (fetchedAt case final at?) unawaited(store.writeCache(catalog.json, [for (final i in _own) i.json], at, now: clock(), force: true));
    },
  );

  /// See [LiveStreams.routeViews].
  List<Json> routeViews(String routeId) => _streams.routeViews(routeId);

  /// See [LiveStreams.routeNotices].
  List<PublisherNotice> routeNotices(String routeId) => _streams.routeNotices(routeId);

  /// Whether the live state of route [routeId] arrives now.
  bool watching(String routeId) => _streams.streaming(LiveTarget.route(routeId));

  /// The route is not public any more.
  bool routeGone(String routeId) => _streams.gone(LiveTarget.route(routeId));

  /// All trips of route [routeId] around today as the engine has them now;
  /// null when it cannot be asked.
  Future<List<Json>?> routeDay(String routeId) async {
    try {
      return (await _streams.engine?.route(routeId))?.trips;
    } catch (e) {
      debugPrint('Route of a found bus not read: $e');
      return null;
    }
  }

  /// The trips of route [routeId] on [serviceDate] that are cancelled (or
  /// running, or over) by the database, also those of a later day; null when
  /// it cannot be asked.
  Future<List<Json>?> tripStatesOn(String routeId, String serviceDate) async {
    try {
      return await live.fetchTripStates(routeIds: [routeId], serviceDates: [serviceDate]);
    } catch (e) {
      debugPrint('Trips of a later day not read: $e');
      return null;
    }
  }

  /// The catalog's changes as the topic stream tells them (rider-app#148).
  late final _updates = CatalogUpdates(
    api: api,
    engine: engine,
    clock: clock,
    request: (level) => unawaited(_load(level)),
  );

  late final _loader = DataLoader(api: api, live: live, areas: areas, streams: _streams, clock: clock, follows: follows.queue);

  /// The buses with live times around now at the stop [stopId] and the bus
  /// companies' notices there, as the engine has them: nothing for a stop it
  /// does not show; null when it cannot be asked.
  Future<LiveStop?> liveStop(String stopId) async {
    final engine = this.engine;
    if (engine == null) return null;
    try {
      return await engine.stop(stopId) ?? const LiveStop(arrivals: []);
    } catch (e) {
      debugPrint('Live times of a stop not read: $e');
      return null;
    }
  }

  /// See [LiveStreams.watch].
  LiveWatch watch(LiveTarget target) => _streams.watch(target);

  /// See [DataLoader.mapData].
  Future<MapData> mapData({String? routeId, int? direction, String? shapeId, required List<String> stopIds}) =>
      _loader.mapData(routeId: routeId, direction: direction, shapeId: shapeId, stopIds: stopIds);
  late final _device = DeviceRegistration(push: push, api: api, store: store);

  StartupState startup = StartupState.loading;
  Catalog catalog = Catalog.empty();

  /// The trips of the database with their live state; these reach the phone's
  /// copy.
  List<TripInstance> _own = const [];

  /// Today's trips with their live state: Buspilot's own, and the runs of
  /// imported routes whose publisher tells more than the timetable
  /// (server#47).
  List<TripInstance> get instances {
    final publisher = _streams.publisherInstances(catalog);
    if (publisher.isEmpty) return _own;
    final last = _joined;
    if (last != null && identical(last.own, _own) && identical(last.publisher, publisher)) return last.all;
    final all = [..._own, ...publisher];
    _joined = (own: _own, publisher: publisher, all: all);
    return all;
  }

  ({List<TripInstance> own, List<TripInstance> publisher, List<TripInstance> all})? _joined;

  /// When [catalog] or [instances] were last fetched from the server.
  DateTime? fetchedAt;

  /// When [catalog] was last fetched from the server (null: not since the
  /// start; the cached one is shown).
  DateTime? catalogAt;

  /// Without the topic stream (no engine, or it does not connect), the
  /// catalog (routes, timetables, calendars, follows, news) is read again
  /// after this long, at the next poll or return to the app
  /// (rider-app#140); the rider's own changes, a push and pull-to-refresh
  /// read it at once.
  static const catalogMaxAge = Duration(minutes: 20);

  /// With the topic stream, changes arrive as they happen and only the
  /// changed rows are read (rider-app#148); the whole catalog is read
  /// again only after this long, as a safety net: for what no event
  /// reports (follows the engine does not hold, a lost notification) and
  /// for the service days of a new month. The same age as the service
  /// days' ([serviceDaysMaxAge]).
  static const catalogSafetyNet = Duration(hours: 6);

  /// Back in the app within this long of the last update: nothing is read
  /// (rider-app#141).
  static const resumeQuiet = Duration(seconds: 60);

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

  /// The start shows the cache and is still signing in and reading the
  /// server behind it (rider-app#183).
  bool connecting = false;

  /// The times can be shown as live: the last refresh worked and the start
  /// is not still showing the cache. Otherwise no ライブ mark; the "as of"
  /// line says how old the data is.
  bool get liveFresh => !offline && !serverError && !connecting;

  /// Supabase Auth wants a captcha token this build cannot send (it has no
  /// site key), or the build is older than the server's minimum: the app
  /// says to update it instead of showing a server error (rider-app#97).
  /// Stays until the app is restarted.
  bool get updateRequired => startup == StartupState.updateRequired;

  void _requireUpdate(Object e) {
    debugPrint('This build needs an update: $e');
    startup = StartupState.updateRequired;
  }

  bool refreshing = false;

  static String _systemLanguage() =>
      WidgetsBinding.instance.platformDispatcher.locale.languageCode;

  /// See [Preferences.language].
  String get language => preferences.language;

  Future<void> setLanguage(String? value) async {
    await store.setLanguage(value);
    notifyListeners();
    unawaited(_createChannels());
    // The engine writes notification texts in device.language.
    if (startup == StartupState.ready) unawaited(_touchDevice(force: true));
  }

  /// Android notification channels, named in the app's language.
  Future<void> _createChannels() => _device.createChannels(language);

  Future<void> start() async {
    // Before the language screen too: an old build learns it first thing.
    unawaited(version.check());
    final cached = store.readCache();
    if (cached != null) {
      catalog = Catalog(_withFollows(CatalogUpdates.withoutRetired(cached.catalog)));
      _own = cached.instances.map(TripInstance.new).toList();
      fetchedAt = cached.fetchedAt;
      // Recent and with its versions: brought up to date by the topic
      // stream's first messages (deltas) instead of read whole.
      // Not one from an app that did not know of publishers' live data yet.
      // Nor of the days a timetable is valid (rider-app#249).
      final current =
          catalog.operators.every((o) => !o.isImported || o.json.containsKey('publisher_realtime')) &&
          catalog.routes.every(
            (r) =>
                isImportedId(r.id) ||
                (catalog.operator(r.operatorId)?.isImported ?? false) ||
                r.patterns.every((p) => p.json.containsKey('valid_from')),
          );
      if (current && _updates.canCatchUp(cached.catalog, catalogSafetyNet)) {
        catalogAt = CatalogUpdates.loadedAt(cached.catalog);
        _areasBuilt = cached.catalog['areas_key'] as String?;
      }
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
    // Independent of the device: they load from the phone's copy even when
    // the server is not reachable.
    unawaited(areas.start());
    // Too old a build should not sign in (and solve a captcha) for nothing.
    if (!version.answered && !version.reading) unawaited(version.check());
    await version.pending?.timeout(AppVersion.wait, onTimeout: () {});
    if (version.tooOld) {
      startup = StartupState.updateRequired;
      notifyListeners();
      return;
    }
    // The answers from the last time are on the phone: show them now, and
    // sign in and read the server behind them (rider-app#183). On a weak
    // link that hangs, the calls below can take a minute; meanwhile the
    // times are not marked live and the "as of" line says how old they are.
    if (hasCache && startup == StartupState.loading) {
      startup = StartupState.ready;
      connecting = true;
      notifyListeners();
    }
    // "Delete my data" while home shows and this start still waits: the
    // rest of it is for a device that is gone (no sign-in, no device row,
    // no screen change).
    final generation = _generation;
    try {
      final user = await api.ensureSignedIn();
      if (generation != _generation) return;
      // The timetables only for signed-in clients (rider-app#199).
      unawaited(areas.signedIn());
      // Not forced: at most twice a day, or for a new session or language
      // (rider-app#146).
      // A row this session wrote before is there already: nothing waits
      // for its update on a slow link (rider-app#174).
      final known = user == store.deviceTouched.user;
      final touched = _touchDevice(user: user);
      if (!known) await touched;
      if (generation != _generation) return;
      // A catalog to catch up: the trips now, the catalog's changes when
      // the stream tells them.
      await (catalogAt == null ? refresh() : refreshLive(trips: true));
      if (generation != _generation) return;
      // Nothing loaded and nothing cached: say so rather than showing an
      // empty home.
      startup = fetchedAt == null ? StartupState.offlineNoData : StartupState.ready;
      if (startup == StartupState.ready && store.pushOptedIn && !version.tooOld) _device.listen();
      if (startup == StartupState.ready) {
        _streams.update(catalog, _own);
        _streams.open();
      }
    } on UpdateRequiredException catch (e) {
      // Not the cache either: without a session nothing refreshes.
      _requireUpdate(e);
    } catch (e) {
      if (generation != _generation) return;
      // Offline, or the server refused (5xx, auth): show the cache if there
      // is one, else a retry screen.
      if (e is! OfflineException) debugPrint('Start failed: $e');
      offline = e is OfflineException;
      serverError = !offline;
      startup = hasCache ? StartupState.ready : StartupState.offlineNoData;
      // The cache is shown: the stream tries too (with its backoff), so its
      // first messages tell what changed once the network is back.
      if (startup == StartupState.ready && !version.tooOld) {
        _streams.update(catalog, _own);
        _streams.open();
      }
    }
    // The minimum build arrived while signing in.
    if (version.tooOld) startup = StartupState.updateRequired;
    connecting = false;
    notifyListeners();
  }

  /// Retry after starting without network.
  Future<void> retry() async {
    startup = StartupState.loading;
    notifyListeners();
    await _connect(hasCache: store.hasCache);
  }

  /// All device updates on their way: [eraseMyData] waits for them, so none
  /// writes to the phone's store after it was cleared.
  Future<void>? _touching;

  Future<void> _touchDevice({bool force = false, String? user}) {
    final touch = _device.touch(platform: platform, language: language, now: clock(), user: user, force: force);
    _touching = Future.wait([?_touching, touch]);
    return touch;
  }

  /// The app came back to the foreground: the topic stream again (its first
  /// messages tell what changed in the catalog meanwhile), and the live
  /// state unless it is from the last minute (rider-app#141); the whole
  /// catalog only when it is old.
  Future<void> resumed() async {
    version.recheck();
    if (!isReady) return;
    _streams.resume();
    unawaited(areas.sync());
    await _touchDevice();
    final at = updatedAt, now = clock();
    if (at != null && !now.isBefore(at) && now.difference(at) < resumeQuiet && catalogAt != null) {
      return follows.send();
    }
    await poll();
  }

  /// The app went to the background: no stream (FCM stays for alerts);
  /// the newest state to the cache file, if it is not there yet.
  void paused() {
    _streams.pause();
    saveCache();
  }

  /// The catalog [json] with the changes to follows that are still on their
  /// way, and the timetables of the imported stops they name.
  Json _withFollows(Json json) => follows.queue.isEmpty
      ? json
      : visibleCatalog(withAreaTimetables(follows.queue.overlay(json), areas.refIndex));

  /// A follow changed on the phone: shown now, and on the phone's copy.
  void followsChanged() {
    if (_erased) return;
    catalog = Catalog(_withFollows(catalog.json));
    // A stop followed without signal keeps its prefecture on the phone.
    areas.follow(importedOperators(catalog.json), partial: true);
    if (isReady) _streams.update(catalog, _own);
    if (fetchedAt case final at?) unawaited(_keep(at).then((_) => store.flushCache()));
    notifyListeners();
  }

  int _reloads = 0;

  /// The whole catalog again, also when this try fails: the next poll reads
  /// it then.
  Future<void> reload() {
    _reloads++;
    catalogAt = null;
    // Nor may the next start take the phone's copy for current.
    catalog = Catalog({...catalog.json}..remove('catalog_at'));
    return refresh();
  }

  /// Whether the rider's changes can be sent now: signed in, and nothing is
  /// being deleted.
  bool get canSend => isReady && !_erased && !version.tooOld && !connecting;

  /// The newest state to the cache file, if it is not there yet (the app
  /// may be closed next).
  void saveCache() => unawaited(store.flushCache());

  /// Lays trip views from a stream over the known trips. An unknown trip
  /// (just created) loads with one refresh.
  @visibleForTesting
  void applyLive(List<Json> views) {
    // Not before start or after "delete my data".
    if (!isReady) return;
    final now = clock();
    // The stream is back before the next poll, which reads nothing while
    // every route is streamed: read once, so "offline" goes (rider-app#174).
    // Also when no bus runs (an empty message).
    final tried = _recoverAt;
    final recover = (offline || serverError) && (tried == null || now.difference(tried).abs() >= const Duration(seconds: 30));
    if (recover) _recoverAt = now;
    if (views.isEmpty) {
      if (recover) unawaited(refreshLive(trips: true));
      return;
    }
    final (next, unknown) = _streams.apply(views, _own, now);
    _own = next;
    liveAt = now;
    // Also what a stream told reaches the phone's copy (rider-app#174): while
    // every route is streamed, no refresh reads anything new.
    if (fetchedAt != null) unawaited(_keep(now));
    notifyListeners();
    if (unknown || recover) unawaited(refreshLive(trips: true));
  }

  /// When a stream message last asked for a refresh to leave "offline".
  DateTime? _recoverAt;

  /// Hands what is shown, as of [at], to the cache; it reaches the file
  /// more often while a bus is on its way, and when the last one ended (the
  /// file must not say "on its way" for minutes after).
  Future<void> _keep(DateTime at) {
    final live = _own.any((i) => i.status == TripStatus.active);
    final ended = _keptLive && !live;
    _keptLive = live;
    return store.writeCache(catalog.json, [for (final i in _own) i.json], at, live: live, force: ended);
  }

  bool _keptLive = false;

  late final _queue = RefreshQueue(_refreshOnce);

  /// Reloads the catalog and today's trips. Keeps the old data when that
  /// fails. A call during a running refresh runs once more afterwards (so a
  /// change just made is never missed) and completes with it.
  ///
  /// For the rider's own changes, a push, pull-to-refresh and the start;
  /// the periodic poll uses [poll].
  Future<void> refresh() => _load(RefreshLevel.catalog);

  /// Reloads the live state of today's trips (and with [trips] which trips
  /// exist), not the catalog (rider-app#140). With [now] (a push), Supabase
  /// is read where the engine does not answer even if it was a moment ago.
  Future<void> refreshLive({bool trips = false, bool now = false}) {
    if (now) _loader.supabaseNow();
    return _load(trips ? RefreshLevel.trips : RefreshLevel.live);
  }

  /// The periodic refresh while a screen is shown: the live state; the
  /// catalog's changes the stream told (or posts due to be asked again);
  /// and the whole catalog when it is older than [catalogSafetyNet] while
  /// the topic stream works, else [catalogMaxAge] (or not loaded since the
  /// start). Nothing while another refresh runs.
  ///
  /// Then what waits is sent, also when nothing was read (every route is
  /// streamed). Not before: a refusal is told only for a bus still to come.
  Future<void> poll() {
    final read = _poll();
    unawaited(read.whenComplete(follows.send));
    return read;
  }

  Future<void> _poll() {
    if (_queue.inflight case final running?) return running;
    final at = catalogAt, now = clock();
    final maxAge = _streams.catalogSignals ? catalogSafetyNet : catalogMaxAge;
    if (at == null || now.isBefore(at) || now.difference(at) >= maxAge) return refresh();
    // A timetable came while a load ran that then failed.
    if (_areasBuilt != null && _loader.areasKey() != _areasBuilt) return refresh();
    if (_updates.due(catalog)) return _load(RefreshLevel.delta);
    return refreshLive();
  }

  // Signed out after "delete my data", before the language screen; or too
  // old to sign in: nothing to refresh until the app is updated.
  Future<void> _load(RefreshLevel level) => _erased || updateRequired ? Future.value() : _queue.request(level);

  /// Bumped by [eraseMyData]: a refresh that started before must not write
  /// the deleted device's data back.
  int _generation = 0;

  Future<void> _refreshOnce(RefreshLevel what) async {
    final generation = _generation;
    // No catalog read since the start (the cached one is shown): that first.
    if (catalogAt == null) what = RefreshLevel.catalog;
    refreshing = true;
    notifyListeners();
    try {
      final current = [for (final i in _own) i.json];
      var catalogJson = catalog.json;
      final List<Json> rows;
      var fresh = true;
      var deltaRead = false, deltaTrips = false;
      if (what == RefreshLevel.delta) {
        ({Json? json, bool full, bool trips, bool read})? r;
        try {
          r = await _updates.run(catalog);
        } catch (e) {
          // The live state is read all the same; the delta again later, or
          // after repeated failures the catalog whole.
          debugPrint('Catalog changes not read: $e');
          if (_updates.failed()) what = RefreshLevel.catalog;
        }
        if (generation != _generation) return;
        if (r == null) {
          // Nothing applied.
        } else if (r.full) {
          what = RefreshLevel.catalog;
        } else {
          if (r.json case final json?) {
            follows.queue.moved(json, known: followIds(catalog.json));
            catalogJson = _withFollows(json);
            catalog = Catalog(catalogJson);
          }
          deltaRead = r.read;
          deltaTrips = r.trips;
        }
      }
      if (what == RefreshLevel.catalog) {
        final reloads = _reloads;
        // The versions first: a change during the load comes again.
        final before = await _updates.beforeFullLoad(catalog);
        if (generation != _generation) return;
        final ({Json json, Catalog catalog, List<Json> instances, String areasKey, bool unknown, bool gone}) loaded;
        _loadingCatalog = true;
        try {
          loaded = await _loader.load(catalog.json, current);
        } finally {
          _loadingCatalog = false;
        }
        if (generation != _generation) return;
        final after = _updates.afterFullLoad({...loaded.json, 'areas_key': loaded.areasKey}, before);
        // Again: a follow may have changed since the catalog was read.
        catalogJson = _withFollows(after.json);
        if (after.again) _queue.again(RefreshLevel.catalog);
        // [reload] was asked for in the meantime: this one is not current.
        final upToDate = reloads == _reloads;
        if (!upToDate) catalogJson = {...catalogJson}..remove('catalog_at');
        catalog = Catalog(catalogJson);
        catalogAt = upToDate ? clock() : null;
        _areasBuilt = loaded.areasKey;
        // A timetable came during the load.
        if (_loader.areasKey() != _areasBuilt) _queue.again(RefreshLevel.catalog);
        rows = loaded.instances;
        // A route the engine no longer shows (gone) is read just now.
        if (loaded.unknown) _queue.again(RefreshLevel.trips);
      } else {
        final loaded = await _loader.loadLive(
          catalog,
          current,
          trips: what == RefreshLevel.trips || deltaTrips || _queue.withTrips,
        );
        if (generation != _generation) return;
        rows = loaded.instances;
        fresh = loaded.fresh || deltaRead;
        if (loaded.unknown) _queue.again(RefreshLevel.trips);
        // The engine no longer shows a route: access may be lost.
        if (loaded.gone) _queue.again(RefreshLevel.catalog);
      }
      _own = rows.map(TripInstance.new).toList();
      if (isReady) _streams.update(catalog, _own);
      // Nothing was read (every route streamed, or none with live data),
      // or the engine did not answer for some trips and Supabase was read
      // a moment ago: their state is not new, nor is the network known to
      // work.
      if (!fresh) return;
      fetchedAt = clock();
      final recovered = offline || serverError;
      offline = false;
      serverError = false;
      // Read now: live, even if the start still waits for something else.
      connecting = false;
      unawaited(_serverAnswered(recovered: recovered));
      await _keep(fetchedAt!);
      if (what == RefreshLevel.catalog) unawaited(_keepStopMaps());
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

  /// A refresh worked: the push token, if it could not be sent before
  /// (rider-app#174), and after a failure ([recovered]) the device row first.
  /// Without the token no alert would come until the next start.
  Future<void> _serverAnswered({required bool recovered}) async {
    if (!isReady || version.tooOld) return;
    final generation = _generation;
    if (recovered) await _touchDevice();
    if (generation != _generation || !isReady) return;
    unawaited(follows.send());
    _device.serverAnswered(recovered: recovered);
  }

  /// Keeps the map around each followed stop on the phone, in the light
  /// and dark style of the app's language ([StopMaps]).
  Future<void> _keepStopMaps() async {
    // No maps in this build, or none kept (tests).
    if (maps.url.isEmpty || !stopMaps.store.keeps) return;
    final generation = _generation;
    await stopMaps.sync(
      {for (final s in catalog.subscriptions) ?s.stopId},
      {maps.styleFor(Brightness.light, language), maps.styleFor(Brightness.dark, language)}.toList(),
      (ids) async {
        // Imported and own stops come from different places.
        final at = <String, LngLat>{};
        for (final part in [ids.where(isImportedId).toList(), ids.where((id) => !isImportedId(id)).toList()]) {
          if (part.isNotEmpty) at.addAll((await mapData(stopIds: part)).stops);
        }
        return generation == _generation ? at : const {};
      },
    );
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
  bool _loadingCatalog = false;

  /// Imported timetables come from the area files (rider-app#127): build the
  /// catalog again when another version arrives (first start, an update).
  /// Not while a load runs, which may itself have changed the areas; it
  /// compares when it is done.
  void _onAreas() {
    if (_loadingCatalog) return;
    if (_areasBuilt != null && _loader.areasKey() != _areasBuilt && isReady) unawaited(refresh());
  }

  /// Whether the app offers alerts. Not on the iPhone while push does not
  /// work there: following a stop then only shows its next bus on home.
  bool get offersAlerts => platform != 'ios' || push.available;

  /// [offersAlerts] for the texts that name alerts ("on" or "off").
  String get alertsWord => offersAlerts ? 'on' : 'off';

  /// Whether to explain push and ask: push works in this build and the user
  /// has not opted in yet.
  bool get shouldOfferPush => push.available && !store.pushOptedIn;

  /// The user agreed after the explanation: ask the OS, then register.
  Future<void> enablePush() async {
    await store.setPushOptedIn();
    unawaited(_createChannels());
    if (await push.requestPermission()) _device.listen();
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

  /// Started and the data not deleted: server calls, alerts and links may
  /// run. With a cache, home shows (and this is true) while the start still
  /// signs in behind it (rider-app#183); the calls wait for the same
  /// sign-in. False in the moment after "delete my data" while
  /// Settings goes back, when startup is still ready but the device is gone.
  bool get isReady => startup == StartupState.ready && !_erased;

  /// Deletes this device on the server, stops push and clears the phone's
  /// store and caches (the area files, the map tiles and the kept images
  /// and route lines too). The screen
  /// stays as it is (startup is unchanged) until
  /// [showLanguageScreenAfterDelete], so home can still be shown while
  /// Settings goes back.
  Future<void> eraseMyData() async {
    // Let a running refresh finish; anything still in flight afterwards is
    // discarded through the generation.
    await _queue.inflight;
    await _touching;
    await api.deleteMyData();
    _erased = true;
    _generation++;
    follows.clear();
    stopMaps.stop();
    connecting = false;
    _streams.clear();
    _updates.clear();
    // A refresh asked for while the device was being deleted may still
    // run: the trips are forgotten after it.
    await _queue.inflight;
    _loader.clear();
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

    await tryTo('stopping token updates', _device.stop);
    await tryTo('push unregister', push.unregister);
    await tryTo('clearing the store', store.clear);
    await tryTo('clearing the area files', areas.clear);
    await tryTo('clearing the kept images and lines', files.clear);
    await tryTo('clearing the map tiles', mapTiles.clear);
  }

  /// After [eraseMyData], once no page is on top of home: forgets what is
  /// still shown and switches to the language screen.
  void showLanguageScreenAfterDelete() {
    _erased = false;
    catalog = Catalog.empty();
    _own = const [];
    fetchedAt = null;
    catalogAt = null;
    // Found too old meanwhile: the update screen stays.
    startup = version.tooOld ? StartupState.updateRequired : StartupState.chooseLanguage;
    notifyListeners();
  }

  /// Live trips with their own planned stops that are still shown.
  List<TripInstance> get liveTrips {
    final now = clock();
    return [
      for (final i in _own)
        if (i.isStandaloneLive && i.visibleAt(now)) i,
    ];
  }

  TripInstance? liveTrip(String id) {
    for (final t in liveTrips) {
      if (t.id == id) return t;
    }
    return null;
  }

  @override
  void dispose() {
    areas.removeListener(notifyListeners);
    areas.removeListener(_onAreas);
    _streams.clear();
    _device.dispose();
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
