import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'settings_screen.dart' show sendFeedback;
import 'widgets.dart';

/// At the top of the home screen while Buspilot is a public beta
/// (rider-app#254): what already works, and a way to tell us about problems.
/// Not on the iPhone: Apple takes no betas into the App Store.
/// Closed, it stays away; "Send feedback" stays in the settings.
class BetaNote extends StatefulWidget {
  const BetaNote({super.key});

  @override
  State<BetaNote> createState() => _BetaNoteState();
}

class _BetaNoteState extends State<BetaNote> {
  void _close() {
    final store = AppScope.read(context).store;
    setState(() {
      store.setBetaNoteClosed();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.platform == 'ios' || state.store.betaNoteClosed) return const SizedBox.shrink();
    final l = context.l10n;
    return Card(
      key: const Key('beta-note'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(l.betaNoteTitle, style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                  key: const Key('beta-note-close'),
                  tooltip: l.updateNoticeClose,
                  icon: const Icon(Icons.close),
                  onPressed: _close,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              // Timetables only once the search is on the screen, too.
              child: Text(state.areas.available ? l.betaNoteBody : l.betaNoteBodyNoSearch),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: const Key('beta-note-feedback'),
                onPressed: () => sendFeedback(context),
                icon: const Icon(Icons.mail_outline),
                label: Text(l.feedback),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
