import 'dart:async';

import '../data/api.dart' show LimitException;
import '../data/models.dart';
import '../data/route_editions.dart';
import 'app_state.dart';
import 'follow_queue.dart';

/// Following stops: saving, ending and leaving follows, each followed by a
/// refresh. Part of [AppState] (rider-app#130).
class FollowActions {
  FollowActions(this.app);

  final AppState app;

  /// Changes wait here until they are sent (rider-app#174).
  late final queue = FollowQueue(
    api: app.api,
    read: () => app.store.followQueue,
    write: app.store.setFollowQueue,
    onSent: () => unawaited(app.reload()),
    onMoved: () => unawaited(send()),
    onRefused: _onRefused,
    onChanged: app.followsChanged,
  );

  /// How long a screen waits for the server's answer after a change; then
  /// it closes and the change goes on by itself.
  static const answerWait = Duration(seconds: 3);

  /// A change was refused after its screen was closed: home says so until
  /// the rider closes it, also after a restart.
  bool get refused => app.store.followRefusal != null;

  /// The server's limit that a refused change ran into, or null.
  LimitException? get refusedLimit {
    final parts = app.store.followRefusal?.split(':') ?? const [];
    return parts.length == 2 ? LimitException(parts[0], max: int.tryParse(parts[1])) : null;
  }

  void _onRefused(Object error, Subscription? follow) {
    // For a bus that has left by now there is nothing to try again.
    final day = follow?.schedule.date;
    final over = day != null && app.clock().toUtc().difference(day) > const Duration(days: 1);
    final trip = follow != null && follow.isLive ? app.liveTrip(follow.tripInstanceId!) : null;
    final gone = switch (trip?.status) {
      TripStatus.planned || TripStatus.active => false,
      _ => follow?.isLive ?? false,
    };
    if (over || gone) return;
    unawaited(
      app.store.setFollowRefusal(switch (error) {
        LimitException(:final key, :final max) => '$key:${max ?? ''}',
        _ => 'refused',
      }),
    );
  }

  void refusedSeen() {
    unawaited(app.store.setFollowRefusal(null));
    app.followsChanged();
  }

  /// The last change the rider made is not sent yet.
  bool waiting = false;

  /// Sends what waits, when that is possible.
  Future<void> send() => app.canSend && queue.hasWaiting ? queue.send() : Future.value();

  void clear() {
    queue.clear();
    waiting = false;
  }

  /// Sends the changes [made] since [mark]; fails with the server's refusal of one of
  /// them if it comes soon.
  Future<void> _sent(int mark, List<Future<void>> made) async {
    waiting = true;
    if (!app.canSend) return queue.leave();
    unawaited(send());
    await Future.wait(made).timeout(
      answerWait,
      onTimeout: () {
        queue.leave();
        return const [];
      },
    );
    waiting = queue.waitingSince(mark);
  }

  /// Removes a public route added from a link, with the stops followed on it
  /// (a followed stop would keep the route on this phone).
  Future<void> leavePublicRoute(BusRoute route) async {
    final api = app.api;
    // The route first: if that fails, the followed stops are still there.
    // If a stop fails afterwards, the route still shows and Remove finishes
    // the job.
    // All editions of the line that were added (#233).
    final editions = app.catalog.editionsOf(route.id);
    for (final id in editions) {
      if (id == route.id || app.catalog.publicRouteIds.contains(id)) await api.leavePublicRoute(id);
    }
    // A follow that covers only this route goes; one that also covers
    // other routes keeps them.
    // This catalog, not the one each save refreshes (it may lack the route).
    final known = app.catalog;
    final mark = queue.mark;
    final made = <Future<void>>[];
    for (final s in known.subscriptions) {
      if (s.id == null || s.isLive) continue;
      if (s.scope == FollowScope.routes && s.routeIds.any(editions.contains)) {
        final rest = [
          for (final r in s.routeIds)
            if (!editions.contains(r)) r,
        ];
        if (rest.isEmpty) {
          made.add(queue.remove(s.id!));
        } else {
          made.add(_replace(s.copyWith(routeIds: rest), s.id!));
        }
      } else if (s.scope == FollowScope.trip && editions.contains(known.routeOfTrip(s.tripId!)?.id)) {
        made.add(queue.remove(s.id!));
      } else if (s.scope == FollowScope.anyRoute && known.routesAt(s.stopId!).every((r) => editions.contains(r.id))) {
        made.add(queue.remove(s.id!));
      }
    }
    await _sent(mark, made);
    await app.refresh();
  }

  /// Follows a stop or changes its alert settings. [previous] is the follow
  /// being edited: if what it follows changed (routes, departure), a new
  /// follow takes its place in one step, so the rider never ends up with
  /// neither or both. Shown at once; sent now, or when there is signal.
  /// Returns true when this was a new follow (time to ask for notification
  /// permission).
  Future<bool> save(Subscription s, {Subscription? previous}) async {
    final catalog = app.catalog;
    final old = previous ?? (s.id == null ? null : catalog.subscriptions.where((f) => f.id == s.id).firstOrNull);
    final mark = queue.mark;
    final made = <Future<void>>[];
    final ends = _covering(s);
    final isNew = s.id == null && old == null;
    if (old?.id != null && !old!.sameTarget(s)) {
      // A follow of this trip's stop that is already there takes the
      // settings (one per planned stop on the server).
      final twin = s.isLive ? catalog.liveSubscriptionFor(s.tripInstanceId!, s.stopSequence!) : null;
      if (twin?.id != null) {
        made.add(queue.settings(s.copyWith(id: twin!.id), ends: [old.id!]));
      } else {
        made.add(_replace(s, old.id!, ends: ends));
      }
    } else if (s.id == null) {
      made.add(queue.create(s.copyWith(id: newFollowId()), ends: ends));
    } else {
      made.add(queue.settings(s, ends: ends));
    }
    await _sent(mark, made);
    return isNew;
  }

  Future<void> _replace(Subscription s, String old, {List<String> ends = const []}) =>
      queue.create(s.copyWith(id: newFollowId()), replaces: old, ends: [
        for (final id in ends)
          if (id != old) id,
      ]);

  /// Once a team follow is saved, the rider's follows of single trips of
  /// the team at the same stop go, so the bus does not alert twice.
  List<String> _covering(Subscription team) {
    if (!team.isTeam) return const [];
    return [
      for (final f in app.catalog.subscriptions)
        if (f.id != null && f.isLive && _covered(f, team)) f.id!,
    ];
  }

  bool _covered(Subscription f, Subscription team) {
    final trip = app.liveTrip(f.tripInstanceId!);
    return trip != null &&
        trip.audienceIds.contains(team.audienceId) &&
        trip.plannedStopAt(f.stopSequence!)?.stopId == team.stopId;
  }

  Future<void> unfollow(Subscription s) async {
    final mark = queue.mark;
    if (s.id != null) await _sent(mark, [queue.remove(s.id!)]);
  }

  /// The rider closed the note that a follow ended or was narrowed.
  Future<void> dismissNotice(FollowNotice n) => _sent(queue.mark, [queue.closeNotice(n.id)]);

  Future<void> leaveOperator(String operatorId) async {
    await app.api.leaveOperator(operatorId);
    queue.forgetOperator(operatorId);
    await app.refresh();
  }
}
