import '../data/models.dart';
import 'local_store.dart';

/// Operator news as the rider sees it: hidden categories and what is
/// unread. Part of `AppState` (rider-app#130).
class News {
  News({required this.store, required this.catalog, required this.clock, required this.onChanged});

  final LocalStore store;

  /// The catalog shown now (its posts).
  final Catalog Function() catalog;
  final DateTime Function() clock;
  final void Function() onChanged;

  /// Post categories the rider hid in the news list.
  Set<PostCategory> get hiddenCategories => store.hiddenCategories;

  Future<void> setCategoryHidden(PostCategory category, bool hidden) async {
    final next = {...store.hiddenCategories};
    hidden ? next.add(category) : next.remove(category);
    await store.setHiddenCategories(next);
    onChanged();
  }

  /// Posts to show: newest first, without hidden categories and without
  /// posts that expired since they were loaded.
  List<Post> get shownPosts {
    final hidden = hiddenCategories;
    final now = clock();
    return [
      for (final p in catalog().posts)
        if (!hidden.contains(p.category) && p.shownAt(now)) p,
    ];
  }

  /// Number of shown posts published after the news screen was last opened.
  int get unreadPosts {
    final read = store.newsReadAt;
    return shownPosts
        .where((p) => read == null || p.publishedAt.isAfter(read))
        .length;
  }

  /// The news screen was opened.
  Future<void> markRead() async {
    await store.setNewsReadAt(clock());
    onChanged();
  }
}
