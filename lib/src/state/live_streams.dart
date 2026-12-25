import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../data/channel_client.dart';
import '../data/live_api.dart';
import '../data/models.dart';
import '../data/publisher_notices.dart';
import 'catalog_updates.dart';
import 'publisher_runs.dart';
import 'route_channels.dart';
import 'topic_feed.dart';
import 'topics.dart';

/// The engine's live state: one topic stream per app while it is in the
/// foreground (server#253, rider-app#148), and the live state laid over the
/// trips on every refresh. Part of `AppState` (rider-app#130).
///
/// The stream carries the routes and trips on screen, then those the
/// device follows, then its other routes (at most [maxViewTopics]), its
/// operators' catalog versions and its own access (`me`). A route or trip
/// whose topic delivers is not asked again by the periodic refresh
/// (rider-app#140); what does not fit is.
///
/// With [channels] (rider-app#169), the routes go on Centrifugo channels
/// instead ([RouteChannels]), and back on the stream while those do not
/// work.
class LiveStreams {
  LiveStreams({
    required this.engine,
    required this.clock,
    required this.onData,
    required this.onGone,
    this.onOperator,
    this.onMe,
    this.onWatched,
    this.onPublisher,
    this.onSearch,
    ChannelConnect? channels,
    Random? random,
  }) {
    final engine = this.engine;
    if (engine != null) {
      _feed = TopicFeed(engine: engine, onEvent: _onEvent, onRefused: _onRefused, clock: clock, onConnection: _delivered.clear, random: random);
      if (channels != null) {
        _channels = RouteChannels(
          engine: engine,
          connect: channels,
          onEvent: _onEvent,
          onActive: () {
            // What the stream delivered for routes before counts only on it.
            _delivered.removeWhere((t) => t.startsWith('route:'));
            _replan(force: true);
          },
          clock: clock,
          random: random,
        );
      }
    }
  }

  /// The engine's Live API (null: not configured).
  final EngineLive? engine;
  final DateTime Function() clock;

  /// Trip views the stream delivered.
  final void Function(List<Json> views) onData;

  /// A route, trip or operator topic is not visible any more
  /// (`not_found`), or the trip is over (`trip_ended`).
  final void Function(String reason) onGone;

  /// An operator's catalog versions (on connecting, and when they move).
  final void Function(String operatorId, Map<String, int> versions)? onOperator;

  /// The hashes of the device's own access, trips and follows.
  final void Function(Map<String, String> hashes)? onMe;

  /// Views of a route the device does not have (a bus found in search,
  /// server#113) arrived, or it is not visible any more (empty). Only the
  /// screen that watches it needs them.
  final void Function(List<Json> views)? onWatched;

  /// The runs of an imported route changed ([publisherInstances],
  /// [routeViews]).
  final void Function()? onPublisher;

  /// The version of the operators listed in search; null: not asked for.
  final void Function(String catalogue)? onSearch;

  TopicFeed? _feed;
  RouteChannels? _channels;

  /// The stream (for tests).
  @visibleForTesting
  TopicFeed? get feed => _feed;

  /// The route channels (for tests).
  @visibleForTesting
  RouteChannels? get channels => _channels;

  /// Whether the route channels carry the routes now.
  bool get _onChannels => _channels?.active ?? false;

  /// Open watches (screens), one entry each, the newest last.
  final List<_Screen> _screens = [];

  /// The device's routes and trips besides the screens, by priority.
  List<LiveTarget> _followed = const [];
  List<String> _operators = const [];
  TopicPlan _plan = TopicPlan.empty;

  /// Topics the engine dropped (`gone`): not asked for again until the app
  /// returns to the foreground.
  final Set<String> _gone = {};

  /// The device's routes; null until [update] told them.
  Set<String>? _known;

  /// A screen watches route [id], which the device does not have.
  bool _foreign(String id) => !(_known?.contains(id) ?? true);

  /// The engine refused the topic list: one that does not know `search` yet
  /// refuses it all. Without it until the next return to the foreground.
  bool _noSearch = false;

  void _onRefused() {
    if (_noSearch || !_plan.topics.contains('search')) return;
    _noSearch = true;
    _replan();
  }

