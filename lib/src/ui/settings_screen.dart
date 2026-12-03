import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'find/area_data_screen.dart';
import 'language_screen.dart';
import 'route_link.dart';
import 'widgets.dart';

const sourceCodeUrl = 'https://github.com/buspilot-org/rider-app';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final catalog = state.catalog;
    final members = catalog.memberOperatorIds;
    // Added from a QR code; a joined operator's routes are left with it.
    final publicRoutes = [
      for (final r in catalog.routes)
        if (catalog.publicRouteIds.contains(r.id) && !members.contains(r.operatorId)) r,
    ];
    final theme = Theme.of(context);

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(text, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l.settingsTitle)),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(l.settingsLanguage),
            subtitle: Text(languageName(context, state.chosenLanguage)),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const LanguageScreen(onboarding: false)),
            ),
          ),
          const ThemeChoice(),
          // Only QR-code routes: no empty operators header above them.
          if (members.isNotEmpty || publicRoutes.isEmpty) header(l.settingsOperators),
          if (members.isEmpty && publicRoutes.isEmpty)
            ListTile(title: Text(l.homeEmptyTitle)),
          for (final op in catalog.operators.where((o) => members.contains(o.id)))
            ListTile(
              leading: OperatorAvatar(operator: op),
              title: Text(op.name.resolve(context.lang)),
              trailing: TextButton(
                onPressed: () => _leave(context, op.id, op.name.resolve(context.lang)),
                child: Text(l.leave),
              ),
            ),
          if (publicRoutes.isNotEmpty) ...[
            header(l.settingsPublicRoutes),
            for (final r in publicRoutes)
              ListTile(
                key: ValueKey('public-route-${r.id}'),
                leading: OperatorAvatar(operator: catalog.operator(r.operatorId)),
                title: Text(r.name.resolve(context.lang)),
                subtitle: Text(catalog.operator(r.operatorId)?.name.resolve(context.lang) ?? ''),
                trailing: TextButton(onPressed: () => _removeRoute(context, r), child: Text(l.removeRoute)),
                // The route itself (#102).
                onTap: canOpenRoute(catalog, r.id) ? () => openRoute(context, r.id) : null,
              ),
          ],
          if (state.areas.catalogue != null)
            ListTile(
              key: const ValueKey('area-data'),
              leading: const Icon(Icons.table_chart_outlined),
              title: Text(l.dataTitle),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AreaDataScreen())),
            ),
          header(l.settingsPrivacy),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(l.privacyText),
          ),
          ListTile(
            leading: Icon(Icons.delete_forever_outlined, color: theme.colorScheme.error),
            title: Text(l.deleteData, style: TextStyle(color: theme.colorScheme.error)),
            onTap: () => _delete(context),
          ),
          header(l.settingsAbout),
          ListTile(
            leading: const Icon(Icons.code),
            title: Text(l.sourceCode),
            subtitle: const Text(sourceCodeUrl),
            onTap: () => launchUrl(Uri.parse(sourceCodeUrl), mode: LaunchMode.externalApplication),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(l.licenses),
            onTap: () => showLicensePage(context: context, applicationName: l.appTitle),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _leave(BuildContext context, String operatorId, String name) async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.leaveConfirmTitle(name)),
        content: Text(l.leaveConfirmBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.leave)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await AppScope.read(context).leaveOperator(operatorId);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _removeRoute(BuildContext context, BusRoute route) async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.removeRouteConfirmTitle(route.name.resolve(context.lang))),
        content: Text(l.removeRouteConfirmBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.removeRoute)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await AppScope.read(context).leavePublicRoute(route);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.deleteConfirmTitle),
        content: Text(l.deleteConfirmBody),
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

/// Screen colours: Auto (follows the phone), Light or Dark. The same three
/// labels as in the crew app, Office and the website.
class ThemeChoice extends StatelessWidget {
  const ThemeChoice({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.contrast, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(width: 16),
              // Read once, as the label of the buttons below.
              Expanded(child: ExcludeSemantics(child: Text(l.settingsTheme, style: Theme.of(context).textTheme.bodyLarge))),
            ],
          ),
          const SizedBox(height: 8),
          // Screen readers say what the three buttons choose.
          Semantics(
            container: true,
            label: l.settingsTheme,
            child: SegmentedButton<ThemeMode>(
              key: const Key('theme-choice'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(l.themeAuto, key: const Key('theme-system')),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text(l.themeLight, key: const Key('theme-light')),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text(l.themeDark, key: const Key('theme-dark')),
                ),
              ],
              selected: {state.themeMode},
              onSelectionChanged: (s) => unawaited(AppScope.read(context).setThemeMode(s.single)),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l.themeAutoHint,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
