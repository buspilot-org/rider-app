import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'page_width.dart';
import 'settings_screen.dart';
import 'widgets.dart';

/// Privacy and data (rider-app#103): what is stored, in short paragraphs,
/// the full policy on buspilot.org and "Delete my data". Its own page so the
/// settings screen stays short.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final paragraphs = l.privacyText.split(RegExp(r'\n\s*\n')).map((p) => p.trim()).where((p) => p.isNotEmpty);
    return Scaffold(
      appBar: AppBar(title: Text(l.settingsPrivacy)),
      body: PageListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          for (final p in paragraphs)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(p, style: theme.textTheme.bodyLarge),
            ),
          ListTile(
            key: const ValueKey('privacy-policy'),
            leading: const Icon(Icons.open_in_new),
            title: Text(l.privacyPolicyLink),
            onTap: () => openExternalUri(context, websiteUri(context.lang, 'privacy/')),
          ),
          const Divider(),
          ListTile(
            leading: Icon(Icons.delete_forever_outlined, color: theme.colorScheme.error),
            title: Text(l.deleteData, style: TextStyle(color: theme.colorScheme.error)),
            onTap: () => _delete(context),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.deleteConfirmTitle),
        content: Text(l.deleteConfirmBody(AppScope.read(context).alertsWord)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(c).colorScheme.error,
              foregroundColor: Theme.of(c).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: Text(l.delete),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final route = ModalRoute.of(context);
    final state = AppScope.read(context);
    // No snack bar from before (for example "Stop followed") on the
    // language screen.
    void removeSnackBars() => messenger
      ..clearSnackBars()
      ..removeCurrentSnackBar();
    removeSnackBars();
    try {
      await state.eraseMyData();
    } catch (e) {
      if (context.mounted) showError(context, e);
      return;
    }
    // Again: an alert may have come in while the server deleted.
    removeSnackBars();
    // Back to home first, and only once every page above it has gone (its
    // transition finished) switch home to the language screen. Switching
    // while a page is still on top breaks heroes on both (#57, #59).
    try {
      await _backToHome(navigator, route);
    } finally {
      // Nothing above home now: an alert that came in on the way back is
      // not carried over to the language screen.
      removeSnackBars();
      state.showLanguageScreenAfterDelete();
    }
  }

  /// Goes back to the first page and waits until the pages above it have
  /// finished going. Again if one was opened meanwhile (a tap on home while
  /// this screen slides away).
  static Future<void> _backToHome(NavigatorState navigator, ModalRoute<Object?>? self) async {
    // This screen may have gone already (back pressed during the delete).
    final waits = <Future<Object?>>[if (self != null && !self.isFirst) self.completed];
    do {
      navigator.popUntil((r) {
        if (!r.isFirst && r is TransitionRoute) waits.add(r.completed);
        return r.isFirst;
      });
      await Future.wait(waits);
      waits.clear();
    } while (navigator.mounted && navigator.canPop());
  }
}