  /// Started (signed in, data shown): the stream may open.
  bool _open = false;

  /// The topics of the stream now: the plan's, without the routes while the
  /// channels carry them.
  List<String> get topics => _streamTopics(_plan);

  List<String> _streamTopics(TopicPlan plan) => _onChannels
      ? [
          for (final t in plan.topics)
            if (!t.startsWith('route:')) t,
        ]
      : plan.topics;

  /// Whether the stream delivers now.
  bool get connected => _feed?.connected ?? false;

  /// Topics that delivered on the current connection.
  final Set<String> _delivered = {};

  /// Whether [target]'s topic delivered on the connected stream: its live
  /// state comes from the stream, a refresh does not ask the engine for it.
  /// Not before its first message (a new list is still connecting).
  /// A route on the channels counts once its channel delivered.
  bool streaming(LiveTarget target) {
    if (!_plan.targets.contains(target) || _gone.contains(target.topic)) return false;
    if (target.isRoute && _onChannels) return _channels!.delivered(target.id);
    return connected && _delivered.contains(target.topic);
  }

  /// The engine said that [target] is not visible (any more).
  bool gone(LiveTarget target) => _gone.contains(target.topic);

  /// Catalog changes reach the app through the stream: every operator
  /// topic of the connection told its versions (the engine sends none while
  /// it cannot load them), or the stream was opened less than
  /// [connectGrace] ago (it is connecting, and its first messages will tell
  /// what changed meanwhile).
  bool get catalogSignals {
    final feed = _feed;
    if (feed == null || !_open) return false;
    if (feed.connected &&
        _plan.topics.every((t) => !t.startsWith('operator:') || _gone.contains(t) || _delivered.contains(t))) {
      return true;
    }
    final at = feed.startedAt;
    return feed.running && at != null && clock().difference(at) < connectGrace;
  }

  static const connectGrace = Duration(minutes: 1);

  /// The trips of route [routeId] as the engine last told them, while its
  /// topic delivers (the route is watched); else empty.
  ///
  /// Of an imported route also what a refresh read a moment ago.
  List<Json> routeViews(String routeId) => isImportedId(routeId)
      ? _publisher.views(routeId, clock(), streaming: streaming(LiveTarget.route(routeId)))
      : [
          if (streaming(LiveTarget.route(routeId)))
            for (final id in _streamListed[routeId] ?? const <String>{}) ?_streamViews[id]?.view,
        ];

  /// The runs of imported routes with their publishers' live data
  /// (server#47).
  final PublisherRuns _publisher = PublisherRuns();

  /// What the publisher of the imported route [routeId] tells riders now
  /// (server#91).
  List<PublisherNotice> routeNotices(String routeId) =>
      _publisher.notices(routeId, clock(), streaming: streaming(LiveTarget.route(routeId)));

  /// Those runs as trips of [catalog] now.
  List<TripInstance> publisherInstances(Catalog catalog) =>
      _publisher.instances(catalog, clock(), streaming: (id) => streaming(LiveTarget.route(id)));

  /// The trips a route topic listed last (every trip of the route, as the
  /// engine shows them), by route id.
  final Map<String, Set<String>> _streamListed = {};

  /// Routes the engine answered `404` for, already reported once
  /// ([EngineRound.gone]); forgotten when it answers again.
  final Set<String> _goneRoutes = {};

  /// Forgets the stream's last view of [tripId] (the stream no longer
  /// lists the trip: it ended), so it is not laid over Supabase's state.
  void forgetView(String tripId) => _streamViews.remove(tripId);

  /// Whether [tripId] is unknown for the first time (a refresh of the
  /// trips is asked once per trip).
  bool firstUnknown(String tripId) => _unknownTrips.add(tripId);

  bool get _inBackground => WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused;

