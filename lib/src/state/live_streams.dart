import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/live_api.dart';
import '../data/models.dart';
import 'live_feed.dart';

/// The engine's live state: Live API streams while a route or trip screen
/// is open, and the live state laid over the trips on every refresh. Part
/// of `AppState` (rider-app#130).
class LiveStreams {
  LiveStreams({required this.engine, required this.clock, required this.onData, required this.onGone});

  /// The engine's Live API (null: not configured).
  final EngineLive? engine;
  final DateTime Function() clock;

  /// Trip views a stream delivered.
  final void Function(List<Json> views) onData;

  /// A stream's target is not visible any more, or the trip is over.
  final void Function() onGone;

  final Map<LiveTarget, ({LiveFeed feed, int users})> _feeds = {};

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
        onData: onData,
        onGone: (_) {
          // Not visible any more, or the trip is over: no stream until a
          // screen opens it again (after a refresh shows it again).
          if (identical(_feeds[target]?.feed, feed)) _feeds.remove(target);
          onGone();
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

  /// [rows] (trip instances from Supabase) with the engine's live state:
  /// one request per route (`ETag`, so mostly `304`) and one per live trip
  /// without a route pattern that is not over. A route or trip the engine
  /// does not answer for keeps the Supabase data (fallback).
  Future<List<Json>> withEngine(Catalog next, List<Json> rows) async {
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
}

/// An open Live API stream (`AppState.streams`); [cancel] closes it.
class LiveWatch {
  LiveWatch._(this._cancel);

  /// Watches nothing (an imported route has no live data).
  LiveWatch.none() : _cancel = _noop;
  static void _noop() {}

  final void Function() _cancel;
  void cancel() => _cancel();
}
