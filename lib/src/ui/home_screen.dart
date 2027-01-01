import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../area/area_places.dart';
import '../data/any_order.dart';
import '../data/arrivals.dart';
import '../data/models.dart';
import '../data/pattern_dates.dart';
import '../data/route_editions.dart';
import '../state/app_state.dart';
import 'alert_settings_screen.dart';
import 'beta_note.dart';
import 'calendar_screen.dart';
import 'find/find_widgets.dart';
import 'find/stop_departures_screen.dart';
import 'follow_text.dart';
import 'foreground_ticker.dart';
import 'join_screen.dart';
import 'live_trip_screen.dart';
import 'news_screen.dart';
import 'page_width.dart';
import 'public_link_screen.dart';
import 'route_link.dart';
import 'route_screen.dart';
import 'settings_screen.dart';
import 'stop_card.dart';
import 'update_notice.dart';
import 'widgets.dart';

/// Refreshes the live state every [interval] while the screen is shown and
/// the app is in the foreground ([AppState.poll]): from the engine, except
/// for routes and trips whose stream delivers; the catalog only when it is
/// old (rider-app#140). The timer stops while the screen is covered or the
/// app is in the background (rider-app#143); back on top, the screen
/// refreshes at once if a refresh was missed.
mixin Polling<T extends StatefulWidget> on State<T> {
  late final ForegroundTicker _ticker;
  Duration get interval => const Duration(seconds: 30);

  /// The screen is on top (not covered by another one).
  bool _onTop = true;

  /// The screen was covered by another one (true) or is on top again.
  void coveredChanged(bool covered) {}

  @override
  void initState() {
    super.initState();
    _ticker = ForegroundTicker(
      interval: interval,
      clock: AppScope.read(context).clock,
      // The app refreshes by itself when it returns (AppState.resumed).
      catchUpOnResume: false,
      onTick: () {
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (mounted && (lifecycle == null || lifecycle == AppLifecycleState.resumed)) {
          AppScope.read(context).poll();
        }
      },
    )..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    if (onTop == _onTop) return;
    _onTop = onTop;
    _ticker.current = onTop;
    coveredChanged(!onTop);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with Polling {
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final catalog = state.catalog;
    final now = state.clock();
    final unread = state.news.unreadPosts;

    final cards = <StopCard>[];
    // Followed stops of live trips that are no longer shown (ended, or no
    // longer visible to this device): the server keeps the subscription
    // (and its mini map place), so offer to unfollow. Not while the data is
    // stale: the trip may just be missing from an old cache.
    final stale = !state.liveFresh;
    final ended = <Subscription>[];
    for (final sub in catalog.subscriptions) {
      if (sub.isTeam) {
        final card = _teamCard(context, state, sub, now);
        if (card != null) cards.add(card);
      } else if (sub.stopId case final stopId? when !sub.isLive) {
        final card = _followCard(context, state, sub, stopId, now);
        if (card != null) cards.add(card);
      } else if (sub.tripInstanceId case final tripId?) {
        // A stop of a live trip: shown while the trip is.
        final trip = state.liveTrip(tripId);
        if (trip == null || trip.operatorId == null) {
          if (!stale) ended.add(sub);
          continue;
        }
        final visit = liveVisitAt(trip, sub.stopSequence!, now);
        final sequence = sub.stopSequence!;
        cards.add(StopCard(
          key: ValueKey('$tripId:$sequence'),
          subscription: sub,
          operatorId: trip.operatorId!,
          route: trip.routeId == null ? null : catalog.route(trip.routeId!),
          stopName: trip.plannedStopAt(sequence)?.stopName.resolve(context.lang) ?? '',
          tripTitle: liveTripTitle(context, trip),
          next: NextArrival(next: visit, visits: [?visit]),
          now: now,
          onOpen: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => LiveTripScreen(
                tripInstanceId: trip.id,
                highlightSequence: sequence,
              ),
            ),
          ),
        ));
      }
    }
    // Soonest first; stops without a bus today last.
    cards.sort((a, b) {
      final ta = _sortTime(a.next.next);
      final tb = _sortTime(b.next.next);
      if (ta == null && tb == null) return 0;
      if (ta == null) return 1;
      if (tb == null) return -1;
      return ta.compareTo(tb);
    });

    final liveTrips = state.liveTrips;
    // Routes, or only live trips (an operator's tour without a route).
    final hasRoutes = catalog.routes.isNotEmpty || liveTrips.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandMark(),
            const SizedBox(width: 8),
            Flexible(child: Text(l.appTitle, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: l.newsTitle,
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text('$unread'),
              child: const Icon(Icons.campaign_outlined),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const NewsScreen()),
            ),
          ),
          IconButton(
            tooltip: l.calendarTitle,
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: hasRoutes
                ? () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const CalendarScreen()),
                  )
                : null,
          ),
          IconButton(
            tooltip: l.settingsTitle,
            icon: NewerBuildDot(show: state.version.newerBuildInStore, child: const Icon(Icons.settings_outlined)),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: state.refresh,
        child: PageListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            if (state.version.updateAvailable) const UpdateNotice(),
            const BetaNote(),
            const UpdatedLine(),
            // Once there are timetables to search: never a card that cannot be used.
            if (state.areas.available) const FindCard(),
            // Also without any route: it may have been the only follow.
            if (state.follows.refused)
              Card(
                key: const ValueKey('follow-refused'),
                child: ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Semantics(
                    liveRegion: true,
                    child: Text(switch (state.follows.refusedLimit) {
                      final limit? => limitMessage(l, limit),
                      null => l.followRefused,
                    }),
                  ),
                  trailing: TextButton(onPressed: state.follows.refusedSeen, child: Text(l.noticeClose)),
                ),
              ),
            if (!hasRoutes) const _EmptyState(),
            if (hasRoutes) ...[
              _Header(l.myStops),
              for (final n in catalog.followNotices) _FollowNoticeCard(key: ValueKey('notice-${n.id}'), notice: n),
              if (cards.isEmpty && ended.isEmpty && catalog.followNotices.isEmpty)
                _HintCard(title: l.homeNoStopsTitle, body: l.homeNoStopsBody),
              ...cards,
              for (final sub in ended)
                _EndedLiveFollow(
                  key: ValueKey('ended-${sub.tripInstanceId}:${sub.stopSequence}'),
                  subscription: sub,
                ),
              if (liveTrips.isNotEmpty) ...[
                _Header(l.liveTripsHeader),
                for (final t in liveTrips) _LiveTripTile(trip: t, now: now),
              ],
              if (catalog.routes.isNotEmpty) ...[
                _Header(l.routesHeader),
                ..._routeTiles(context, catalog, now),
              ],
            ],
          ],
        ),
      ),
      floatingActionButton: hasRoutes
          ? FloatingActionButton.extended(
              onPressed: () => openJoin(context),
              icon: const Icon(Icons.add),
              label: Text(l.addService),
            )
          : null,
    );
  }

  /// Each line once, with the timetable edition that runs today (#233).
  List<Widget> _routeTiles(BuildContext context, Catalog catalog, DateTime now) {
    final tiles = <Widget>[];
    for (final op in catalog.operators) {
      final routes = catalog.eachLineOnce(catalog.routes.where((r) => r.operatorId == op.id), now);
      if (routes.isEmpty) continue;
      tiles.add(OperatorCover(key: ValueKey('cover-${op.id}'), operator: op));
      for (final r in routes) {
        // The name once (rider-app#86): where the chip already says it, the
        // chip is the title.
        final chipOnly = badgeSaysName(r, context.lang);
        tiles.add(
          ListTile(
            leading: OperatorAvatar(operator: op),
            title: chipOnly
                ? Align(alignment: AlignmentDirectional.centerStart, child: RouteBadge(route: r))
                : Text(r.name.resolve(context.lang)),
            subtitle: Text(op.name.resolve(context.lang)),
            trailing: chipOnly ? null : BadgeBeside(child: RouteBadge(route: r)),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => RouteScreen(routeId: r.id)),
            ),
          ),
        );
      }
    }
    return tiles;
  }
}

