// Trip instances and what the engine knows about them.
import 'core.dart';

enum TripStatus { planned, active, completed, cancelled }

enum StopState { upcoming, approaching, arrived, departed, passed }

class StopEvent {
  StopEvent(this.json);
  final Json json;
  int get sequence => (json['stop_sequence'] as num).toInt();
  StopState get state =>
      StopState.values.byName((json['state'] as String?) ?? 'upcoming');
  DateTime? _t(String key) =>
      json[key] == null ? null : DateTime.parse(json[key] as String);
  DateTime? get eta => _t('eta');
  DateTime? get arrivedAt => _t('arrived_at');
  DateTime? get departedAt => _t('departed_at');
  DateTime? get passedAt => _t('passed_at');
  DateTime? get updatedAt => _t('updated_at');

  /// The bus leaves this stop out today: only a publisher says so (server#47).
  bool get skipped => json['skipped'] == true;

  /// The bus has come to the stop, or passed it.
  bool get reached => state == StopState.arrived || state == StopState.departed || state == StopState.passed;

  /// Whether the engine serves the stop in any order (server#120); null when
  /// the event is Supabase's, which does not say.
  bool? get anyOrder => json['any_order'] as bool?;
}

/// A planned stop of a live trip (`trip_instance_stop`).
class PlannedStop {
  PlannedStop(this.json);
  final Json json;
  int get sequence => (json['stop_sequence'] as num).toInt();
  String get stopId => json['stop_id'] as String;
  DateTime? get plannedArrival => tryParseTime(json['planned_arrival']);
  DateTime? get plannedDeparture => tryParseTime(json['planned_departure']);
  I18nText get stopName => I18nText.fromJson((json['stop'] as Map?)?['name']);

  /// Staff left the order of this stop open (server#120); it counts only as
  /// one of [TripInstance.anyOrderStops]. False on an older server.
  bool get anyOrder => json['any_order'] == true;

  /// The planned time at the stop: arrival, else departure.
  DateTime? get planned => plannedArrival ?? plannedDeparture;
}

class TripInstance {
  TripInstance(this.json);
  final Json json;
  String get id => json['id'] as String;
  String? get operatorId => json['operator_id'] as String?;

  /// A trip started or planned by staff outside the timetable.
  bool get isLive => json['kind'] == 'live';

  /// A run of an imported trip, from its publisher's live data (server#47).
  /// Its expected times count before the bus leaves too, and when it was at a
  /// stop is not known.
  bool get fromPublisher => json['publisher'] == true;

  /// The publisher tells only where the bus is, not when it comes: the times
  /// stay the timetable's.
  bool get positionOnly => json['position_only'] == true;

  /// A live trip with its own planned stops (no pattern), shown on its own.
  bool get isStandaloneLive => isLive && patternId == null;

  /// Live trips are hidden after this.
  DateTime? get visibleUntil => tryParseTime(json['visible_until']);
  String? get tripId => json['trip_id'] as String?;
  String? get patternId => json['pattern_id'] as String?;
  String? get routeId => json['route_id'] as String?;
  String get serviceDate => json['service_date'] as String;
  TripStatus get status =>
      TripStatus.values.byName((json['status'] as String?) ?? 'planned');
  DateTime? get offRouteSince => json['off_route_since'] == null
      ? null
      : DateTime.parse(json['off_route_since'] as String);
  I18nText get title => I18nText.fromJson(json['title']);

  List<StopEvent> get events => [
    for (final e in (json['stop_event'] as List? ?? const []))
      StopEvent((e as Map).cast<String, dynamic>()),
  ];

  StopEvent? eventAt(int sequence) {
    for (final e in events) {
      if (e.sequence == sequence) return e;
    }
    return null;
  }

  List<PlannedStop> get plannedStops => [
    for (final s in (json['trip_instance_stop'] as List? ?? const []))
      PlannedStop((s as Map).cast<String, dynamic>()),
  ]..sort((a, b) => a.sequence.compareTo(b.sequence));

  /// The last planned stops the bus serves in any order (server#120): the
  /// marked ones at the end, at least two, never the first stop. Marks
  /// anywhere else count for nothing, as in the engine. The engine's word
  /// counts before the plan's: it hears of a change first.
  List<PlannedStop> get anyOrderStops {
    final stops = plannedStops;
    if (stops.length < 3) return const [];
    final engine = {for (final e in events) e.sequence: e.anyOrder};
    var from = stops.length;
    while (from > 1 && (engine[stops[from - 1].sequence] ?? stops[from - 1].anyOrder)) {
      from--;
    }
    return stops.length - from >= 2 ? stops.sublist(from) : const [];
  }

  /// The rider's own audiences this trip is for (server#127: riders read
  /// only those); empty on an older server.
  List<String> get audienceIds => [
    for (final a in (json['trip_instance_audience'] as List? ?? const []))
      if (a is Map && a['audience_id'] is String) a['audience_id'] as String,
  ];

  PlannedStop? plannedStopAt(int sequence) {
    for (final s in plannedStops) {
      if (s.sequence == sequence) return s;
    }
    return null;
  }

  /// Whether a live trip is still shown at [now].
  bool visibleAt(DateTime now) => visibleUntil == null || visibleUntil!.isAfter(now);

  /// The engine's live state laid over this trip (Live API), or null when
  /// the data comes from Supabase only (engine not reachable).
  LiveState? get live {
    final l = json['live'];
    return l is Map ? LiveState(l.cast<String, dynamic>()) : null;
  }
}

/// What only the engine knows about an active trip ([TripInstance.live]).
class LiveState {
  LiveState(this.json);
  final Json json;

  /// When the app received it.
  DateTime? get receivedAt => tryParseTime(json['received_at']);

  /// "map" or "eta": what this device may see of the trip.
  bool get mapAccess => json['access'] == 'map';

  /// The engine follows the trip (states, ETAs and position are live).
  bool get tracked => json['tracked'] == true;

  /// Active, but no position for more than 2 minutes: ETAs uncertain.
  bool get stale => json['stale'] == true;

  /// When the bus last sent a position (without the position).
  DateTime? get lastSeenAt => tryParseTime(json['last_seen_at']);

  /// ETA minus scheduled arrival at the next stop.
  Duration? get delay {
    final s = json['delay_s'];
    return s is num ? Duration(seconds: s.round()) : null;
  }

  /// The bus position: map level, active, on route and fresh only.
  ({double lng, double lat, double? heading, DateTime? recordedAt})? get vehicle {
    final v = json['vehicle'];
    if (v is! Map || v['lon'] is! num || v['lat'] is! num) return null;
    return (
      lng: (v['lon'] as num).toDouble(),
      lat: (v['lat'] as num).toDouble(),
      heading: (v['heading'] as num?)?.toDouble(),
      recordedAt: tryParseTime(v['recorded_at']),
    );
  }

  /// Stop locations the engine shows to this device, by stop sequence:
  /// (lng, lat).
  Map<int, (double, double)> get stopLocations {
    final m = json['stop_locations'];
    if (m is! Map) return const {};
    return {
      for (final e in m.entries)
        if (int.tryParse('${e.key}') case final seq?)
          if (e.value case [final num lng, final num lat]) seq: (lng.toDouble(), lat.toDouble()),
    };
  }
}
