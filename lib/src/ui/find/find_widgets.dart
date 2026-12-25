// Shared pieces of "find a bus" (rider-app#68): names with readings, route
// chips and the timetable label. Where the data comes from is behind the
// ⓘ of open_data_info.dart.

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import '../../area/area_data.dart';
import '../../data/arrivals.dart' show soonWithinMinutes;
import '../../area/area_search.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets.dart';
import 'find_search_screen.dart';
import 'area_choice.dart';
import 'nearby_screen.dart';

/// "10:30" in the operator's time zone.
String areaTime(DateTime t, AreaOperator op) => DateFormat.Hm().format(tz.TZDateTime.from(t, op.location));

/// "2026年10月4日" / "Oct 4, 2026": a date in the operator's time zone.
String areaDate(DateTime t, AreaOperator op, String lang) =>
    DateFormat.yMMMd(lang).format(tz.TZDateTime.from(t, op.location));

/// A calendar date (UTC midnight) as "2026年4月1日" / "Apr 1, 2026".
String plainDate(DateTime day, String lang) => DateFormat.yMMMd(lang).format(day);

/// 「運賃 200円（大人）」 / 「運賃 無料」 when every ride of [op] costs the same;
/// null when the price is unknown or varies (then nothing is said about it).
String? fareText(BuildContext context, AreaOperator op) => switch (op.fare) {
  null => null,
  0 => context.l10n.fareFree,
  final yen => context.l10n.fareAdult(NumberFormat.decimalPattern(context.lang).format(yen)),
};

/// Whether every ride of [operators] costs the same, known or not: then a stop
/// says the fare once, else each departure says its own. Not by operator name:
/// one publisher can have several feeds with different fares.
bool sameFare(Iterable<AreaOperator> operators) => {for (final op in operators) op.fare}.length <= 1;

/// Minutes until [t], rounded up.
int minutesUntil(DateTime t, DateTime now) => (t.difference(now).inSeconds / 60).ceil();

/// "あと26分" said honestly: by the timetable, never as live; 「時刻表では
/// まもなく」 from [soonWithinMinutes] before. Null when the bus is more than
/// an hour away (the time says enough).
String? timetableCountdown(BuildContext context, DateTime t, DateTime now) {
  final m = minutesUntil(t, now);
  if (m > 60) return null;
  return m <= soonWithinMinutes ? context.l10n.timetableNow : context.l10n.timetableIn(m);
}

/// A stop name as the rider reads it: Japanese with the reading under it;
/// in English the romaji name with the Japanese under it (the signs at the
/// stop are in Japanese).
class StopNameText extends StatelessWidget {
  const StopNameText(this.name, {super.key, this.style, this.subStyle});

  final AreaName name;
  final TextStyle? style;
  final TextStyle? subStyle;

  @override
  Widget build(BuildContext context) {
    final ja = context.lang == 'ja';
    final main = name.resolve(context.lang);
    final sub = ja ? name.reading : (main == name.ja ? null : name.ja);
    final small = subStyle ?? Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(main, style: style),
        if (sub != null) Text(sub, style: small),
      ],
    );
  }
}

/// The route's name on its chip: the short name, else the name.
String areaRouteChipLabel(AreaRoute route, String lang) {
  final short = route.shortName?.trim();
  return short == null || short.isEmpty ? route.name.resolve(lang) : short;
}

/// The route's short name (or name) on its colour.
class AreaRouteChip extends StatelessWidget {
  const AreaRouteChip({super.key, required this.route, this.whole = false});

  final AreaRoute route;

  /// A long name goes on in further lines instead of ending in "…".
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final colors = routeColors(route.color, route.textColor, Theme.of(context).colorScheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(6)),
      child: Text(
        areaRouteChipLabel(route, context.lang),
        maxLines: whole ? null : 1,
        overflow: whole ? null : TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: colors.foreground),
      ),
    );
  }
}

