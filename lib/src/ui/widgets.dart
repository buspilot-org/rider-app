import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/api.dart';
import '../data/arrivals.dart';
import '../data/branding.dart';
import '../data/cached_image.dart';
import '../data/models.dart';
import '../data/route_progress.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import 'theme.dart';

extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
  String get lang => Localizations.localeOf(this).languageCode;
}

/// "07:42" in the operator's time zone.
String formatTime(DateTime t, Operator? op) {
  final local = tz.TZDateTime.from(t, locationOf(op));
  return DateFormat.Hm().format(local);
}

/// "07:42" on the phone's clock (for "as of" times).
String formatLocalTime(DateTime t) => DateFormat.Hm().format(t.toLocal());

/// "Fri, Dec 5": the last day of a pause ending at [mutedUntil] (the
/// midnight after that day).
String formatPausedThrough(DateTime mutedUntil, Operator? op, String lang) =>
    DateFormat.MMMEd(lang).format(
      tz.TZDateTime.from(mutedUntil, locationOf(op)).subtract(const Duration(minutes: 1)),
    );

/// Operator logo, or its initial on the brand colour.
class OperatorAvatar extends StatelessWidget {
  const OperatorAvatar({super.key, required this.operator, this.radius = 18});

  final Operator? operator;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = routeColors(operator?.colorHex, null, scheme);
    final name = operator?.name.resolve(context.lang) ?? '?';
    final logo = operator == null
        ? null
        : brandingImageUrl(
            operator!.logoUrl,
            backendUrl: AppConfig.supabaseUrl,
            operatorId: operator!.id,
          );
    return CircleAvatar(
      radius: radius,
      backgroundColor: colors.background,
      foregroundColor: colors.foreground,
      foregroundImage: logo == null ? null : brandingImage(context, logo, width: radius * 2, height: radius * 2),
      child: Text(name.isEmpty ? '?' : name.characters.first),
    );
  }
}

/// The operator's cover image (`branding.cover_url`) with its name, above
/// its routes. Nothing when there is no cover or it is not on the Buspilot
/// backend.
class OperatorCover extends StatelessWidget {
  const OperatorCover({super.key, required this.operator});

  final Operator operator;

  @override
  Widget build(BuildContext context) {
    final url = brandingImageUrl(
      operator.coverUrl,
      backendUrl: AppConfig.supabaseUrl,
      operatorId: operator.id,
    );
    if (url == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 3,
          child: Image(
            image: brandingImage(context, url, width: MediaQuery.sizeOf(context).width, height: MediaQuery.sizeOf(context).width / 3),
            fit: BoxFit.cover,
            semanticLabel: operator.name.resolve(context.lang),
            // Offline or not found: no cover rather than a broken image.
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

/// An operator's logo or cover at [url], drawn to cover a box of [width] ×
/// [height] logical pixels: kept on the phone across starts
/// (rider-app#145) and decoded at about that size, not at the size it was
/// uploaded. Without the app (widget tests), loaded as before.
ImageProvider brandingImage(BuildContext context, String url, {required double width, required double height}) {
  final files = context.getInheritedWidgetOfExactType<AppScope>()?.notifier?.files;
  if (files == null) return NetworkImage(url);
  final dpr = MediaQuery.devicePixelRatioOf(context);
  return CachedNetworkImage(url, files: files, width: (width * dpr).ceil(), height: (height * dpr).ceil());
}

/// The same words, apart from spaces and full-width letters or digits
/// (imported routes often have the same short and long name, written a
/// little differently).
bool sameText(String a, String b) => _plain(a) == _plain(b);

String _plain(String s) => String.fromCharCodes([
  // Full-width letters and digits as half-width (「１系統」 = "1系統").
  for (final c in s.replaceAll(RegExp(r'[\s\u3000]+'), '').runes) c >= 0xFF01 && c <= 0xFF5E ? c - 0xFEE0 : c,
]);

/// The route's name on its chip: the short name, else the name.
String routeChipLabel(BusRoute route, String lang) {
  final short = route.shortName?.trim();
  return short == null || short.isEmpty ? route.name.resolve(lang) : short;
}

/// Whether the chip of [route] already says its name, so that the name isn't
/// written beside it (rider-app#86).
bool badgeSaysName(BusRoute route, String lang) => sameText(routeChipLabel(route, lang), route.name.resolve(lang));

/// Short route name on the route colour. A long name fades out rather than
/// ending in "…" mid-word (rider-app#86); with [whole] it goes on in further
/// lines.
class RouteBadge extends StatelessWidget {
  const RouteBadge({super.key, required this.route, this.whole = false});

  final BusRoute route;
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final colors = routeColors(route.color, route.textColor, Theme.of(context).colorScheme);
    final label = routeChipLabel(route, context.lang);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: whole ? null : 1,
        softWrap: whole,
        overflow: TextOverflow.fade,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: colors.foreground),
      ),
    );
  }
}

