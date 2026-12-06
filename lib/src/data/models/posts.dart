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
}