  /// Streams [target] while the returned watch is open (a route or trip
  /// screen): it goes first on the stream. Nothing without an engine.
  ///
  /// A screen another screen covers says so ([LiveWatch.covered]); after
  /// [coverGrace] its target leaves the stream (rider-app#143), unless the
  /// device's routes and trips carry it anyway. Back on top it is streamed
  /// again at once.
  LiveWatch watch(LiveTarget target) {
    if (engine == null) return LiveWatch._(() {});
    final entry = _Screen(target);
    _screens.add(entry);
    _replan();
    return LiveWatch._(
      () {
        if (!_screens.remove(entry)) return;
        entry.timer?.cancel();
        _replan();
      },
      onCovered: (covered) {
        if (!_screens.contains(entry)) return;
        if (!covered) {
          entry.timer?.cancel();
          entry.timer = null;
          if (entry.hidden) {
            entry.hidden = false;
            _replan();
          }
          return;
        }
        if (entry.hidden || entry.timer != null) return;
        entry.timer = Timer(coverGrace, () {
          entry.timer = null;
          entry.hidden = true;
          _replan();
        });
      },
    );
  }

  /// How long a covered screen keeps its topic: going one screen deeper and
  /// back again does not open a new stream twice.
  static const coverGrace = Duration(minutes: 1);

  /// The device's routes, trips and operators changed (after a refresh).
  void update(Catalog catalog, List<TripInstance> instances) {
    if (engine == null) return;
    _followed = followedTargets(catalog, instances);
    _known = {for (final r in catalog.routes) r.id};
    // Imported operators have no versions: their topic would be gone.
    _operators = CatalogUpdates.officeOperators(catalog.json);
    _replan();
  }

  /// The routes and trips of [catalog] by priority, after the screens: the
  /// routes of follows, live trips followed, live trips the routes do not
  /// cover (tours), then the other routes. Not trips that are over. Of the
  /// imported routes only followed ones whose publisher has live data
  /// (server#47): the engine reads a publisher only while someone looks.
  static List<LiveTarget> followedTargets(Catalog catalog, List<TripInstance> instances) {
    final routeIds = {for (final r in catalog.routes) r.id};
    final followedRoutes = <String>{};
    final followedTrips = <String>{};
    for (final s in catalog.subscriptions) {
      if (s.tripInstanceId case final id?) {
        followedTrips.add(id);
      } else if (s.stopId case final stopId?) {
        for (final r in catalog.routesAt(stopId)) {
          if (s.isTeam || s.coversRoute(r.id, catalog)) followedRoutes.add(r.id);
        }
      }
    }
    final over = {
      for (final i in instances)
        if (i.status == TripStatus.completed || i.status == TripStatus.cancelled) i.id,
    };
    final tours = [
      for (final i in instances)
        if (askedByTrip(i.json, routeIds) && !over.contains(i.id)) i.id,
    ];
    return [
      for (final id in followedRoutes)
        if (!isImportedId(id) || _publisherTells(catalog, id)) LiveTarget.route(id),
      for (final id in followedTrips)
        if (!over.contains(id) && tours.contains(id)) LiveTarget.trip(id),
      for (final id in tours) LiveTarget.trip(id),
      for (final r in catalog.routes)
        if (!isImportedId(r.id)) LiveTarget.route(r.id),
    ];
  }

  static bool _publisherTells(Catalog catalog, String routeId) =>
      catalog.operator(catalog.route(routeId)?.operatorId ?? '')?.publisherRealtime ?? false;

  void _replan({bool force = false}) {
    final plan = planTopics(
      targets: [
        for (final s in _screens.reversed)
          if (!s.hidden) s.target,
        ..._followed,
      ],
      operators: _operators,
      skip: _gone,
      search: onSearch != null && !_noSearch,
    );
    final changed = !plan.sameAs(_plan);
    _plan = plan;
    if (!changed && !force) return;
    // Asked for again later, a topic counts once it delivers again.
    _delivered.removeWhere((t) => (t.startsWith('route:') || t.startsWith('trip:')) && !plan.topics.contains(t));
    final routes = [
      for (final t in plan.targets)
        if (t.isRoute) t.id,
    ];
    _streamListed.removeWhere((id, trips) {
      if (routes.contains(id)) return false;
      if (_foreign(id)) trips.forEach(_streamViews.remove);
      return true;
    });
    _channels?.setRoutes(routes);
    final feed = _feed;
    if (feed == null) return;
    final topics = _streamTopics(plan);
    // Only topics the engine already dropped left the list: the stream
    // goes on as it is.
    final live = [
      for (final t in feed.topics)
        if (!_gone.contains(t)) t,
    ];
    if (live.length == topics.length && live.toSet().containsAll(topics)) return;
    feed.setTopics(topics);
  }

