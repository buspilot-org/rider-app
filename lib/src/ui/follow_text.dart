import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/arrivals.dart';
import '../data/models.dart';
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
/// "すべてのバス", "7:40の便"; the live trip's title for a live trip.
String followBusesText(BuildContext context, Subscription s, Catalog catalog) {
  final l = context.l10n;
  final lang = context.lang;
  switch (s.scope) {
    case FollowScope.anyRoute:
      return l.followSumAny;
    case FollowScope.routes:
      return [
        for (final id in s.routeIds)
          if (catalog.route(id) case final r?) r.name.resolve(lang),
      ].join(lang == 'ja' ? '、' : ', ');
    case FollowScope.trip:
      final stopId = s.stopId!;
      for (final d in departuresAt(catalog, stopId)) {
        if (d.trip.id == s.tripId) return l.followSumTrip(formatSeconds(d.secondsAtStop));
      }
      return '';
    case FollowScope.liveTrip:
      return '';
  }
}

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
    if (!s.isLive) alertWhenText(context, s),
  ].where((p) => p.isNotEmpty).join(context.l10n.followSumSep);
}

/// The calm note that a follow ended or was narrowed.
String followNoticeText(BuildContext context, FollowNotice n) {
  final l = context.l10n;
  final lang = context.lang;
  final stop = n.stopName.resolve(lang);
  final routes = n.routeNames.map((r) => r.resolve(lang)).where((r) => r.isNotEmpty).join(lang == 'ja' ? '、' : ', ');
  switch (n.reason) {
    case FollowChangeReason.stopRemoved:
      return l.noticeStopRemoved(stop);
    case FollowChangeReason.tripRemoved:
      final t = n.tripTime;
      return t == null ? l.noticeTripEndedNoTime(stop) : l.noticeTripEnded(stop, formatSeconds(t));
    case FollowChangeReason.routeStopped:
      if (routes.isEmpty) return l.noticeStopRemoved(stop);
      return n.ended ? l.noticeRouteEnded(routes, stop) : l.noticeRouteNarrowed(routes, stop);
  }
}
