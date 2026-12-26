/// An arrival alert from the engine (FCM `data`, buspilot-org/server
/// engine/README.md "Push message format", version 1).
enum AlertKind {
  approaching,
  arrived,
  passed,
  delayed,
  cancelled,

  /// A follow ended or lost routes (`type` follow_notice, server#73): the
  /// note is on home.
  followNotice,

  /// A news post the operator sent as a notification (`type` post,
  /// server#136): opens the news with the post.
  news,
}

/// Android notification channels the engine sends to (`channel_id`).
const arrivalAlertsChannel = 'arrival_alerts';
const tripChangesChannel = 'trip_changes';
const newsChannel = 'news';

class PushAlert {
  const PushAlert({
    required this.kind,
    this.routeId,
    this.patternId,
    this.stopId,
    this.stopSequence,
    this.tripInstanceId,
    this.tripId,
    this.postId,
    this.operatorId,
    this.category,
    this.newSubscriptionId,
    this.title,
    this.body,
  });

  final AlertKind kind;
  final String? routeId;
  final String? patternId;
  final String? stopId;
  final int? stopSequence;
  final String? tripInstanceId;

  /// The timetable trip of an imported route's alert (its ref). Imported
  /// alerts name the route, stop and trip by ref (server#174) and have no
  /// pattern id: the app has no database patterns of imported routes.
  final String? tripId;

  /// News ([AlertKind.news]): the post, its operator and its category
  /// (`post_category`, as sent).
  final String? postId;
  final String? operatorId;
  final String? category;

  /// A follow that moved to the new timetable ([AlertKind.followNotice],
  /// server#487): the follow that goes on.
  final String? newSubscriptionId;

  /// The localised notification text from the server (shown in the
  /// foreground).
  final String? title;
  final String? body;

  /// Parses FCM [data]. Returns null for anything the app does not know:
  /// a version other than "1", another message type, an unknown kind
  /// (later additions are ignored, not misread).
  static PushAlert? fromData(
    Map<String, dynamic> data, {
    String? title,
    String? body,
  }) {
    if (data['v'] != '1') return null;
    String? id(String key) {
      final v = data[key];
      return v is String && v.isNotEmpty ? v : null;
    }

    if (data['type'] == 'follow_notice') {
      return PushAlert(
        kind: AlertKind.followNotice,
        newSubscriptionId: id('new_subscription_id'),
        title: title,
        body: body,
      );
    }
    if (data['type'] == 'post') {
      final postId = id('post_id');
      final operatorId = id('operator_id');
      if (postId == null || operatorId == null) return null;
      return PushAlert(
        kind: AlertKind.news,
        postId: postId,
        operatorId: operatorId,
        routeId: id('route_id'),
        category: id('category'),
        title: title,
        body: body,
      );
    }
    if (data['type'] != 'stop_alert') return null;
    final kind = switch (data['kind']) {
      'approaching' => AlertKind.approaching,
      'arrived' => AlertKind.arrived,
      'passed' => AlertKind.passed,
      'delayed' => AlertKind.delayed,
      'cancelled' => AlertKind.cancelled,
      _ => null,
    };
    if (kind == null) return null;
    final seq = id('stop_sequence');
    // An imported route's alert (server#174): by its refs. A stop ref alone
    // (no route known) still finds the stop's route in the catalog.
    if (id('route_ref') != null || id('stop_ref') != null) {
      return PushAlert(
        kind: kind,
        routeId: id('route_ref'),
        stopId: id('stop_ref'),
        stopSequence: seq == null ? null : int.tryParse(seq),
        tripId: id('trip_ref'),
        title: title,
        body: body,
      );
    }
    return PushAlert(
      kind: kind,
      routeId: id('route_id'),
      patternId: id('pattern_id'),
      stopId: id('stop_id'),
      stopSequence: seq == null ? null : int.tryParse(seq),
      tripInstanceId: id('trip_instance_id'),
      title: title,
      body: body,
    );
  }
}