  /// Signed in and showing data: the stream opens (in the foreground).
  void open() {
    _open = true;
    if (_inBackground) return;
    _channels?.start();
    // The routes left the stream's list if the channels are on now.
    _replan(force: true);
    _feed?.start();
  }

  /// Back in the foreground: the stream again, with the topics the engine
  /// dropped asked once more.
  void resume() {
    if (!_open) return;
    _gone.clear();
    _noSearch = false;
    _channels?.start();
    _replan(force: true);
    _feed?.start();
  }

  /// In the background: no stream (FCM stays for alerts).
  void pause() {
    _channels?.pause();
    _feed?.pause();
  }

  /// Closes the stream and forgets the stream views and unknown trips
  /// ("delete my data", dispose).
  void clear() {
    _open = false;
    _channels?.pause();
    _channels?.setRoutes(const []);
    _feed?.pause();
    _feed?.setTopics(const []);
    for (final s in _screens) {
      s.timer?.cancel();
    }
    _screens.clear();
    _followed = const [];
    _known = null;
    _operators = const [];
    _plan = TopicPlan.empty;
    _gone.clear();
    _streamListed.clear();
    _goneRoutes.clear();
    _streamViews.clear();
    _publisher.clear(clock());
    _unknownTrips.clear();
  }

  void _onEvent(LiveStreamEvent event) {
    switch (event) {
      case LiveStreamData(:final trips, :final topic, :final partial, :final removed, :final notices):
        if (topic != null) _delivered.add(topic);
        if (topic != null && topic.startsWith('route:')) {
          final routeId = _routeOf(topic);
          if (isImportedId(topic.substring('route:'.length))) {
            // A route that just left the plan: nobody shows it.
            if (routeId == null) return;
            final now = clock();
            partial
                ? _publisher.merge(routeId, trips, removed, now, notices: notices)
                : _publisher.replace(routeId, trips, now, notices: notices ?? const []);
            onPublisher?.call();
            return;
          }
          if (routeId != null) {
            final ids = {
              for (final v in trips)
                if (v['id'] is String) v['id'] as String,
            };
            // A partial message has only the trips that changed, and those
            // that left the view (server#224).
            final before = _streamListed[routeId] ?? const <String>{};
            _streamListed[routeId] = partial ? ({...?_streamListed[routeId], ...ids}..removeAll(removed)) : ids;
            if (_foreign(routeId)) {
              final now = clock();
              for (final v in trips) {
                if (v['id'] case final String id) _streamViews[id] = (view: v, at: now);
              }
              before.difference(_streamListed[routeId]!).forEach(_streamViews.remove);
              onWatched?.call(trips);
              return;
            }
          }
        }
        onData(trips);
      case LiveStreamOperator(:final operatorId, :final versions):
        _delivered.add('operator:${operatorId.toLowerCase()}');
        onOperator?.call(operatorId, versions);
      case LiveStreamSearch(:final catalogue):
        onSearch?.call(catalogue);
      case LiveStreamMe(:final hashes):
        onMe?.call(hashes);
      case LiveStreamGone(:final topic, :final reason):
        // Not visible any more, or the trip is over: dropped from the
        // stream; the catalog (or the trips) are read again.
        _gone.add(topic);
        final routeId = _routeOf(topic);
        // No live data for an imported route: its timetable stays, and
        // nothing has to be read again.
        if (topic.startsWith('route:') && isImportedId(topic.substring('route:'.length))) {
          if (routeId != null) _publisher.forget(routeId, clock());
          onPublisher?.call();
          return;
        }
        if (routeId != null) {
          final before = _streamListed.remove(routeId);
          // Its 404 on the live poll must not read the catalog once more.
          _goneRoutes.add(routeId);
          // Not one of the device's: nothing to read again.
          if (_foreign(routeId)) {
            before?.forEach(_streamViews.remove);
            onWatched?.call(const []);
            return;
          }
        }
        if (topic != 'search') onGone(reason);
      case LiveStreamEnd(:final reason):
        onGone(reason);
      case LiveStreamRetry():
        break;
    }
  }

