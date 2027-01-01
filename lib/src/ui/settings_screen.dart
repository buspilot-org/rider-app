import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/models.dart';
import '../data/route_editions.dart';
import '../platform/app_info.dart';
import '../state/app_state.dart';
import 'find/area_data_screen.dart';
import 'home_screen.dart';
import 'language_screen.dart';
import 'operator_screen.dart';
import 'page_width.dart';
import 'privacy_screen.dart';
import 'route_screen.dart';
import 'widgets.dart';

const sourceCodeUrl = 'https://github.com/buspilot-org/rider-app';
const feedbackEmail = 'hello@buspilot.org';

/// buspilot.org in the app's language (Japanese at the root, English under /en/).
Uri websiteUri(String lang, [String path = '']) =>
    Uri.parse(lang == 'ja' ? 'https://buspilot.org/$path' : 'https://buspilot.org/en/$path');

/// An email to [feedbackEmail] with only the app version and the phone's
/// system in it, below room for the message (rider-app#103).
Uri feedbackUri({required String subject, required String info}) => Uri(
  scheme: 'mailto',
  path: feedbackEmail,
  // Not queryParameters: that writes spaces as "+", which mail apps show.
  query: 'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent('\n\n\n---\n$info\n')}',
);

/// Settings in four groups (rider-app#103): Display, Your buses, Privacy and
/// data, About Buspilot. Longer content has its own page.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final catalog = state.catalog;
    final members = catalog.memberOperatorIds;
    // Added from a QR code; a joined operator's routes are on its page.
    final publicRoutes = catalog.eachLineOnce([
      for (final r in catalog.routes)
        if (catalog.editionsOf(r.id).any(catalog.publicRouteIds.contains) && !members.contains(r.operatorId)) r,
    ], state.clock());
    final joined = catalog.operators.where((o) => members.contains(o.id)).toList();
    final theme = Theme.of(context);

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      // Screen readers can jump from group to group (#103).
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l.settingsTitle)),
      body: PageListView(
        children: [
          // Display
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(l.settingsLanguage),
            subtitle: Text(languageName(context, state.preferences.chosenLanguage)),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const LanguageScreen(onboarding: false)),
            ),
          ),
          const ThemeChoice(),

          // Your buses
          header(l.settingsYourBuses),
          if (joined.isEmpty && publicRoutes.isEmpty) const _NoBuses(),
          for (final op in joined)
            ListTile(
              key: ValueKey('operator-${op.id}'),
              leading: OperatorAvatar(operator: op),
              title: Text(op.name.resolve(context.lang)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => OperatorScreen(operatorId: op.id)),
              ),
            ),
          if (publicRoutes.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                l.settingsPublicRoutes,
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            for (final r in publicRoutes)
              ListTile(
                key: ValueKey('public-route-${r.id}'),
                leading: OperatorAvatar(operator: catalog.operator(r.operatorId)),
                title: Text(r.name.resolve(context.lang)),
                subtitle: Text(catalog.operator(r.operatorId)?.name.resolve(context.lang) ?? ''),
                trailing: TextButton(onPressed: () => _removeRoute(context, r), child: Text(l.removeRoute)),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => RouteScreen(routeId: r.id)),
                ),
              ),
          ],
          if (state.areas.catalogue != null)
            ListTile(
              key: const ValueKey('area-data'),
              leading: const Icon(Icons.table_chart_outlined),
              title: Text(l.settingsTimetableData),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AreaDataScreen())),
            ),

          // Privacy and data: the text, the policy link and "Delete my data"
          // on their own page.
          header(l.settingsPrivacy),
          ListTile(
            key: const ValueKey('privacy'),
            leading: const Icon(Icons.privacy_tip_outlined),
            title: Text(l.privacyRowTitle),
            subtitle: Text(l.privacyRowSubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PrivacyScreen())),
          ),

          // About Buspilot
          header(l.settingsAbout),
          // The app's release notes (rider-app#121); a dot while a newer
          // version is in the store.
          ListTile(
            key: const ValueKey('whats-new'),
            // Screen readers say the dot after the title, with the subtitle.
            leading: NewerBuildDot(
              show: state.version.newerBuildInStore,
              announce: false,
              child: const Icon(Icons.new_releases_outlined),
            ),
            title: Text(l.whatsNew),
            subtitle: Text(
              l.whatsNewSubtitle,
              semanticsLabel: state.version.newerBuildInStore ? '${l.whatsNewSubtitle}\n${l.whatsNewNewerBuild}' : null,
            ),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => openExternalUri(context, Uri.parse(AppConfig.updatesUrl(context.lang))),
          ),
          ListTile(
            key: const ValueKey('website'),
            leading: const Icon(Icons.public),
            title: Text(l.websiteLink),
            subtitle: const Text('buspilot.org'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => openExternalUri(context, websiteUri(context.lang)),
          ),
          ListTile(
            key: const ValueKey('feedback'),
            leading: const Icon(Icons.mail_outline),
            title: Text(l.feedback),
            subtitle: Text(l.feedbackHint),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => sendFeedback(context),
          ),
          ListTile(
            leading: const Icon(Icons.code),
            title: Text(l.sourceCode),
            subtitle: const Text(sourceCodeUrl),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => openExternalUri(context, Uri.parse(sourceCodeUrl)),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(l.licenses),
            onTap: () async {
              final info = await _appInfo();
              if (!context.mounted) return;
              showLicensePage(context: context, applicationName: l.appTitle, applicationVersion: info?.version);
            },
          ),
          const _VersionTile(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _removeRoute(BuildContext context, BusRoute route) async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.removeRouteConfirmTitle(route.name.resolve(context.lang))),
        content: Text(l.removeRouteConfirmBody(AppScope.read(context).alertsWord)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.removeRoute)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await AppScope.read(context).follows.leavePublicRoute(route);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

/// Opens the feedback email: from the settings and the beta note.
Future<void> sendFeedback(BuildContext context) async {
  final l = context.l10n;
  final info = await _appInfo();
  if (!context.mounted) return;
  final uri = feedbackUri(
    subject: l.feedbackSubject,
    info: l.feedbackBodyInfo(info?.version ?? '?', info?.system ?? '?'),
  );
  // No mail app: say where to write instead (#103).
  await openExternalUri(context, uri, failMessage: l.feedbackNoMailApp(feedbackEmail));
}

/// The app version and system, or null when the phone did not say.
Future<AppInfo?> _appInfo() async {
  try {
    return await AppInfo.load();
  } catch (_) {
    return null;
  }
}

/// No bus service and no route from a QR code yet: how to join, the same
/// way as on the home screen.
class _NoBuses extends StatelessWidget {
  const _NoBuses();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      key: const ValueKey('no-buses'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.homeEmptyTitle, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(l.settingsNoBusesBody),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => openJoin(context),
            icon: const Icon(Icons.qr_code),
            label: Text(l.joinTitle),
          ),
        ],
      ),
    );
  }
}

