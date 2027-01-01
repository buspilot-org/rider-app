import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'page_width.dart';
import 'route_link.dart';
import 'theme.dart';
import 'widgets.dart';

/// Announcements from the operators (newest first) and their links.
class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key, this.highlightPostId});

  /// A post to scroll to and mark (a tapped news notification). Shown even
  /// when its category is hidden in the list.
  final String? highlightPostId;

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  final _highlightKey = GlobalKey();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Opening the screen marks everything read.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Not before the tapped post is there: it would count as read without
      // having been shown ([didChangeDependencies] marks then).
      if (mounted && widget.highlightPostId == null) AppScope.read(context).news.markRead();
    });
  }

  /// The highlighted post was there once: scrolled to only then.
  bool _highlightShown = false;

  /// The catalog as it was when the screen opened.
  late final DateTime? _openedWith = AppScope.read(context).catalogAt;

  /// The tapped post may come only with the refresh behind this screen.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final id = widget.highlightPostId;
    if (id == null || _highlightShown) return;
    final state = AppScope.of(context);
    final before = _openedWith;
    if (!state.catalog.posts.any((p) => p.id == id)) {
      // Refreshed, and it is not there: withdrawn meanwhile. The others
      // were shown.
      // Null: another load was asked for and is not through yet.
      if (state.catalogAt != null && state.catalogAt != before) {
        _highlightShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) AppScope.read(context).news.markRead();
        });
      }
      return;
    }
    _highlightShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppScope.read(context).news.markRead();
      // Came late, and the rider is reading something else: no jump.
      if (_scroll.hasClients && _scroll.offset > 0) return;
      unawaited(_scrollToHighlight());
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The list builds only cards near the screen: page down until the
  /// highlighted card is built, then bring it into view.
  Future<void> _scrollToHighlight() async {
    for (var i = 0; i < 50 && mounted; i++) {
      final card = _highlightKey.currentContext;
      if (card != null && card.mounted) {
        await Scrollable.ensureVisible(card, alignment: 0.1);
        return;
      }
      if (!_scroll.hasClients) return;
      final pos = _scroll.position;
      if (pos.pixels >= pos.maxScrollExtent) return;
      _scroll.jumpTo((pos.pixels + pos.viewportDimension).clamp(0, pos.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final catalog = state.catalog;
    final shown = state.news.shownPosts;
    // Not expired (the server's copy may be older than the expiry).
    final now = state.clock();
    final current = [
      for (final p in catalog.posts)
        if (p.shownAt(now)) p,
    ];
    // The tapped post, also when its category is hidden (newest first, as the list).
    final highlight = widget.highlightPostId;
    final posts = highlight == null || shown.any((p) => p.id == highlight)
        ? shown
        : [
            for (final p in current)
              if (p.id == highlight || shown.contains(p)) p,
          ];
    // Hidden: not shown at all (the tapped post is shown).
    final hiddenCount = current.length - posts.length;
    final withLinks = catalog.operators.where((o) => o.links.isNotEmpty).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(l.newsTitle),
        actions: [
          IconButton(
            key: const Key('news-categories'),
            tooltip: l.newsCategories,
            icon: Badge(
              isLabelVisible: state.news.hiddenCategories.isNotEmpty,
              smallSize: 8,
              // A dot without a number: yamabuki is too faint on the light
              // app bar (under 3:1), so this one is in the brand colour.
              backgroundColor: Theme.of(context).colorScheme.primary,
              child: const Icon(Icons.filter_list),
            ),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              builder: (_) => const _CategorySheet(),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: state.refresh,
        child: PageListView(
          controller: _scroll,
          children: [
            const UpdatedLine(),
            if (posts.isEmpty)
              ListTile(leading: const Icon(Icons.inbox_outlined), title: Text(l.newsEmpty)),
            for (final p in posts)
              PostCard(
                key: p.id == highlight ? _highlightKey : null,
                post: p,
                highlighted: p.id == highlight,
              ),
            if (hiddenCount > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  l.newsHidden(hiddenCount),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (withLinks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
                child: Text(
                  l.linksHeader,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            for (final op in withLinks) ...[
              ListTile(
                leading: OperatorAvatar(operator: op),
                title: Text(op.name.resolve(context.lang)),
              ),
              for (final link in op.links)
                ListTile(
                  contentPadding: const EdgeInsets.only(left: 72, right: 16),
                  leading: Icon(operatorLinkIcon(link.url)),
                  title: Text(link.label.resolve(context.lang)),
                  onTap: () => openOperatorLink(context, link),
                ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// One announcement; also on a bus service's page in settings (#103).
class PostCard extends StatelessWidget {
  const PostCard({super.key, required this.post, this.highlighted = false});
  final Post post;

  /// The post of a tapped notification: outlined in the brand colour.
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final p = post;
    final op = state.catalog.operator(p.operatorId);
    final route = p.routeId == null ? null : state.catalog.route(p.routeId!);
    final lang = context.lang;
    final theme = Theme.of(context);

    return Card(
      shape: highlighted
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: theme.colorScheme.primary, width: 2),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                OperatorAvatar(operator: op, radius: 12),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    op?.name.resolve(lang) ?? '',
                    style: theme.textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // The post is about this route: open it (#102).
                if (route != null) ...[BadgeBeside(child: RouteLink(route: route)), const SizedBox(width: 4)],
                Text(
                  DateFormat.MMMd(lang).add_Hm().format(p.publishedAt.toLocal()),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            CategoryChip(category: p.category),
            const SizedBox(height: 4),
            Text(p.title.resolve(lang), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(p.body.resolve(lang)),
            // The operator did not write this post in the reader's language;
            // machine translation is a follow-up.
            if (!p.title.hasLanguage(lang))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(l.notInYourLanguage, style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}

String categoryName(BuildContext context, PostCategory c) => switch (c) {
  PostCategory.cancellation => context.l10n.postCategoryCancellation,
  PostCategory.delay => context.l10n.postCategoryDelay,
  PostCategory.general => context.l10n.postCategoryGeneral,
  PostCategory.event => context.l10n.postCategoryEvent,
};

IconData categoryIcon(PostCategory c) => switch (c) {
  PostCategory.cancellation => Icons.cancel_outlined,
  PostCategory.delay => Icons.schedule,
  PostCategory.general => Icons.info_outline,
  PostCategory.event => Icons.event_outlined,
};

/// The post's category; cancellations and delays in the error colour.
class CategoryChip extends StatelessWidget {
  const CategoryChip({super.key, required this.category});
  final PostCategory category;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Cancellations in the error colours; delays in the brand's delayed tint.
    final bp = context.brand;
    final (bg, fg) = switch (category) {
      PostCategory.cancellation => (scheme.errorContainer, scheme.onErrorContainer),
      PostCategory.delay => (bp.delayedTint, bp.delayedText),
      _ => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(categoryIcon(category), size: 14, color: fg),
          const SizedBox(width: 4),
          Text(
            categoryName(context, category),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
          ),
        ],
      ),
    );
  }
}

/// Which categories to show in the list (stored on the phone).
class _CategorySheet extends StatelessWidget {
  const _CategorySheet();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final l = context.l10n;
    final hidden = state.news.hiddenCategories;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(l.newsCategories, style: Theme.of(context).textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(l.newsCategoriesNote, style: Theme.of(context).textTheme.bodySmall),
          ),
          for (final c in PostCategory.values)
            CheckboxListTile(
              key: Key('category-${c.name}'),
              secondary: Icon(categoryIcon(c)),
              title: Text(categoryName(context, c)),
              value: !hidden.contains(c),
              onChanged: (shown) => state.news.setCategoryHidden(c, shown == false),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
