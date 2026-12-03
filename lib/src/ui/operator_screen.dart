import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'news_screen.dart';
import 'route_screen.dart';
import 'widgets.dart';

/// How many of the operator's newest posts its page shows; the rest are on
/// the news screen.
const _newsShown = 3;

/// One joined bus service (rider-app#103): its name and logo, its routes,
/// its newest news, its links, and "Leave" at the bottom, away from the
/// list in settings where it was easy to hit by mistake.
class OperatorScreen extends StatelessWidget {
  const OperatorScreen({super.key, required this.operatorId});

  final String operatorId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final catalog = state.catalog;
    final op = catalog.operator(operatorId);
    final theme = Theme.of(context);
    final lang = context.lang;

    // Gone (left, or removed on the server): nothing to show.
    if (op == null || !catalog.memberOperatorIds.contains(operatorId)) {
      return Scaffold(appBar: AppBar());
    }
    final name = op.name.resolve(lang);
    final routes = catalog.routes.where((r) => r.operatorId == op.id).toList();
    final posts = state.shownPosts.where((p) => p.operatorId == op.id).toList();
    final links = op.links;

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Text(text, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          ListTile(
            leading: OperatorAvatar(operator: op, radius: 24),
            title: Text(name, style: theme.textTheme.titleLarge),
          ),
          if (routes.isNotEmpty) ...[
            header(l.routesHeader),
            for (final r in routes)
              ListTile(
                key: ValueKey('operator-route-${r.id}'),
                // The name once (rider-app#86), as on home.
                title: sameText(routeChipLabel(r, lang), r.name.resolve(lang))
                    ? Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: RouteBadge(route: r),
                      )
                    : Text(r.name.resolve(lang)),
                trailing: sameText(routeChipLabel(r, lang), r.name.resolve(lang)) ? null : RouteBadge(route: r),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RouteScreen(routeId: r.id))),
              ),
          ],
          if (posts.isNotEmpty) ...[
            header(l.newsTitle),
            for (final p in posts.take(_newsShown)) PostCard(post: p),
            if (posts.length > _newsShown)
              ListTile(
                key: const ValueKey('operator-all-news'),
                title: Text(l.operatorAllNews),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NewsScreen())),
              ),
          ],
          if (links.isNotEmpty) ...[
            header(l.linksHeader),
            for (final link in links)
              ListTile(
                leading: Icon(operatorLinkIcon(link.url)),
                title: Text(link.label.resolve(lang)),
                onTap: () => openOperatorLink(context, link),
              ),
          ],
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              key: const ValueKey('operator-leave'),
              style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
              onPressed: () => _leave(context, op.id, name),
              icon: const Icon(Icons.logout),
              label: Text(l.leaveService),
            ),
          ),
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
      return;
    }
    // Back to settings: this service is no longer joined.
    if (context.mounted) Navigator.of(context).maybePop();
  }
}