Future<void> openJoin(BuildContext context, {String? code}) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => JoinScreen(initialCode: code)),
    );

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

/// The home card of a followed stop: the next bus its scope covers today
/// (each pass of a loop counts), with the follow in one plain line. Null
/// when no route the device sees stops there any more (the server tells the
/// rider with a [FollowNotice]) or a one-time follow is over.
StopCard? _followCard(BuildContext context, AppState state, Subscription sub, String stopId, DateTime now) {
  final catalog = state.catalog;
  final covered = [
    for (final p in catalog.positionsNow(stopId, now))
      if (sub.coversRoute(p.route.id, catalog) &&
          (sub.tripId == null || p.pattern.trips.any((t) => t.id == sub.tripId)))
        p,
  ];
  if (covered.isEmpty) return null;
  // A one-time follow of yesterday stays while yesterday's buses after
  // midnight still come.
  if (followIsOver(catalog, sub, now, instances: state.instances)) return null;
  final next = nextArrivalOfFollow(catalog: catalog, follow: sub, instances: state.instances, now: now);
  final at = next.next?.position ?? covered.first;
  final stopName = catalog.stopName(stopId)?.resolve(context.lang) ?? '';
  // A notice of the bus company on a route the follow covers: about all its
  // buses, or about the one shown.
  final tripId = next.next?.trip?.id ?? sub.tripId;
  // Only the next timetable stops here (rider-app#249).
  // Unless another route of the follow stops here already.
  final later = catalog.servedFrom(stopId, now, tripId: sub.tripId);
  final days = [for (final p in covered) later[p.route.id]];
  final from = days.contains(null) ? null : days.nonNulls.reduce((a, b) => a.isBefore(b) ? a : b);
  final noticed = covered.where((p) => state.routeNotices(p.route.id).any((n) => n.concerns(tripId))).firstOrNull;
  return StopCard(
    key: ValueKey('follow:${sub.id ?? stopId}'),
    subscription: sub,
    operatorId: at.route.operatorId,
    route: at.route,
    stopName: stopName,
    summary: [
      followSummary(context, sub, catalog, withStop: false),
      if (from != null)
        switch (formatFollowDate(from, context.lang)) {
          // The stop may have other buses already.
          final day when sub.tripId != null => context.l10n.followDepartureFrom(day),
          final day => context.l10n.stopServedFrom(day),
        },
    ].join(context.l10n.followSumSep),
    position: at,
    next: next,
    now: now,
    onNotice: noticed == null
        ? null
        : () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => RouteScreen(
                routeId: noticed.route.id,
                patternId: noticed.pattern.id,
                highlightSequence: noticed.sequence,
              ),
            ),
          ),
    onOpen: () {
      // An open timetable: the stop's next buses by the timetable, with who
      // published them, not the route's live screen.
      final place = catalog.operator(at.route.operatorId)?.isImported ?? false
          ? placeOfStopId(state.areas.areas, stopId)
          : null;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => place != null
              ? StopDeparturesScreen(stop: place)
              : RouteScreen(
                  routeId: at.route.id,
                  patternId: at.pattern.id,
                  highlightSequence: at.sequence,
                  // The bus the card shows (#102).
                  tripKey: next.next == null ? null : tripKeyOf(next.next!),
                ),
        ),
      );
    },
  );
}

