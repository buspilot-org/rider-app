import 'package:material_ui/material_ui.dart';

import '../../area/area_search.dart';
import '../../area/area_transfers.dart';
import '../../area/area_trips.dart';
import '../../state/app_state.dart';
import '../page_width.dart';
import '../widgets.dart';
import 'find_widgets.dart';
import 'open_data_info.dart';
import 'ride_detail_screen.dart';
import 'stop_departures_screen.dart';

/// Direct buses from one stop to another: the next one in full, then the
/// later ones; tomorrow's first buses when none is left today.
class RideResultsScreen extends StatefulWidget {
  const RideResultsScreen({super.key, required this.from, required this.to});

  final StopGroup from;
  final StopGroup to;

  @override
  State<RideResultsScreen> createState() => _RideResultsScreenState();
}

class _RideResultsScreenState extends State<RideResultsScreen> with Ticking {
  @override
  void initState() {
    super.initState();
    // A new timetable may have started (04:00 JST): check, at most every
    // five minutes. The screen keeps the stops it was opened with.
    AppScope.read(context).areas.sync();
  }

  List<Transfer>? _transfers;
  DateTime? _transfersFrom;

  /// One-change trips, worked out again only when the first one has left
  /// or after ten minutes (the screen redraws every 30 seconds).
  List<Transfer> _transfersAt(DateTime now) {
    final old = _transfers;
    final from = _transfersFrom;
    final stale =
        old == null ||
        from == null ||
        now.difference(from) > const Duration(minutes: 10) ||
        old.any((t) => t.departure.isBefore(now));
    if (stale) {
      _transfers = oneChangeRides(widget.from, widget.to, now);
      _transfersFrom = now;
    }
    return _transfers!;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final now = AppScope.of(context).clock();
    final rides = directRides(widget.from, widget.to, now);
    final today = serviceDateOf(widget.from.operator.location, now);
    // By service day: tonight's bus after midnight is still today's.
    bool isToday(Ride r) => !r.run.serviceDate.isAfter(today);

    // Only when no bus goes directly: one change at a stop of the same name.
    final transfers = rides.isEmpty ? _transfersAt(now) : const <Transfer>[];
    final todays = rides.where(isToday).toList();
    final later = rides.where((r) => !isToday(r)).take(3).toList();
    final theme = Theme.of(context);
    final header = theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary);
    return Scaffold(
      appBar: AppBar(title: Text('${widget.from.name.resolve(lang)} → ${widget.to.name.resolve(lang)}')),
      body: PageListView(
        children: [
          if (rides.isEmpty && transfers.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l.rideNone, style: theme.textTheme.bodyLarge),
            )
          else if (rides.isEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Text(l.transferIntro, style: theme.textTheme.bodyLarge),
            ),
            for (final (i, t) in transfers.indexed) ...[
              if (!isToday(t.first) && (i == 0 || isToday(transfers[i - 1].first)))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(l.rideTomorrow, style: header),
                ),
              TransferCard(key: ValueKey('transfer-${t.key}'), transfer: t, now: now),
            ],
          ] else if (todays.isNotEmpty) ...[
            RideCard(key: ValueKey('ride-${todays.first.run.key}'), ride: todays.first, now: now),
            if (todays.length > 1) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(l.rideLater, style: header),
              ),
              for (final r in todays.skip(1).take(8)) _RideRow(key: ValueKey('ride-${r.run.key}'), ride: r, now: now),
            ],
          ] else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(l.rideNoMoreToday, style: theme.textTheme.bodyLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(l.rideTomorrow, style: header),
            ),
            for (final r in later) _RideRow(key: ValueKey('ride-${r.run.key}'), ride: r, now: now),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: OutlinedButton.icon(
              key: const ValueKey('ride-return'),
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder: (_) => RideResultsScreen(from: widget.to, to: widget.from),
                ),
              ),
              icon: const Icon(Icons.swap_horiz),
              label: Text(l.rideReturn),
            ),
          ),
          OpenDataInfo.forArea(
            area: widget.from.area,
            operators: [
              for (final r in rides) r.run.operator,
              for (final t in transfers) ...[t.first.run.operator, t.second.run.operator],
              ...widget.from.operators,
              ...widget.to.operators,
            ],
          ),
        ],
      ),
    );
  }
}

