// Operator news posts.
import 'core.dart';

/// `post.category`. Riders hide categories in the news list.
enum PostCategory { cancellation, delay, general, event }

PostCategory parsePostCategory(Object? value) => switch (value) {
  'cancellation' => PostCategory.cancellation,
  'delay' => PostCategory.delay,
  'event' => PostCategory.event,
  _ => PostCategory.general,
};

class Post {
  Post(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get operatorId => json['operator_id'] as String;
  String? get routeId => json['route_id'] as String?;
  I18nText get title => I18nText.fromJson(json['title']);
  I18nText get body => I18nText.fromJson(json['body']);
  PostCategory get category => parsePostCategory(json['category']);
  DateTime get publishedAt => DateTime.parse(json['published_at'] as String);

  /// When the post is taken down by itself (null: never).
  DateTime? get expiresAt => DateTime.tryParse(json['expires_at'] as String? ?? '');

  /// Whether the post is still shown at [now]: not expired. The server
  /// hides an expired post by itself and reports its expiry within about a
  /// minute (server#258), but a phone offline or in that minute would still
  /// show it, so the app compares the time itself. Not
  /// the publishing time: the server returns only published posts, and a
  /// phone clock a little behind must not hide a new one.
  bool shownAt(DateTime now) => expiresAt == null || expiresAt!.isAfter(now);
}
