import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'widgets.dart';

/// At the top of the home screen when a newer version is in the store
/// (rider-app#120): the app still works, so a small card the rider can
/// close, not a screen. Closed, it stays away for a few days
/// ([AppState.updateNoticePause]) or until an even newer build comes out.
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Card(
      key: const Key('update-notice'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
        child: Row(
          children: [
            const Icon(Icons.system_update_outlined),
            const SizedBox(width: 12),
            Expanded(child: Text(l.updateNoticeText)),
            TextButton(
              key: const Key('update-notice-open'),
              onPressed: () => openStorePage(context),
              child: Text(l.updateNoticeButton),
            ),
            IconButton(
              key: const Key('update-notice-close'),
              tooltip: l.updateNoticeClose,
              icon: const Icon(Icons.close),
              onPressed: () => AppScope.read(context).closeUpdateNotice(),
            ),
          ],
        ),
      ),
    );
  }
}
