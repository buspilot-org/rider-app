import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'route_screen.dart';
import 'widgets.dart';

/// Whether the rider may open [routeId]: only routes in the catalog, which
/// the server already limits to the routes this device can see (#102). The
/// route screen itself decides whether its map is shown (`canSeeMap`).
bool canOpenRoute(Catalog catalog, String? routeId) => routeId != null && catalog.route(routeId) != null;

/// Opens the route screen of [routeId], with the trip of a visit selected
/// where there is one ([tripInstanceId] or [tripKey]) and the stop at
/// [highlightSequence] of [patternId] marked (#102).
Future<void> openRoute(
  BuildContext context,
  String routeId, {
  String? patternId,
  int? highlightSequence,
  String? tripInstanceId,
  String? tripKey,
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => RouteScreen(
      routeId: routeId,
      patternId: patternId,
      highlightSequence: highlightSequence,
      tripInstanceId: tripInstanceId,
      tripKey: tripKey,
    ),
  ),
);

/// A [RouteBadge] that opens its route (#102): a 48 px tap target, a
/// tooltip, and read out as a button. A route the rider cannot open stays a
/// plain badge.
class RouteLink extends StatelessWidget {
  const RouteLink({
    super.key,
    required this.route,
    this.patternId,
    this.highlightSequence,
    this.tripInstanceId,
    this.tripKey,
    this.whole = false,
  });

  final BusRoute route;
  final String? patternId;
  final int? highlightSequence;
  final String? tripInstanceId;
  final String? tripKey;

  /// The badge shows a long name in further lines ([RouteBadge.whole]).
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final catalog = AppScope.of(context).catalog;
    final badge = RouteBadge(route: route, whole: whole);
    if (!canOpenRoute(catalog, route.id)) return badge;
    final label = context.l10n.routeOpen(routeChipLabel(route, context.lang));
    void open() => openRoute(
      context,
      route.id,
      patternId: patternId,
      highlightSequence: highlightSequence,
      tripInstanceId: tripInstanceId,
      tripKey: tripKey,
    );
    // One node for screen readers: "See route A", a button.
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      // A node of its own, so a card or app bar around it does not merge
      // into the button.
      child: Semantics(
        container: true,
        button: true,
        label: label,
        onTap: open,
        excludeSemantics: true,
        child: InkWell(
          key: ValueKey('route-link-${route.id}'),
          borderRadius: BorderRadius.circular(8),
          excludeFromSemantics: true,
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Align(widthFactor: 1, heightFactor: 1, child: badge),
            ),
          ),
        ),
      ),
    );
  }
}
