import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../area/area_search.dart';
import '../../area/area_trips.dart';
import '../../area/stop_live.dart';
import '../../data/arrivals.dart' show VisitKind;
import '../../data/live_api.dart' show LiveStop;
import '../../data/publisher_notices.dart';
import '../../state/app_state.dart';
import '../../state/publisher_runs.dart' show PublisherRuns;
import '../foreground_ticker.dart';
import '../publisher_notices.dart';
import '../theme.dart';
import '../widgets.dart';
import 'find_follow_screen.dart';
import 'find_search_screen.dart';
import 'find_widgets.dart';
import 'open_data_info.dart';
import 'ride_detail_screen.dart';

/// Rebuilds every 30 seconds so countdowns stay right (the timetable itself
/// is on the phone; nothing is fetched).
mixin Ticking<T extends StatefulWidget> on State<T> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }
}

/// The next buses from one stop (all its poles), each with where it goes
/// and its next stop, so riders know which pole and which direction. Where the
/// bus company publishes live data (server#47), with the expected times.
class StopDeparturesScreen extends StatefulWidget {
  const StopDeparturesScreen({super.key, required this.stop});

  final StopGroup stop;

  @override
  State<StopDeparturesScreen> createState() => _StopDeparturesScreenState();
}

class _StopDeparturesScreenState extends State<StopDeparturesScreen> with Ticking {
  /// The engine's arrivals and notices by pole, and when they came. Asked
  /// while this screen is on top.
  final Map<String, ({LiveStop stop, DateTime at})> _live = {};
  ForegroundTicker? _liveTicker;
  bool _asking = false;
  bool _onTop = true;

  /// Answers in a row without any bus. The engine reads a publisher only once
  /// somebody looks, so the first one is often empty: asked again soon. Later
  /// ones mean that there is nothing now: asked less often.
  int _empty = 0;
  DateTime? _askedAt;
  Timer? _again;
  static const _againAfter = Duration(seconds: 8);
  static const _quietAfter = 4;
  static const _quietEvery = Duration(minutes: 2);

  /// When all poles were last asked, for their notices; the others are asked
  /// only while a bus is around.
  DateTime? _allAskedAt;

  /// How often they answered, up to 2: the first answers come before the
  /// engine has read the notices, so all are asked once more at the next turn.
  int _allAnswers = 0;

  /// How long an answer counts when the next ones fail; then the timetable.
  static const _liveMaxAge = Duration(minutes: 1);

  Future<void> _askLive() async {
    if (_asking || !mounted) return;
    final state = AppScope.read(context);
    final now = state.clock(), last = _askedAt;
    if (_empty >= _quietAfter && last != null && now.difference(last).abs() < _quietEvery) return;
    final allAt = _allAskedAt;
    final all = allAt == null || _allAnswers < 2 || now.difference(allAt).abs() >= _quietEvery;
    final poles = all ? noticePoles(widget.stop, now) : livePoles(widget.stop, now);
    if (poles.isEmpty) return;
    if (all) _allAskedAt = now;
    _asking = true;
    _askedAt = now;
    var any = false, answered = false;
    try {
      await Future.wait([
        for (final id in poles)
          state.liveStop(id).then((stop) {
            any = any || (stop?.arrivals.isNotEmpty ?? false);
            if (stop == null) return;
            answered = true;
            _live[id] = (stop: stop, at: state.clock());
          }),
      ]);
    } finally {
      _asking = false;
    }
    if (!mounted) return;
    // A pole that is not asked any more: nobody tells when its notices go.
    if (all && answered) {
      if (_allAnswers < 2) _allAnswers++;
      _live.removeWhere((id, _) => !poles.contains(id));
    }
    _empty = any ? 0 : _empty + 1;
    if (_empty == 1) {
      _again = Timer(_againAfter, () {
        final app = WidgetsBinding.instance.lifecycleState;
        if (_onTop && (app == null || app == AppLifecycleState.resumed)) unawaited(_askLive());
      });
    }
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onTop = ModalRoute.of(context)?.isCurrent ?? true;
    _liveTicker?.current = _onTop;
  }