/// A team follow (server#122): the team's next trip that stops there, from
/// the live trips this phone sees; between game days, the follow without a
/// bus, so the rider sees it is still on.
StopCard? _teamCard(BuildContext context, AppState state, Subscription sub, DateTime now) {
  final catalog = state.catalog;
  final visits = <({TripInstance trip, int sequence, Visit visit})>[];
  for (final t in state.liveTrips) {
    if (!t.audienceIds.contains(sub.audienceId)) continue;
    for (final p in t.plannedStops) {
      if (p.stopId != sub.stopId) continue;
      final v = liveVisitAt(t, p.sequence, now);
      if (v != null) visits.add((trip: t, sequence: p.sequence, visit: v));
    }
  }
  final upcoming = visits.where((v) => v.visit.kind != VisitKind.passed && v.visit.kind != VisitKind.cancelled).toList()
    ..sort((a, b) => _at(a.visit).compareTo(_at(b.visit)));
  // A one-time follow whose day is over: gone, unless a trip of that day
  // still comes (after midnight).
  final today = serviceDay(locationOf(catalog.operator(sub.operatorId)), now);
  if (sub.schedule.isOver(today) &&
      !upcoming.any((v) => sub.schedule.date == previousDay(today) && v.trip.serviceDate == formatDate(sub.schedule.date!))) {
    return null;
  }
  final next = upcoming.firstOrNull;
  final trip = next?.trip;
  return StopCard(
    key: ValueKey('team:${sub.id ?? sub.stopId}'),
    subscription: sub,
    operatorId: sub.operatorId,
    route: trip?.routeId == null ? null : catalog.route(trip!.routeId!),
    stopName: teamStopName(context, state, sub),
    tripTitle: trip == null ? null : liveTripTitle(context, trip),
    summary: followSummary(context, sub, catalog, withStop: false),
    next: NextArrival(next: next?.visit, visits: [for (final v in upcoming) v.visit]),
    now: now,
    onOpen: () => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => next == null
            ? AlertSettingsScreen(subscription: sub)
            : LiveTripScreen(tripInstanceId: next.trip.id, highlightSequence: next.sequence),
      ),
    ),
  );
}