/// A route's badge ([RouteBadge] or a link around it) next to other text: at
/// most as wide as an ordinary short name (about seven kanji) at the phone's
/// text size, and never half the screen, since the badge of a route without
/// a short name asks for the whole line (rider-app#235).
class BadgeBeside extends StatelessWidget {
  const BadgeBeside({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      // 24: the padding of the badge and of a link around it.
      maxWidth: math.min(24 + MediaQuery.textScalerOf(context).scale(108), MediaQuery.sizeOf(context).width * 0.42),
    ),
    child: child,
  );
}

/// The text for a visit, e.g. "07:42 · in 4 min", "Passed 07:38".
String visitText(BuildContext context, Visit? visit, Operator? op, DateTime now) {
  final l = context.l10n;
  if (visit == null) return l.arrivalNoBusToday;
  if (visit.noTime || visit.leftOut) {
    // In any order (server#120): the planned time only as the plan.
    final planned = visit.scheduled;
    return [
      if (visit.leftOut)
        phaseText(context, visit.tripPhase)
      else
        visit.orderOpen ? l.anyOrderOpen : l.arrivalNoTimeYet,
      if (planned != null) l.anyOrderPlanned(formatTime(planned, op)),
    ].join(' · ');
  }
  final time = visit.time ?? visit.scheduled;
  final t = time == null ? '–' : formatTime(time, op);
  // A publisher says that the bus was here, not when (server#47).
  if (visit.kind == VisitKind.passed && visit.time == null) {
    return leftHow(visit) == LeftHow.arrived ? l.stopArrived : l.stopDeparted;
  }
  switch (visit.kind) {
    case VisitKind.skipped:
      return l.arrivalSkipped(t);
    case VisitKind.cancelled:
      return l.arrivalCancelled(t);
    case VisitKind.passed:
      // 出発済み where the bus stood at the stop, 通過 where it went past.
      // Timetable only at the trip's first stop: left by the timetable.
      // Timetable only (shown once no more buses come today): the day's
      // last bus by the timetable, never "passed" or "arrived" (we cannot
      // know); its departure, at the last stop its arrival.
      if (visit.timetableOnly) {
        return visit.terminal
            ? l.arrivalLastArrTimetable(t)
            : l.arrivalLastTimetable(formatTime(visit.leaves ?? time!, op));
      }
      return switch (leftHow(visit)) {
        LeftHow.departed => l.arrivalDeparted(t),
        LeftHow.arrived => l.arrivalArrived(t),
        _ => l.arrivalPassed(t),
      };
    case VisitKind.atStop:
      return l.arrivalAtStop;
    case VisitKind.delayed:
      return l.arrivalDelayed(visit.delay.inMinutes, t);
    case VisitKind.onTheWay:
    case VisitKind.scheduled:
      if (time == null) return t;
      final minutes = (time.difference(now).inSeconds / 60).ceil();
      // At the trip's first stop the bus departs.
      final origin = visit.origin;
      final waiting = visit.kind == VisitKind.scheduled || visit.tripPhase == TripPhase.notStarted;
      if (waiting && minutes > 60) {
        return origin ? l.arrivalDepartsScheduled(t) : l.arrivalScheduled(t);
      }
      // Without live data never "arriving". Timetable only: "soon by the
      // timetable" from 3 min before until it counts as gone; a planned
      // trip waiting for its bus: just its time once that is past.
      if (visit.kind == VisitKind.scheduled && visit.timetableOnly && minutes <= soonWithinMinutes && !visit.overdue(now)) {
        return origin ? l.arrivalDepartsNowTimetable(t) : l.arrivalDueTimetable(t);
      }
      if (minutes <= 0 && visit.kind == VisitKind.scheduled) {
        return origin ? l.arrivalDepartsScheduled(t) : l.arrivalScheduled(t);
      }
      if (minutes <= soonWithinMinutes && visit.kind != VisitKind.scheduled) {
        return origin ? l.arrivalDepartsSoon(t) : l.arrivalDue(t);
      }
      return origin ? l.arrivalDepartsInMinutes(minutes, t) : l.arrivalInMinutes(minutes, t);
  }
}