void _openDetail(BuildContext context, Ride ride) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => RideDetailScreen(ride: ride)));

/// The next bus, said in full: route, direction, when and where to get on,
/// when and where it arrives, by the timetable.
class RideCard extends StatelessWidget {
  const RideCard({super.key, required this.ride, required this.now});

  final Ride ride;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final op = ride.run.operator;
    final theme = Theme.of(context);
    final headsign = ride.headsign;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: InkWell(
        onTap: () => _openDetail(context, ride),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AreaRouteChip(route: ride.run.route),
                  Text(op.name.resolve(lang), style: theme.textTheme.bodyMedium),
                  if (headsign != null) Text(l.rideToward(headsign.resolve(lang)), style: theme.textTheme.bodyMedium),
                ],
              ),
              const SizedBox(height: 12),
              Text(l.rideDepart(areaTime(ride.departure, op)), style: theme.textTheme.headlineMedium),
              Text(l.rideFrom(ride.fromStop.name.resolve(lang)), style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                l.rideArrive(areaTime(ride.arrival, op), ride.toStop.name.resolve(lang)),
                style: theme.textTheme.titleMedium,
              ),
              if (fareText(context, op) case final fare?) ...[
                const SizedBox(height: 4),
                Text(fare, style: theme.textTheme.titleSmall),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  TimetableBadge(office: op.isOffice),
                  const SizedBox(width: 8),
                  if (timetableCountdown(context, ride.departure, now) case final c?) Flexible(child: Text(c)),
                ],
              ),
              const SizedBox(height: 8),
              Text(l.rideNextStop(ride.nextStop.name.resolve(lang))),
              Text(l.rideStopsBetween(ride.stopsBetween, ride.duration.inMinutes), style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _RideRow extends StatelessWidget {
  const _RideRow({super.key, required this.ride, required this.now});

  final Ride ride;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final op = ride.run.operator;
    final theme = Theme.of(context);
    return ListTile(
      onTap: () => _openDetail(context, ride),
      leading: SizedBox(
        width: 80,
        child: Text(areaTime(ride.departure, op), style: theme.textTheme.titleLarge, softWrap: false),
      ),
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AreaRouteChip(route: ride.run.route),
          Text(l.rideArrive(areaTime(ride.arrival, op), ride.toStop.name.resolve(lang))),
        ],
      ),
      subtitle: Text(
        [
          l.rideNextStop(ride.nextStop.name.resolve(lang)),
          ?timetableCountdown(context, ride.departure, now),
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
    );
  }
}

/// Two buses with one change: each leg as when and where to get on and
/// off, and the change in between with the wait. Tapping a leg opens it.
class TransferCard extends StatelessWidget {
  const TransferCard({super.key, required this.transfer, required this.now});

  final Transfer transfer;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final theme = Theme.of(context);
    final t = transfer;
    final countdown = timetableCountdown(context, t.departure, now);
    Widget leg(Ride r, String key) {
      final op = r.run.operator;
      final headsign = r.headsign;
      return InkWell(
        key: ValueKey(key),
        onTap: () => _openDetail(context, r),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AreaRouteChip(route: r.run.route),
                  if (headsign != null) Text(l.rideToward(headsign.resolve(lang))),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${l.rideDepart(areaTime(r.departure, op))}  ${l.rideFrom(r.fromStop.name.resolve(lang))}',
                style: theme.textTheme.titleMedium,
              ),
              Text(l.rideArrive(areaTime(r.arrival, op), r.toStop.name.resolve(lang))),
              // Each bus its own, no total: whether a change costs again is not known.
              if (fareText(context, op) case final fare?) Text(fare, style: theme.textTheme.titleSmall),
              Text(l.rideNextStop(r.nextStop.name.resolve(lang)), style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            leg(t.first, 'transfer-leg1-${t.key}'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.transfer_within_a_station, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.transferAt(t.first.toStop.name.resolve(lang), t.wait.inMinutes),
                          style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.primary),
                        ),
                        if (t.otherPole) Text(l.transferOtherPole, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            leg(t.second, 'transfer-leg2-${t.key}'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TimetableBadge(office: t.first.run.operator.isOffice || t.second.run.operator.isOffice),
                  if (countdown != null) Text(countdown),
                  Text(l.transferTotal(t.duration.inMinutes), style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