  /// The route id of a `route:` topic on the stream.
  String? _routeOf(String topic) {
    for (final t in _plan.targets) {
      if (t.isRoute && t.topic == topic) return t.id;
    }
    return null;
  }

  /// The latest trip views from streams, so a refresh that read the engine
  /// earlier (or could not reach it) does not roll them back.
  final Map<String, ({Json view, DateTime at})> _streamViews = {};

  /// Stream views at most this old stand in for a failed engine request.
  static const _streamViewMaxAge = Duration(minutes: 2);

  /// Trip ids a stream reported that the app does not know yet (a trip
  /// just started), already asked for with a refresh.
  final Set<String> _unknownTrips = {};

  /// [instances] with the trip views a stream delivered at [now] laid over
  /// them, and whether a trip unknown so far came (it loads with one
  /// refresh). The views are remembered for the next refresh.
  (List<TripInstance>, bool) apply(List<Json> views, List<TripInstance> instances, DateTime now) {
    final byId = {for (final v in views) if (v['id'] is String) v['id'] as String: v};
    for (final e in byId.entries) {
      _streamViews[e.key] = (view: e.value, at: now);
    }
    final known = {for (final i in instances) i.id};
    final unknown = byId.keys.where((id) => !known.contains(id) && _unknownTrips.add(id)).toList();
    return (
      [
        for (final i in instances)
          if (byId[i.id] case final v?) TripInstance(overlayLiveTrip(i.json, v, receivedAt: now)) else i,
      ],
      unknown.isNotEmpty,
    );
  }

  /// Asks the engine for the live state of [rows] (trip instances from
  /// Supabase): one request per route (`ETag`, so mostly `304`) and one per
  /// live trip without a route pattern that is not over. Routes and trips
  /// whose stream is connected are not asked (the stream has their state).
  /// Without an engine every route and trip counts as failed: Supabase has
  /// their live state.
  Future<EngineRound> ask(Catalog next, List<Json> rows) async {
    final engine = this.engine;
    final round = EngineRound(clock());
    final routes = [
      // Imported routes have no trips in the database ([_publisherTargets]).
      for (final r in next.routes)
        if (!isImportedId(r.id)) r.id,
    ];
    final routeIds = {for (final r in next.routes) r.id};
    final trips = [
      // Live trips the route requests do not cover: without a pattern, or
      // on a route the device reaches only through the trip's audience.
      for (final t in rows)
        if (askedByTrip(t, routeIds) && t['status'] != 'completed' && t['status'] != 'cancelled') t['id'] as String,
    ];
    if (engine == null) {
      round.failedRoutes.addAll(routes);
      round.failedTrips.addAll(trips);
      return round;
    }
    final known = {for (final t in rows) t['id']};
    Future<void> ask(Future<void> Function() body, void Function() failed) async {
      try {
        await body();
      } on EngineUnavailable catch (e) {
        debugPrint('Live API: $e');
        failed();
      } catch (e) {
        debugPrint('Live API failed: $e');
        failed();
      }
    }

    await Future.wait([
      for (final target in _publisherTargets(next))
        if (!streaming(target) && !gone(target))
          // A failure changes nothing: the last state counts a little longer,
          // then the timetable.
          ask(() async {
            final asked = clock();
            final route = await engine.route(target.id);
            round.reached = true;
            route == null
                ? _publisher.forget(target.id, clock())
                : _publisher.replace(target.id, route.trips, clock(), asked: asked, notices: route.notices);
          }, () {}),
      for (final id in routes)
        // Dropped by the stream (`gone`): not visible to the engine, so not
        // asked; Supabase decides until the catalog says otherwise.
        if (_gone.contains(LiveTarget.route(id).topic))
          Future(() => round.failedRoutes.add(id))
        else if (streaming(LiveTarget.route(id)))
          Future(() {
            round.streamedRoutes.add(id);
            round.listed[id] = _streamListed[id] ?? const {};
          })
        else
          ask(() async {
            final route = await engine.route(id);
            round.reached = true;
            // Not (or no longer) visible to the engine: Supabase decides,
            // and the catalog is read once (access lost, e.g. a membership
            // revoked).
            if (route == null) {
              round.failedRoutes.add(id);
              if (_goneRoutes.add(id)) round.gone = true;
              return;
            }
            _goneRoutes.remove(id);
            final listed = round.listed[id] = <String>{};
            for (final t in route.trips) {
              if (t['id'] is! String) continue;
              final tripId = t['id'] as String;
              listed.add(tripId);
              round.views[tripId] = t;
              // A trip the app does not know yet (just created): it
              // loads with the trips once.
              if (!known.contains(tripId) && _unknownTrips.add(tripId)) round.unknown = true;
            }
          }, () => round.failedRoutes.add(id)),
      for (final id in trips)
        if (streaming(LiveTarget.trip(id)))
          Future(() => round.streamedTrips.add(id))
        else
          ask(() async {
            final v = await engine.trip(id);
            round.reached = true;
            if (v == null) {
              round.failedTrips.add(id);
            } else {
              round.views[id] = v;
            }
          }, () => round.failedTrips.add(id)),
    ]);
    return round;
  }