/// The app version, for feedback and support.
class _VersionTile extends StatefulWidget {
  const _VersionTile();

  @override
  State<_VersionTile> createState() => _VersionTileState();
}

class _VersionTileState extends State<_VersionTile> {
  late final Future<AppInfo?> _info = _appInfo();

  @override
  Widget build(BuildContext context) => FutureBuilder<AppInfo?>(
    future: _info,
    builder: (context, snapshot) => ListTile(
      key: const ValueKey('app-version'),
      leading: const Icon(Icons.info_outline),
      title: Text(context.l10n.appVersion),
      subtitle: Text(snapshot.data?.version ?? ''),
    ),
  );
}

/// A small dot on [child] while a newer version of the app is in the store
/// (rider-app#121): on "What's new" here and on the settings button. Screen
/// readers say it, unless [announce] is false because the caller says it
/// elsewhere.
class NewerBuildDot extends StatelessWidget {
  const NewerBuildDot({super.key, required this.show, required this.child, this.announce = true});

  final bool show;
  final bool announce;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!show) return child;
    final dot = Badge(key: const Key('newer-build-dot'), child: child);
    return announce ? Semantics(label: context.l10n.whatsNewNewerBuild, child: dot) : dot;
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
              selected: {state.preferences.themeMode},
              onSelectionChanged: (s) => unawaited(AppScope.read(context).preferences.setThemeMode(s.single)),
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
