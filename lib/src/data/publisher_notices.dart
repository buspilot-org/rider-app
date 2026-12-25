// What a bus company itself tells about its imported routes (server#91): "no
// buses on New Year's Day", a detour. The engine reads it with the company's
// live data and hands on only what counts now.

import 'models.dart';

/// One notice. Its texts are the company's own, mostly in Japanese only, and
/// shown as plain text.
class PublisherNotice {
  const PublisherNotice({
    required this.id,
    required this.title,
    required this.body,
    required this.endsAt,
    this.links = const I18nText({}),
    this.tripIds,
    this.routeIds = const {},
  });

  final String id;

  /// Either may be empty, never both.
  final I18nText title;
  final I18nText body;
  final I18nText links;
  final DateTime endsAt;

  /// The trips (refs) it is about; null: every bus of the route.
  final Set<String>? tripIds;

  /// At a stop: the routes (refs) there that it is about.
  final Set<String> routeIds;

  /// Whether it is about the trip [tripId]; without one, about the whole route.
  bool concerns(String? tripId) => tripIds?.contains(tripId) ?? true;

  bool shownAt(DateTime now) => endsAt.isAfter(now);

  /// The page to read more, in [language] if there is one; https only.
  Uri? link(String language) {
    final uri = Uri.tryParse(links.resolve(language));
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty ? uri : null;
  }

  /// Null when [json] is not a notice with a text and an end.
  static PublisherNotice? _fromJson(Object? json) {
    if (json is! Map) return null;
    final title = _texts(json['title']), body = _texts(json['body']);
    final endsAt = tryParseTime(json['endsAt']);
    if (json['id'] is! String || endsAt == null || title.values.isEmpty && body.values.isEmpty) return null;
    return PublisherNotice(
      id: json['id'] as String,
      title: title,
      body: body,
      links: _texts(json['url']),
      endsAt: endsAt,
      tripIds: json['tripIds'] is List ? _ids(json['tripIds']) : null,
      routeIds: _ids(json['routeIds']),
    );
  }

  static I18nText _texts(Object? json) => I18nText({
    for (final MapEntry(:key, :value) in I18nText.fromJson(json).values.entries)
      if (value.trim().isNotEmpty) key: value.trim(),
  });

  static Set<String> _ids(Object? json) => {
    if (json is List)
      for (final id in json)
        if (id is String) id,
  };
}

/// The `notices` of an engine answer, each id once; none when it has none.
List<PublisherNotice> parseNotices(Object? json) {
  final ids = <String>{};
  return [
    if (json is List)
      for (final n in json)
        if (PublisherNotice._fromJson(n) case final notice? when ids.add(notice.id)) notice,
  ];
}

/// The notices of a stop's poles, the oldest answer first, as one list: each
/// once, with all its routes and its newest text.
List<PublisherNotice> joinNotices(Iterable<PublisherNotice> notices) {
  final byId = <String, PublisherNotice>{};
  for (final n in notices) {
    final before = byId[n.id];
    byId[n.id] = before == null
        ? n
        : PublisherNotice(
            id: n.id,
            title: n.title,
            body: n.body,
            links: n.links,
            endsAt: n.endsAt.isAfter(before.endsAt) ? n.endsAt : before.endsAt,
            tripIds: n.tripIds,
            routeIds: {...before.routeIds, ...n.routeIds},
          );
  }
  // As the engine orders them, whichever pole answered first: they stay in place while somebody reads.
  return byId.values.toList()..sort((a, b) {
    final c = a.endsAt.compareTo(b.endsAt);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
}