/// The time a card is sorted by: without an arrival time, a stop in any
/// order, or one the bus leaves out, stands where it is in the plan.
DateTime? _sortTime(Visit? v) =>
    v?.time ?? (v != null && (v.noTime || v.kind == VisitKind.skipped) ? v.scheduled : null);

/// When a visit is due, for sorting; untimed visits last.
DateTime _at(Visit v) => v.scheduled ?? v.time ?? DateTime.utc(9999);

/// A follow ended or was narrowed: a calm note, with a nearby stop to
/// follow instead where the server names one the phone can see.
class _FollowNoticeCard extends StatefulWidget {
  const _FollowNoticeCard({super.key, required this.notice});
  final FollowNotice notice;

  @override
  State<_FollowNoticeCard> createState() => _FollowNoticeCardState();
}

class _FollowNoticeCardState extends State<_FollowNoticeCard> {
  bool _busy = false;

  Future<void> _close() async {
    setState(() => _busy = true);
    try {
      await AppScope.read(context).follows.dismissNotice(widget.notice);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _followNearby(String stopId) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => AlertSettingsScreen(stopId: stopId)));
    if (!mounted) return;
    // Followed: the note has done its job.
    if (AppScope.read(context).catalog.followsAt(stopId).isNotEmpty) await _close();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final state = AppScope.of(context);
    final catalog = state.catalog;
    final n = widget.notice;
    final nearby = n.nearbyStopId;
    final canFollowNearby = nearby != null && catalog.routesServing(nearby, state.clock()).isNotEmpty;
    final nearbyName = nearby == null
        ? ''
        : (catalog.stopName(nearby)?.resolve(context.lang) ?? n.nearbyStopName.resolve(context.lang));
    // Moved to the new timetable: a tap opens the follow that goes on.
    final follow = n.moved ? catalog.subscriptions.where((s) => s.id == n.newSubscriptionId).firstOrNull : null;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: follow == null
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => AlertSettingsScreen(subscription: follow)),
              ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2, right: 12),
                    child: Icon(n.ended && state.offersAlerts ? Icons.notifications_off_outlined : Icons.info_outline),
                  ),
                  Expanded(child: Text(followNoticeText(context, n, catalog), style: Theme.of(context).textTheme.bodyLarge)),
                  if (follow != null) const ExcludeSemantics(child: Icon(Icons.chevron_right)),
                ],
              ),
              Wrap(
                // Full width, so the buttons sit on the right.
                alignment: WrapAlignment.end,
                children: [
                  if (canFollowNearby)
                    TextButton(
                      key: const Key('notice-nearby'),
                      onPressed: _busy ? null : () => _followNearby(nearby),
                      child: Text(l.noticeNearby(nearbyName)),
                    ),
                  TextButton(
                    key: const Key('notice-close'),
                    onPressed: _busy ? null : _close,
                    child: Text(l.noticeClose),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A followed stop of a live trip that is no longer shown (past
/// `visible_until`, or no longer visible): say so and let the rider unfollow.
class _EndedLiveFollow extends StatefulWidget {
  const _EndedLiveFollow({super.key, required this.subscription});
  final Subscription subscription;

  @override
  State<_EndedLiveFollow> createState() => _EndedLiveFollowState();
}

class _EndedLiveFollowState extends State<_EndedLiveFollow> {
  bool _busy = false;

  Future<void> _unfollow() async {
    setState(() => _busy = true);
    try {
      await AppScope.read(context).follows.unfollow(widget.subscription);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final op = state.catalog.operator(widget.subscription.operatorId);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.event_busy_outlined),
        title: Text(l.liveTripEnded),
        subtitle: op == null ? null : Text(op.name.resolve(context.lang)),
        trailing: TextButton(
          onPressed: _busy ? null : _unfollow,
          child: Text(l.unfollow),
        ),
      ),
    );
  }
}

/// A live trip on home: title, operator, and the next stop with its time.
class _LiveTripTile extends StatelessWidget {
  const _LiveTripTile({required this.trip, required this.now});
  final TripInstance trip;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final op = state.catalog.operator(trip.operatorId ?? '');
    final route = trip.routeId == null ? null : state.catalog.route(trip.routeId!);
    final next = nextLiveStop(trip, now);
    final first = trip.plannedStops.isEmpty ? null : liveVisitAt(trip, trip.plannedStops.first.sequence, now);
    final status = next == null
        ? (nextStopUndecided(trip, now)
              ? context.l10n.anyOrderOpen
              : first == null
              ? ''
              : phaseText(context, first.tripPhase))
        : '${context.l10n.liveTripNextStop(next.stop.stopName.resolve(context.lang))} · '
              '${visitText(context, next.visit, op, now)}';
    return ListTile(
      key: ValueKey('live-${trip.id}'),
      leading: OperatorAvatar(operator: op),
      title: Text(liveTripTitle(context, trip)),
      subtitle: Text([op?.name.resolve(context.lang) ?? '', status].where((t) => t.isNotEmpty).join('\n')),
      isThreeLine: status.isNotEmpty,
      // The tile opens the trip's stops; the chip its route with the map
      // (#102).
      trailing: route == null
          ? null
          : BadgeBeside(child: RouteLink(route: route, patternId: trip.patternId, tripInstanceId: trip.id)),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => LiveTripScreen(tripInstanceId: trip.id)),
      ),
    );
  }
}

