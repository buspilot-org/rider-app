import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/route_editions.dart';
import '../state/app_state.dart';
import 'news_screen.dart';
import 'page_width.dart';
import 'route_screen.dart';
import 'widgets.dart';

/// How many of the operator's newest posts its page shows; the rest are on
/// the news screen.
const _newsShown = 3;

/// One joined bus service (rider-app#103): its name and logo, its routes,
/// its newest news, its links, and "Leave" at the bottom, away from the
/// list in settings where it was easy to hit by mistake.
class OperatorScreen extends StatefulWidget {
  const OperatorScreen({super.key, required this.operatorId});

  final String operatorId;

  @override
  State<OperatorScreen> createState() => _OperatorScreenState();
}

class _OperatorScreenState extends State<OperatorScreen> {
  // The last known service, its routes and news: still shown while the page
  // slides out after leaving (#103), instead of a blank page.
  Operator? _op;
  List<BusRoute> _routes = const [];
  List<Post> _posts = const [];
  bool _closing = false;

  /// The service is no longer joined (left here, or elsewhere while this
  /// page is open): close the page, once.
  void _close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      final navigator = Navigator.of(context);
      // Covered by another page (a route screen): take this one out below it.
      route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final catalog = state.catalog;
    final theme = Theme.of(context);
    final lang = context.lang;

    final live = catalog.operator(widget.operatorId);
    if (live != null && catalog.memberOperatorIds.contains(widget.operatorId)) {
      _op = live;
      _routes = catalog.eachLineOnce(catalog.routes.where((r) => r.operatorId == live.id), state.clock());
      _posts = state.news.shownPosts.where((p) => p.operatorId == live.id).toList();
    } else {
      _close();
    }
    final op = _op;
    if (op == null) return Scaffold(appBar: AppBar());
    final name = op.name.resolve(lang);
    final routes = _routes;
    final posts = _posts;
    final links = op.links;

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      // Screen readers can jump from group to group (#103).
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: PageListView(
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
                title: badgeSaysName(r, lang)
                    ? Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: RouteBadge(route: r),
                      )
                    : Text(r.name.resolve(lang)),
                trailing: badgeSaysName(r, lang) ? null : BadgeBeside(child: RouteBadge(route: r)),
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
              onPressed: _closing ? null : () => _leave(context, op.id, name),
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
        content: Text(l.leaveConfirmBody(AppScope.read(context).alertsWord)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.leave)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await AppScope.read(context).follows.leaveOperator(operatorId);
    } catch (e) {
      if (context.mounted) showError(context, e);
      return;
    }
    // Back to settings: this service is no longer joined.
    if (mounted) _close();
  }
}