  @override
  void dispose() {
    _again?.cancel();
    _liveTicker?.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // A new timetable may have started (04:00 JST): check, at most every
    // five minutes. The screen keeps the stops it was opened with.
    final state = AppScope.read(context);
    state.areas.sync();
    // This screen shows the 時刻表 note itself (D5): the route screen need
    // not show it again.
    if (!state.store.timetableNoteSeen) state.store.setTimetableNoteSeen();
    if (state.engine != null && widget.stop.operators.any((o) => o.publisherRealtime)) {
      _liveTicker = ForegroundTicker(interval: const Duration(seconds: 30), onTick: _askLive, clock: state.clock)..start();
      unawaited(_askLive());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final now = AppScope.of(context).clock();
    final stop = widget.stop;
    final departures = liveDeparturesFrom(stop, now, {
      for (final MapEntry(:key, :value) in _live.entries)
        if (now.difference(value.at).abs() <= _liveMaxAge) key: value.stop.arrivals,
    });
    final notices = joinNotices([
      for (final live in _live.values.toList()..sort((a, b) => a.at.compareTo(b.at)))
        if (now.difference(live.at).abs() <= PublisherRuns.noticeMaxAge)
          for (final n in live.stop.notices)
            if (n.shownAt(now)) n,
    ]);
    final anyLive = departures.any((d) => d.visit != null);
    final oneFare = sameFare(stop.operators);
    final office = stop.operators.any((o) => o.isOffice);
    final theme = Theme.of(context);
    final today = serviceDateOf(stop.operator.location, now);
    final firstTomorrow = departures.indexWhere((d) => _isAfterToday(d.departure, today));
    return Scaffold(
      appBar: AppBar(title: Text(stop.name.resolve(lang))),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: StopNameText(stop.name, style: theme.textTheme.headlineSmall),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              [
                for (final op in stop.operators) op.name.resolve(lang),
                stop.area.name.resolve(lang),
                if (stop.poles > 1) l.findPoles(stop.poles),
              ].join(' · '),
            ),
          ),
          if (oneFare)
            if (fareText(context, stop.operator) case final fare?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(fare, key: const ValueKey('stop-fare'), style: theme.textTheme.titleSmall),
              ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (anyLive)
                  const SourceBadge(key: ValueKey('stop-live'), live: true)
                else
                  TimetableBadge(office: office),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    anyLive ? l.stopLiveNote : (office ? l.timetableNoteTap : l.timetableNote),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          PublisherNotices(notices: notices, markSomeBuses: false, from: _company),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: FilledButton.tonalIcon(
              key: const ValueKey('find-from-here'),
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => FindSearchScreen(from: stop))),
              icon: const Icon(Icons.search),
              label: Text(l.stopFindFromHere),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              l.stopDepartures,
              style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary),
            ),
          ),
          if (departures.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(l.stopNoDepartures)),
          for (final (i, d) in departures.indexed) ...[
            if (i == firstTomorrow)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(l.rideTomorrow, style: theme.textTheme.labelLarge),
              ),
            _DepartureTile(
              key: ValueKey('dep-${d.departure.run.key}-${d.departure.position}'),
              expected: d,
              now: now,
              showFare: !oneFare,
            ),
          ],
          OpenDataInfo.forArea(
            area: stop.area,
            operators: [for (final d in departures) d.departure.run.operator, ...stop.operators],
          ),
        ],
      ),
    );
  }

  /// The bus company of [notice], where more than one stops here and it is
  /// about the routes of one only: else it is not known whose it is.
  String? _company(PublisherNotice notice) {
    final stop = widget.stop;
    if (stop.operators.length < 2) return null;
    final ops = {
      for (final r in stop.area.routes)
        if (notice.routeIds.contains(r.id)) r.op,
    };
    return ops.length == 1 ? stop.area.operators[ops.single].name.resolve(context.lang) : null;
  }

  /// By service day: tonight's bus after midnight is still today's.
  static bool _isAfterToday(Departure d, DateTime today) => d.run.serviceDate.isAfter(today);
}

class _DepartureTile extends StatelessWidget {
  const _DepartureTile({super.key, required this.expected, required this.now, required this.showFare});

  final LiveDeparture expected;
  final DateTime now;

  /// The buses at this stop don't all cost the same.
  final bool showFare;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final d = expected.departure;
    final off = expected.cancelled || expected.skipped;
    final late = expected.late;
    final op = d.run.operator;
    final theme = Theme.of(context);
    final headsign = d.headsign;
    final next = d.nextStop;
    final state = AppScope.of(context);
    final reminder = reminderState(state, d.run, d.position);
    final last = d.run.pattern.stops.length - 1;
    return ListTile(
      onTap: d.position >= last
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => RideDetailScreen(ride: Ride(d.run, d.position, last), toChosen: false),
              ),
            ),
      leading: SizedBox(
        width: 80,
        child: Text(
          areaTime(expected.time, op),
          style: theme.textTheme.titleLarge?.copyWith(
            color: off ? theme.colorScheme.onSurfaceVariant : (late ? context.brand.delayedText : null),
            decoration: off ? TextDecoration.lineThrough : null,
          ),
          softWrap: false,
        ),
      ),
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AreaRouteChip(route: d.run.route),
          if (expected.live) SourceBadge(key: ValueKey('dep-live-${d.run.key}-${d.position}'), live: true, explain: false),
          if (headsign != null) Text(l.rideToward(headsign.resolve(lang))),
        ],
      ),
      subtitle: Text.rich(
        TextSpan(
          children: [
            if (off)
              TextSpan(
                text: '${expected.cancelled ? l.phaseCancelled : l.stopSkipped} · ',
                style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w700),
              ),
            if (late)
              TextSpan(
                text: '${l.delayedBy(expected.delay.inMinutes)} · ',
                style: TextStyle(color: context.brand.delayedText, fontWeight: FontWeight.w700),
              ),
            TextSpan(
              text: [
                if (next != null) l.rideNextStop(next.name.resolve(lang)),
                if (!off)
                  if (expected.live) _countdown(context) else ?timetableCountdown(context, d.time, now),
                if (showFare) ?fareText(context, op),
              ].join(' · '),
            ),
          ],
        ),
      ),
      // A reminder needs alerts.
      trailing: !state.offersAlerts ? null : IconButton(
        key: ValueKey('dep-follow-${d.run.key}-${d.position}'),
        // Filled when a reminder is already set for this bus on its day; a
        // plain button either way (a tap opens the reminder, not a toggle).
        tooltip: reminderLabel(context, reminder),
        icon: reminderIcon(context, reminder),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => FindFollowScreen(run: d.run, position: d.position),
          ),
        ),
      ),
    );
  }

  /// How soon the bus comes, as its bus company expects it.
  String _countdown(BuildContext context) {
    final l = context.l10n;
    if (expected.visit!.kind == VisitKind.atStop) return l.statusAtStop;
    final minutes = minutesUntil(expected.time, now);
    if (minutes > 0) return l.etaInMinutes(minutes);
    return expected.departure.position == 0 ? l.etaDepartDue : l.etaDue;
  }
}