String phaseText(BuildContext context, TripPhase phase) => switch (phase) {
  TripPhase.notStarted => context.l10n.phaseNotStarted,
  TripPhase.onTheWay => context.l10n.phaseOnTheWay,
  TripPhase.finished => context.l10n.phaseFinished,
  TripPhase.cancelled => context.l10n.phaseCancelled,
};

/// "As of 07:31", or why the data is older: offline or not updated.
class UpdatedLine extends StatelessWidget {
  const UpdatedLine({super.key, this.onlyWhenOld = false});

  /// Nothing while the data is fresh; only offline or not updated
  /// (rider-app#87: no permanent "as of" row on the route screen).
  final bool onlyWhenOld;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fetchedAt = state.updatedAt;
    if (fetchedAt == null) return const SizedBox.shrink();
    final t = formatLocalTime(fetchedAt);
    // Also while the start shows the cache and still reads (rider-app#183):
    // the times have no live mark then, and this line says why.
    final stale = !state.liveFresh;
    if (onlyWhenOld && !stale) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final l = context.l10n;
    // Calm, not red: the data is only older. The text stays muted; the icon
    // takes the brand's 'unknown' colour so the state is still visible.
    final color = scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          Icon(
            state.offline || state.serverError
                ? Icons.cloud_off
                : stale
                ? Icons.sync
                : Icons.update,
            size: 16,
            color: stale ? context.brand.unknown : color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              state.offline
                  ? l.offlineAsOf(t)
                  : state.serverError
                  ? l.notUpdatedAsOf(t)
                  : l.asOf(t),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows an error from an API call as a snack bar.
void showError(BuildContext context, Object error) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final l = context.l10n;
  final text = switch (error) {
    OfflineException() => l.offlineError,
    LimitException() => limitMessage(l, error),
    _ => l.genericError,
  };
  messenger.showSnackBar(SnackBar(content: Text(text)));
}

/// What to tell the rider when the server refused a write over one of its
/// limits (rider-app#96); a plain generic text for any other limit.
String limitMessage(AppLocalizations l, LimitException e) => switch (e) {
  LimitException(key: LimitException.followsPerDevice, max: final int max) => l.limitFollows(max),
  LimitException(key: LimitException.routesPerFollow, max: final int max) => l.limitRoutesPerFollow(max),
  LimitException(key: LimitException.triggerValue) => l.limitTrigger,
  _ => l.limitGeneric,
};

/// The Buspilot symbol ("Arrival"). Decorative: the name is always next to it.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/brand/symbol.png', width: size, height: size, excludeFromSemantics: true);
}

/// An icon for an operator's contact link.
IconData operatorLinkIcon(String url) {
  if (url.startsWith('tel:')) return Icons.phone_outlined;
  if (url.startsWith('mailto:')) return Icons.mail_outline;
  return Icons.open_in_new;
}

/// Opens an operator's contact link in the phone's app for it.
Future<void> openOperatorLink(BuildContext context, OperatorLink link) async {
  final uri = Uri.tryParse(link.url);
  // The server allows only https, mailto and tel; check again here.
  if (uri == null || !{'https', 'mailto', 'tel'}.contains(uri.scheme)) return;
  await openExternalUri(context, uri);
}

/// Opens where a rider gets a newer version of the app: the app's page in
/// the Play Store app on Android (the https listing when no app handles
/// `market://`), the website elsewhere (no App Store listing yet).
Future<void> openStorePage(BuildContext context) async {
  if (AppScope.read(context).platform == 'android') {
    try {
      if (await launchUrl(Uri.parse(AppConfig.playStoreAppUrl), mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // No store app on the phone: the https listing below.
    }
    if (!context.mounted) return;
    return openExternalUri(context, Uri.parse(AppConfig.playStoreUrl));
  }
  return openExternalUri(context, Uri.parse(AppConfig.websiteUrl));
}

/// Opens [uri] in the phone's app for it (browser, mail, phone); a short
/// note when there is none: [failMessage], or the generic one.
Future<void> openExternalUri(BuildContext context, Uri uri, {String? failMessage}) async {
  bool ok;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (e) {
    ok = false; // No app for mailto: or tel:, for example.
  }
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failMessage ?? context.l10n.genericError)));
  }
}
