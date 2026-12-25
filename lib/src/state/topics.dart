import '../data/live_api.dart';
import '../data/models.dart' show isImportedId;

/// The engine's limits for one topic stream (README "Topic stream"): at
/// most 100 topics, of which at most 20 route and trip topics.
const maxTopics = 100;
const maxViewTopics = 20;

/// The topics of the app's one stream, and which routes and trips they
/// stream.
class TopicPlan {
  const TopicPlan(this.topics, this.targets);

  /// `me` first (then `search`), then routes and trips, then operators.
  final List<String> topics;

  /// The routes and trips among [topics]; the others are left to the
  /// slower live poll.
  final Set<LiveTarget> targets;

  /// Same topics, in any order.
  bool sameAs(TopicPlan other) =>
      topics.length == other.topics.length && topics.toSet().containsAll(other.topics);

  static const empty = TopicPlan([], {});
}

/// The topics for the app's stream, by priority: the device's own data
/// (`me`), then routes and trips in the order given (what is on screen
/// first, then what is followed, then the rest), up to [maxViews], then
/// the operators, up to [max] topics in all. Duplicates count once; ids
/// that are neither uuids nor refs of imported routes are left out. Which
/// imported routes are worth a topic the caller decides. [search]: also hear
/// when the operators listed in search change (server#113).
TopicPlan planTopics({
  required List<LiveTarget> targets,
  required Iterable<String> operators,
  Set<String> skip = const {},
  bool search = false,
  int maxViews = maxViewTopics,
  int max = maxTopics,
}) {
  final topics = <String>['me', if (search && !skip.contains('search')) 'search'];
  final chosen = <LiveTarget>{};
  final names = <String>{'me'};
  for (final t in targets) {
    if (chosen.length >= maxViews || topics.length >= max) break;
    if (!(_uuid.hasMatch(t.id) || t.isRoute && isImportedId(t.id)) || skip.contains(t.topic) || !names.add(t.topic)) continue;
    chosen.add(t);
    topics.add(t.topic);
  }
  for (final id in (operators.toSet().toList()..sort())) {
    if (topics.length >= max) break;
    final name = 'operator:${id.toLowerCase()}';
    if (!_uuid.hasMatch(id) || skip.contains(name) || !names.add(name)) continue;
    topics.add(name);
  }
  return TopicPlan(topics, chosen);
}

final _uuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
