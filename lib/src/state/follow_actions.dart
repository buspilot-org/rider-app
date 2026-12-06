import '../data/models.dart';
import 'app_state.dart';

/// Following stops: saving, ending and leaving follows, each followed by a
/// refresh. Part of [AppState] (rider-app#130).
class FollowActions {
  FollowActions(this.app);

  final AppState app;

  /// Removes a public route added from a link, with the stops followed on it
  /// (a followed stop would keep the route on this phone).
  Future<void> leavePublicRoute(BusRoute route) async {
    final api = app.api;
    // The route first: if that fails, the followed stops are still there.
    // If a stop fails afterwards, the route still shows and Remove finishes
    // the job.
    await api.leavePublicRoute(route.id);
    // A follow that covers only this route goes; one that also covers
    // other routes keeps them.
    // This catalog, not the one each save refreshes (it may lack the route).
    final known = app.catalog;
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
          await app.saveSubscription(s.copyWith(routeIds: rest));
        }
      } else if (s.scope == FollowScope.trip && known.routeOfTrip(s.tripId!)?.id == route.id) {
        await api.deleteSubscription(s.id!);
      } else if (s.scope == FollowScope.anyRoute && known.routesAt(s.stopId!).every((r) => r.id == route.id)) {
        await api.deleteSubscription(s.id!);
      }
    }
    await app.refresh();
  }

  /// Follows a stop or changes its alert settings. [previous] is the follow
  /// being edited: if what it follows changed (routes, departure), the new
  /// follow is made first and then the old one removed, so the rider never
  /// ends up with neither. Returns true when this was a new follow (time to
  /// ask for notification permission).
  Future<bool> save(Subscription s, {Subscription? previous}) async {
    final api = app.api;
    final catalog = app.catalog;
    final old = previous ?? (s.id == null ? null : catalog.subscriptions.where((f) => f.id == s.id).firstOrNull);
    if (old?.id != null && !old!.sameTarget(s)) {
      // A follow of this trip's stop that is already there takes the
      // settings (one per planned stop on the server).
      final twin = s.isLive ? catalog.liveSubscriptionFor(s.tripInstanceId!, s.stopSequence!) : null;
      if (twin?.id != null) {
        await api.saveSubscription(s.copyWith(id: twin!.id));
        await api.deleteSubscription(old.id!);
        await app.refresh();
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
      await app.refresh();
      return false;
    }
    final isNew = s.id == null;
    await api.saveSubscription(s);
    await _endCoveredLiveFollows(s);
    await app.refresh();
    return isNew;
  }

  /// After a team follow is saved: the rider's follows of single trips of
  /// the team at the same stop go, so the bus does not alert twice.
  Future<void> _endCoveredLiveFollows(Subscription team) async {
    if (!team.isTeam) return;
    for (final f in app.catalog.subscriptions) {
      if (f.id == null || !f.isLive) continue;
      final trip = app.liveTrip(f.tripInstanceId!);
      if (trip == null || !trip.audienceIds.contains(team.audienceId)) continue;
      if (trip.plannedStopAt(f.stopSequence!)?.stopId == team.stopId) await app.api.deleteSubscription(f.id!);
    }
  }

  Future<void> unfollow(Subscription s) async {
    if (s.id != null) await app.api.deleteSubscription(s.id!);
    await app.refresh();
  }

  /// The rider closed the note that a follow ended or was narrowed.
  Future<void> dismissNotice(FollowNotice n) async {
    await app.api.dismissFollowNotice(n.id);
    await app.refresh();
  }

  Future<void> leaveOperator(String operatorId) async {
    await app.api.leaveOperator(operatorId);
    await app.refresh();
  }
}
