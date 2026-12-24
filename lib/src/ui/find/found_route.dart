// Taking a public route found in search into the app (server#113), like
// scanning its QR code: then it has its live map, alerts and a place on home.

import 'package:material_ui/material_ui.dart';

import '../../state/app_state.dart';
import '../widgets.dart';

/// Adds route [routeId] unless the rider has it already. False when it could
/// not be added; the rider has been told why.
Future<bool> addFoundRoute(BuildContext context, String routeId) async {
  final l = context.l10n;
  final PublicOpenResult result;
  try {
    result = await AppScope.read(context).links.add(routeId);
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
  final problem = switch (result.status) {
    PublicOpenStatus.opened => null,
    PublicOpenStatus.ended => l.foundRouteEnded,
    PublicOpenStatus.limitReached => l.foundRouteLimit,
    PublicOpenStatus.rateLimited => l.foundRouteWait,
  };
  if (problem != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
  }
  return problem == null;
}