/// Live or timetable: the one mark per trip, the same on every screen
/// (rider-app#79, #87). Live: a filled badge with the "broadcast" icon
/// (static, no pulse, D6); timetable: an outlined badge with the clock.
/// Shape and icon differ, not only the colour. [compact]: the icon alone,
/// for tight places; the screen reader still hears live or timetable. A
/// tap opens the short note on what it means ([showSourceNote]).
class SourceBadge extends StatelessWidget {
  const SourceBadge({super.key, required this.live, this.compact = false, this.explain = true, this.office = false});

  final bool live;

  /// A timetable time of an operator whose buses can be live (server#113):
  /// the note says where to see that.
  final bool office;
  final bool compact;

  /// A tap opens the note. False where the badge sits in a row that has a
  /// tap of its own: then it is only a mark, read out with the row.
  final bool explain;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final bp = context.brand;
    final color = live ? bp.onPrimaryTint : scheme.onSurfaceVariant;
    final icon = Icon(live ? Icons.sensors : Icons.schedule, size: compact ? 18 : 14, color: color);
    if (!explain) return ExcludeSemantics(child: compact ? icon : _box(context, icon, color));
    return Semantics(
      button: true,
      label: live ? l.liveAbout : l.timetableAbout,
      excludeSemantics: true,
      child: InkWell(
        onTap: () => showSourceNote(context, live: live, office: office),
        borderRadius: BorderRadius.circular(compact ? 12 : 4),
        child: compact ? Padding(padding: const EdgeInsets.all(3), child: icon) : _box(context, icon, color),
      ),
    );
  }

  Widget _box(BuildContext context, Widget icon, Color color) {
    final scheme = Theme.of(context).colorScheme;
    final bp = context.brand;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: live ? bp.primaryTint : null,
        border: Border.all(color: live ? bp.primaryTint : scheme.outline),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              live ? context.l10n.liveBadge : context.l10n.timetableBadge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: color, fontWeight: live ? FontWeight.w700 : null),
            ),
          ),
        ],
      ),
    );
  }
}

/// "時刻表": the time is the plan, not where the bus is ([SourceBadge]).
class TimetableBadge extends SourceBadge {
  const TimetableBadge({super.key, super.compact, super.office}) : super(live: false);
}

/// The one short explanation of 時刻表 (D5): from a tap on the badge, and
/// once by itself the first time a timetable-only route is opened.
Future<void> showTimetableNote(BuildContext context) => showSourceNote(context, live: false);

/// The short explanation of a [SourceBadge]: live or timetable.
Future<void> showSourceNote(BuildContext context, {required bool live, bool office = false}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        key: ValueKey(live ? 'live-note' : 'timetable-note'),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(live ? Icons.sensors : Icons.schedule, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Text(live ? l.liveBadge : l.timetableBadge, style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 12),
            Text(live ? l.liveNote : (office ? l.timetableNoteTap : l.timetableNote), style: theme.textTheme.bodyLarge),
            const SizedBox(height: 16),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonal(
                key: ValueKey(live ? 'live-note-ok' : 'timetable-note-ok'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l.noticeClose),
              ),
            ),
          ],
        ),
      ),
    );
  },
);

/// Opens a publisher's, licence or repository page in the browser; only
/// http(s) links from the data are followed.
Future<void> openWebLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Home: "Where do you want to go?" and a search field that opens search.
/// Shown when this build has open timetables.
class FindCard extends StatelessWidget {
  const FindCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.findQuestion, style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Material(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(28),
              child: InkWell(
                key: const ValueKey('find-field'),
                borderRadius: BorderRadius.circular(28),
                onTap: () => openFind(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Icon(Icons.search, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          l.findField,
                          style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (state.maps.url.isNotEmpty || state.position.available) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ActionChip(
                  key: const ValueKey('find-nearby'),
                  avatar: const Icon(Icons.near_me_outlined),
                  label: Text(l.nearbyTitle),
                  onPressed: () => openWithArea(context, (_) => const NearbyScreen()),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(l.findPrivacy, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// Opens destination search.
Future<void> openFind(BuildContext context, {StopGroup? from}) =>
    openWithArea(context, (_) => FindSearchScreen(from: from));
