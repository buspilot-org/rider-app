import 'dart:convert';

import 'models.dart';
import 'publisher_notices.dart';

/// The parts of an operator's catalog that have a version (server#253):
/// `timetable` (patterns, stops of patterns, trips, calendars, shapes),
/// `places` (the operator, its links, routes and stops) and `posts`.
const catalogParts = ['timetable', 'places', 'posts'];

/// Catalog versions by part ([catalogParts]), or null when [json] has none
/// of them as numbers.
Map<String, int>? parseCatalogVersions(Object? json) {
  if (json is! Map) return null;
  final out = <String, int>{
    for (final p in catalogParts)
      if (json[p] case final num n) p: n.toInt(),
  };
  return out.isEmpty ? null : out;
}

/// One message of the engine's topic stream (`GET /v1/live/stream`,
/// server#253): live state as data, catalog changes as small notices.
sealed class LiveStreamEvent {
  const LiveStreamEvent();
}

/// New trip views of a `route:` topic (all of the route's trips, or with
/// [partial] only those that changed, and the ids of trips that left the
/// view in [removed]) or of a `trip:` topic (the one trip).
class LiveStreamData extends LiveStreamEvent {
  const LiveStreamData(this.trips, {this.topic, this.partial = false, this.removed = const [], this.notices});
  final List<Json> trips;

  /// The topic's name (`route:<id>`, `trip:<id>`): uuids in lower case, refs
  /// of imported routes as they are.
  final String? topic;
  final bool partial;
  final List<String> removed;

  /// The publisher's notices on an imported route now (server#91); null when a
  /// [partial] message says nothing about them.
  final List<PublisherNotice>? notices;
}

/// `event: operator`: an operator's catalog versions moved (or the first
/// message after connecting).
class LiveStreamOperator extends LiveStreamEvent {
  const LiveStreamOperator(this.operatorId, this.versions);
  final String operatorId;
  final Map<String, int> versions;
}

/// `event: search`: the version of the catalogue of operators listed in
/// search (server#113), on connecting and when it changes.
class LiveStreamSearch extends LiveStreamEvent {
  const LiveStreamSearch(this.catalogue);
  final String catalogue;
}

/// `event: me`: short hashes of what decides the viewer's own data
/// (`access`, `trips`, `follows`), compared, never decoded.
class LiveStreamMe extends LiveStreamEvent {
  const LiveStreamMe(this.hashes);
  final Map<String, String> hashes;
}

/// `event: gone`: one topic is no longer visible (`not_found`) or its trip
/// is over (`trip_ended`); the stream goes on for the others.
class LiveStreamGone extends LiveStreamEvent {
  const LiveStreamGone(this.topic, this.reason);
  final String topic;
  final String reason;
}

/// `event: end` with its reason (`token_expired`, `not_found`,
/// `unavailable`, `shutdown`): the stream ends.
class LiveStreamEnd extends LiveStreamEvent {
  const LiveStreamEnd(this.reason);
  final String reason;
}

/// `retry:` from the server: the delay before reconnecting.
class LiveStreamRetry extends LiveStreamEvent {
  const LiveStreamRetry(this.delay);
  final Duration delay;
}

/// Server-Sent Events from [lines] as [LiveStreamEvent]s. Comments
/// (`: ping`), unknown events and newer formats (`v` other than 1) are
/// skipped.
Stream<LiveStreamEvent> parseServerSentEvents(Stream<String> lines) async* {
  String? event;
  final data = StringBuffer();
  await for (final line in lines) {
    if (line.isEmpty) {
      final name = event ?? 'message';
      final text = data.toString();
      event = null;
      data.clear();
      if (text.isEmpty) continue;
      final Object? json;
      try {
        json = jsonDecode(text);
      } on FormatException {
        continue;
      }
      if (json is! Map) continue;
      if (name == 'end') {
        yield LiveStreamEnd(json['reason'] as String? ?? 'unknown');
        return;
      }
      final e = topicEvent(name, json.cast<String, dynamic>());
      if (e != null) yield e;
      continue;
    }
    if (line.startsWith(':')) continue;
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    switch (field) {
      case 'event':
        event = value;
      case 'data':
        // A server that never ends an event must not fill the memory.
        if (data.length > 1 << 20) {
          data.clear();
          continue;
        }
        if (data.isNotEmpty) data.write('\n');
        data.write(value);
      case 'retry':
        final ms = int.tryParse(value);
        if (ms != null) yield LiveStreamRetry(Duration(milliseconds: ms));
    }
  }
}

/// The event [name] with [json] as data, or null when unknown or of a
/// newer format.
LiveStreamEvent? topicEvent(String name, Json json) {
  final topic = switch (json['topic']) {
    // `route:<feed key>:<GTFS id>`: the case of a ref counts.
    final String t when t.startsWith('route:') && isImportedId(t.substring('route:'.length)) => t,
    final String t => t.toLowerCase(),
    _ => null,
  };
  switch (name) {
    case 'route' when json['v'] == 1:
      return LiveStreamData(
        [for (final t in json['trips'] as List? ?? const []) if (t is Map) t.cast<String, dynamic>()],
        topic: topic,
        partial: json['partial'] == true,
        removed: [for (final id in json['removed'] as List? ?? const []) if (id is String) id],
        notices: json['partial'] == true && !json.containsKey('notices') ? null : parseNotices(json['notices']),
      );
    case 'trip' when json['v'] == 1 && json['trip'] is Map:
      return LiveStreamData([(json['trip'] as Map).cast<String, dynamic>()], topic: topic);
    case 'operator' when json['v'] == 1 && topic != null && topic.startsWith('operator:'):
      final versions = parseCatalogVersions(json['versions']);
      return versions == null ? null : LiveStreamOperator(topic.substring('operator:'.length), versions);
    case 'search' when json['v'] == 1:
      final version = json['catalogue'];
      return version is String && version.isNotEmpty ? LiveStreamSearch(version) : null;
    case 'me' when json['v'] == 1:
      return LiveStreamMe({
        for (final k in const ['access', 'trips', 'follows'])
          if (json[k] case final String h) k: h,
      });
    case 'gone' when topic != null:
      return LiveStreamGone(topic, json['reason'] as String? ?? 'not_found');
  }
  return null;
}