  /// The imported routes worth asking the engine for: those on screen, and
  /// the followed ones of [catalog] whose publisher has live data.
  Set<LiveTarget> _publisherTargets(Catalog catalog) => {
    for (final s in _screens)
      if (!s.hidden) s.target,
    ...followedTargets(catalog, const []),
  }.where((t) => t.isRoute && isImportedId(t.id)).toSet();

  /// Whether [row]'s live state is asked by trip, not with its route.
  static bool askedByTrip(Json row, Set<String> routeIds) =>
      row['kind'] == 'live' && (row['pattern_id'] == null || !routeIds.contains(row['route_id']));

  /// [row] with the newest live state of [round].
  Json overlay(Json row, EngineRound round) =>
      _overlay(row, round.views[row['id']], started: round.started, now: clock());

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
}

/// What the engine answered in one refresh ([LiveStreams.ask]).
class EngineRound {
  EngineRound(this.started);

  /// When the requests started.
  final DateTime started;

  /// Trip views by trip instance id.
  final Map<String, Json> views = {};

  /// The trips the engine lists now per route, from its answer or from the
  /// route's connected stream: every trip of the route it shows (today's
  /// and running ones). A trip shown as running that is not listed has
  /// ended.
  final Map<String, Set<String>> listed = {};

  /// The engine answered at least one request (the network works).
  bool reached = false;

  /// The engine answered `404` for a route the catalog has, the first time:
  /// the catalog should be read again.
  bool gone = false;

  /// Routes and trips the engine did not answer for (not reachable, not
  /// configured, or not shown): Supabase has their live state.
  final Set<String> failedRoutes = {};
  final Set<String> failedTrips = {};

  /// Routes and trips with a connected stream, not asked.
  final Set<String> streamedRoutes = {};
  final Set<String> streamedTrips = {};

  /// The engine named a trip the app does not know yet.
  bool unknown = false;
}

/// An open Live API stream (`AppState.watch`); [cancel] closes it.
class LiveWatch {
  LiveWatch._(this._cancel, {this._onCovered});

  /// Watches nothing (an imported route whose publisher has no live data).
  LiveWatch.none() : _cancel = _noop, _onCovered = null;
  static void _noop() {}

  final void Function() _cancel;
  final void Function(bool covered)? _onCovered;
  void cancel() => _cancel();

  /// The screen is covered by another one (true) or on top again (false).
  void covered(bool covered) => _onCovered?.call(covered);
}

/// A screen's watch: its target, and whether it is left out while covered.
class _Screen {
  _Screen(this.target);

  final LiveTarget target;

  /// Covered for longer than [LiveStreams.coverGrace].
  bool hidden = false;

  /// Runs while the screen is covered, until it is hidden.
  Timer? timer;
}
