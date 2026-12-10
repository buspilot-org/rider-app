import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/live_api.dart';
import '../data/models.dart';
import 'live_feed.dart';

/// The engine's live state: Live API streams while a route or trip screen
/// is open, and the live state laid over the trips on every refresh. Part
/// of `AppState` (rider-app#130). A route or trip whose stream delivers is
/// not asked again by the periodic refresh (rider-app#140).
class LiveStreams {
  LiveStreams({required this.engine, required this.clock, required this.onData, required this.onGone});

  /// The engine's Live API (null: not configured).
  final EngineLive? engine;
  final DateTime Function() clock;

  /// Trip views a stream delivered.
  final void Function(List<Json> views) onData;

  /// A stream's target is not visible any more (`not_found`), or the trip
  /// is over (`trip_ended`).
  final void Function(String reason) onGone;

  final Map<LiveTarget, ({LiveFeed feed, int users})> _feeds = {};

  /// Targets whose stream is connected and delivers now.
  final Set<LiveTarget> _connected = {};

  /// Whether [target]'s stream is connected: its live state comes from the
  /// stream, a refresh does not ask the engine for it.
  bool streaming(LiveTarget target) => _connected.contains(target);

  /// The trips a route stream listed last (every trip of the route, as the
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
        onData: (views) {
          if (target.isRoute && identical(_feeds[target]?.feed, feed)) {
            _streamListed[target.id] = {
              for (final v in views)
                if (v['id'] is String) v['id'] as String,
            };
          }
          onData(views);
        },
        onConnected: (connected) {
          if (!identical(_feeds[target]?.feed, feed)) return;
          connected ? _connected.add(target) : _connected.remove(target);
        },
        onGone: (reason) {
          // Not visible any more, or the trip is over: no stream until a
          // screen opens it again (after a refresh shows it again).
          if (identical(_feeds[target]?.feed, feed)) {
            _feeds.remove(target);
            _connected.remove(target);
            _streamListed.remove(target.id);
          }
          onGone(reason);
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
        _connected.remove(target);
        if (target.isRoute) _streamListed.remove(target.id);
      } else {
        _feeds[target] = (feed: e.feed, users: e.users - 1);
      }
    });
  }

  /// Back in the foreground: the open streams again.
  void resume() {
    for (final f in _feeds.values) {
      f.feed.start();
    }
  }

  /// In the background: no open streams.
  void pause() {
    for (final f in _feeds.values) {
      f.feed.pause();
    }
  }

  /// Closes every stream and forgets the stream views and unknown trips
  /// ("delete my data", dispose).
  void clear() {
    for (final f in _feeds.values) {
      f.feed.stop();
    }
    _feeds.clear();
    _connected.clear();
    _streamListed.clear();
    _goneRoutes.clear();
    _streamViews.clear();
    _unknownTrips.clear();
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
      // Imported routes have no buses (timetables only).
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
      for (final id in routes)
        if (streaming(LiveTarget.route(id)))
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
  LiveWatch._(this._cancel);

  /// Watches nothing (an imported route has no live data).
  LiveWatch.none() : _cancel = _noop;
  static void _noop() {}

  final void Function() _cancel;
  void cancel() => _cancel();
}
