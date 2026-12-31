import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// The live times and alerts of a follow are paused (server#260): what that
/// means for the rider, and who knows whether the bus runs. The times beside
/// it are the timetable's.
class FollowPausedNote extends StatelessWidget {
  const FollowPausedNote({super.key, required this.operator});

  final Operator? operator;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final alerts = AppScope.of(context).alertsWord;
    final name = operator?.name.resolve(context.lang) ?? '';
    return Semantics(
      liveRegion: true,
      child: Text(
        name.isEmpty ? l.followPausedNoName(alerts) : l.followPaused(name, alerts),
        key: const ValueKey('follow-paused'),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.brand.unknownText),
      ),
    );
  }
}