class _HintCard extends StatelessWidget {
  const _HintCard({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.touch_app_outlined),
      title: Text(title),
      subtitle: Text(body),
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // iOS has no install referrer: someone who installed the app from a
    // stop's web page scans the code once more to open that stop.
    final scanAgain = AppScope.of(context).platform == 'ios';
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          if (scanAgain) ...[
            Card(
              key: const Key('scan-again'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l.scanAgainTitle, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(l.scanAgainBody),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => scanAndOpen(context),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: Text(l.scanAgainButton),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
          // Next to "Where do you want to go?" an empty home is not empty:
          // the invite code is one more way in, not the only one.
          if (!AppScope.of(context).areas.available) ...[const BrandMark(size: 64), const SizedBox(height: 16)],
          Text(AppScope.of(context).areas.available ? l.homeInviteTitle : l.homeEmptyTitle, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(l.homeEmptyBody, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          if (scanAgain)
            OutlinedButton.icon(
              onPressed: () => openJoin(context),
              icon: const Icon(Icons.qr_code),
              label: Text(l.joinTitle),
            )
          else
            FilledButton.icon(
              onPressed: () => openJoin(context),
              icon: const Icon(Icons.qr_code),
              label: Text(l.joinTitle),
            ),
        ],
      ),
    );
  }
}
