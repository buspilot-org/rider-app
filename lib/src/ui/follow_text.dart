import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/arrivals.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'widgets.dart';

/// "12月3日" / "Dec 3".
String formatFollowDate(DateTime date, String lang) => DateFormat.MMMd(lang).format(date);

/// A time of day in seconds after midnight as "07:40" (like [formatTime]).
String formatSeconds(int seconds) {
  final m = (seconds ~/ 60) % (24 * 60);
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

/// The short names of the days in [mask] (bit 0 = Monday): "平日", "土日",
/// else "月水金" / "Mon, Wed, Fri".
String weekdaysText(BuildContext context, int mask) {
  final l = context.l10n;
  if (mask == mondayToFriday) return l.followSumWeekdays;
  if (mask == saturdayAndSunday) return l.followSumWeekend;
  if (mask == 0x7f) return l.followSumDaily;
  final names = l.weekdayNames.split(',');
  final picked = [
    for (var i = 0; i < 7; i++)
      if (mask & (1 << i) != 0) names[i],
  ];
  return picked.join(context.lang == 'ja' ? '' : ', ');
}

/// What the follow covers, in a few words: "朝便A", "朝便A、夕便B",
/// "すべてのバス", "7:40の便", "U-10の便"; nothing for a live trip (its
/// title goes with it).
String followBusesText(BuildContext context, Subscription s, Catalog catalog) {
  final l = context.l10n;
  final lang = context.lang;
  switch (s.scope) {
    case FollowScope.anyRoute:
      return l.followSumAny;
    case FollowScope.routes:
      // Editions of one line have one name (#233).
      return {
        for (final id in s.routeIds)
          if (catalog.route(id) case final r?) r.name.resolve(lang),
      }.join(lang == 'ja' ? '、' : ', ');
    case FollowScope.trip:
      final stopId = s.stopId!;
      for (final d in departuresAt(catalog, stopId)) {
        if (d.trip.id == s.tripId) return l.followSumTrip(formatSeconds(d.secondsAtStop));
      }
      return '';
    case FollowScope.liveTrip:
      return '';
    case FollowScope.audience:
      final team = teamName(s.audienceId, catalog, lang);
      return team.isEmpty ? '' : l.followSumTeam(team);
  }
}

/// The stop of a team follow: its name from the server, else from a trip
/// of the team that plans it; while the rider may not see the stop (no
/// visible trip of the team plans it), "U-10の停留所".
String teamStopName(BuildContext context, AppState state, Subscription s) {
  final lang = context.lang;
  final own = s.stopName.resolve(lang);
  if (own.isNotEmpty) return own;
  for (final t in state.liveTrips) {
    for (final p in t.plannedStops) {
      if (p.stopId == s.stopId && p.stopName.resolve(lang).isNotEmpty) return p.stopName.resolve(lang);
    }
  }
  final known = s.stopId == null ? null : state.catalog.stopName(s.stopId!)?.resolve(lang);
  if (known != null && known.isNotEmpty) return known;
  final team = teamName(s.audienceId, state.catalog, lang);
  return team.isEmpty ? context.l10n.followSomeStop : context.l10n.followTeamStop(team);
}

/// The name of an audience the device is in ("U-10"); empty if unknown.
String teamName(String? audienceId, Catalog catalog, String lang) =>
    audienceId == null ? '' : catalog.audienceName(audienceId)?.resolve(lang) ?? '';

String followDaysText(BuildContext context, FollowSchedule schedule) => switch (schedule.days) {
  FollowDays.serviceDays => context.l10n.followSumDaily,
  FollowDays.weekdays => weekdaysText(context, schedule.weekdays),
  FollowDays.once => context.l10n.followSumOnce(formatFollowDate(schedule.date!, context.lang)),
};

String alertWhenText(BuildContext context, Subscription s) => s.trigger == AlertTrigger.minutes
    ? context.l10n.followSumMinutes(s.triggerValue)
    : context.l10n.followSumStops(s.triggerValue);

/// The follow in one plain line: 「北野坂・朝便A・平日・5分前」.
String followSummary(BuildContext context, Subscription s, Catalog catalog, {String? stopName, bool withStop = true}) {
  final name = stopName ?? (s.stopId == null ? '' : catalog.stopName(s.stopId!)?.resolve(context.lang) ?? '');
  return [
    if (withStop) name,
    followBusesText(context, s, catalog),
    if (!s.isLive) followDaysText(context, s.schedule),
    if (AppScope.of(context).offersAlerts) alertWhenText(context, s),
  ].where((p) => p.isNotEmpty).join(context.l10n.followSumSep);
}

/// The calm note that a follow ended, was narrowed or moved to the new
/// timetable (in the words of the server's notification). Names come from the
/// notice (kept when it was written) or, where the route or departure still
/// exists, from the catalog; else the words go without them.
String followNoticeText(BuildContext context, FollowNotice n, Catalog catalog) {
  final l = context.l10n;
  final lang = context.lang;
  final alerts = AppScope.of(context).alertsWord;
  final stop = n.stopName.resolve(lang).isNotEmpty
      ? n.stopName.resolve(lang)
      : (n.stopId == null ? null : catalog.stopName(n.stopId!)?.resolve(lang)) ?? l.noticeSomeStop;
  var names = n.routeNames.map((r) => r.resolve(lang)).where((r) => r.isNotEmpty).toSet().toList();
  if (names.isEmpty) {
    names = {
      for (final id in n.routeIds)
        if (catalog.route(id) case final r?) r.name.resolve(lang),
    }.toList();
  }
  final routes = names.join(lang == 'ja' ? '、' : ', ');
  // The departure: its time at the stop, else (it skips the stop now) when
  // it starts. From the notice, else from the timetable if still there.
  int? stopTime = n.tripStopTime;
  int? startTime = n.tripStartTime;
  if (n.tripId case final tripId?) {
    if (stopTime == null && n.stopId != null) {
      for (final d in departuresAt(catalog, n.stopId!)) {
        if (d.trip.id == tripId) stopTime = d.secondsAtStop;
      }
    }
    if (startTime == null) {
      for (final t in catalog.patternOfTrip(tripId)?.$2.trips ?? const <Trip>[]) {
        if (t.id == tripId) startTime = t.startTime;
      }
    }
  }
  if (n.moved) {
    final from = stopTime == null ? null : formatSeconds(stopTime);
    final to = n.newTripStopTime == null ? null : formatSeconds(n.newTripStopTime!);
    if (from == null || to == null) return l.noticeMovedNoTime(stop, alerts);
    return from == to ? l.noticeMovedSameTime(stop, to, alerts) : l.noticeMoved(stop, from, to, alerts);
  }
  switch (n.reason) {
    case FollowChangeReason.stopRemoved:
      return l.noticeStopRemoved(stop, alerts);
    case FollowChangeReason.tripRemoved:
      return stopTime == null ? l.noticeTripEndedNoTime(stop, alerts) : l.noticeTripEnded(stop, formatSeconds(stopTime), alerts);
    case FollowChangeReason.tripSkipsStop:
      return startTime == null ? l.noticeTripSkipsNoTime(stop, alerts) : l.noticeTripSkips(stop, formatSeconds(startTime), alerts);
    case FollowChangeReason.noAccess:
      final team = n.audienceName.resolve(lang);
      return team.isEmpty ? l.noticeNoAccess(stop, alerts) : l.noticeTeamEnded(team, stop, alerts);
    case FollowChangeReason.routeStopped:
      if (routes.isEmpty) return n.ended ? l.noticeRoutesEndedNoName(stop, alerts) : l.noticeRoutesNarrowedNoName(stop, alerts);
      return n.ended ? l.noticeRouteEnded(routes, stop, alerts) : l.noticeRouteNarrowed(routes, stop, alerts);
  }
}
