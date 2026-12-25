// Read models for the public area files (server#95, `docs/area-files.md`,
// format `v: 1`): the timetable of a whole prefecture, downloaded once and
// searched on the phone. Nothing in here ever goes back to the server.
//
// Ids (rider-app#127): a row's stable ref (`<feed key>:<GTFS id>`,
// server#171) and an operator's feed key where the file has them, else the
// database row id. Imported rows leave the database (server#175), so
// follows, joins and the catalog refer to imported things by these.

import 'package:timezone/timezone.dart' as tz;

import '../data/models.dart' show I18nText, Json, dateOnly, parseDate;
import 'area_text.dart' show NameKeys;

/// The format version this app reads. A file with another `v` is ignored.
const areaFormatVersion = 1;

/// A stop or route name with its reading: `ja`, `ja-Hrkt` (kana) and `en`
/// when the feed has them.
class AreaName {
  const AreaName({required this.ja, this.reading, this.en});

  factory AreaName.fromJson(Object? json) {
    final m = json is Map ? json : const {};
    return AreaName(
      ja: m['ja'] as String? ?? m['en'] as String? ?? '',
      reading: _nonEmpty(m['ja-Hrkt']),
      en: _nonEmpty(m['en']),
    );
  }

  final String ja;
  final String? reading;
  final String? en;

  /// The name as a rider of [language] reads it: Japanese, or the English
  /// (romaji) name when there is one.
  String resolve(String language) => language == 'ja' ? ja : (en ?? ja);

  I18nText get i18n => I18nText({'ja': ja, 'en': ?en});
}

String? _nonEmpty(Object? v) => v is String && v.isNotEmpty ? v : null;

/// The stable id [key] (`ref`, or an operator's `feedKey`) where the file
/// has one, else the row id.
String _idOf(Json json, String key) => _nonEmpty(json[key]) ?? json['id'] as String;

/// The open-data source a feed came from (gtfs-data.jp or ODPT,
/// server#161), with its catalogue licence if any.
class DataSource {
  const DataSource({required this.name, this.url, this.licenceId});

  /// Null when [json] has no name (files from before server#213).
  static DataSource? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = I18nText.fromJson(json['name']);
    if (name.values.isEmpty) return null;
    return DataSource(name: name, url: _nonEmpty(json['url']), licenceId: _nonEmpty(json['licenceId']));
  }

  final I18nText name;
  final String? url;
  final String? licenceId;

  /// The Public Transportation Open Data Center (公共交通オープンデータ
  /// センター): its developer guideline asks for extra lines (rider-app#134).
  bool get isOdpt {
    final host = url == null ? null : Uri.tryParse(url!)?.host;
    return host != null && (host == 'odpt.org' || host.endsWith('.odpt.org'));
  }
}

/// Who published an imported timetable, under which licence, as of when
/// (gtfs-data.jp terms: name the publisher and the licence), where it came
/// from and when Buspilot fetched it (ODPT guideline).
class Attribution {
  const Attribution({
    required this.publisherName,
    this.publisherUrl,
    this.feedName,
    this.feedPageUrl,
    required this.licenceId,
    this.licenceUrl,
    this.asOf,
    this.startsOn,
    this.endsOn,
    this.obtainedAt,
    this.provider,
  });

  factory Attribution.fromJson(Object? json) {
    final m = json is Map ? json : const {};
    DateTime? date(Object? v) => v is String ? DateTime.tryParse(v) : null;
    return Attribution(
      publisherName: m['publisherName'] as String? ?? '',
      publisherUrl: _nonEmpty(m['publisherUrl']),
      feedName: _nonEmpty(m['feedName']),
      feedPageUrl: _nonEmpty(m['feedPageUrl']),
      licenceId: m['licenceId'] as String? ?? '',
      licenceUrl: _nonEmpty(m['licenceUrl']),
      asOf: date(m['asOf']),
      startsOn: m['timetableStartsOn'] is String ? parseDate(m['timetableStartsOn'] as String) : null,
      endsOn: m['timetableEndsOn'] is String ? parseDate(m['timetableEndsOn'] as String) : null,
      obtainedAt: date(m['obtainedAt']),
      provider: DataSource.fromJson(m['provider']),
    );
  }

  Attribution withProvider(DataSource provider) => Attribution(
    publisherName: publisherName,
    publisherUrl: publisherUrl,
    feedName: feedName,
    feedPageUrl: feedPageUrl,
    licenceId: licenceId,
    licenceUrl: licenceUrl,
    asOf: asOf,
    startsOn: startsOn,
    endsOn: endsOn,
    obtainedAt: obtainedAt,
    provider: provider,
  );

  final String publisherName;
  final String? publisherUrl;
  final String? feedName;
  final String? feedPageUrl;
  final String licenceId;
  final String? licenceUrl;

  /// When the publisher last updated the timetable (an instant).
  final DateTime? asOf;
  final DateTime? startsOn;
  final DateTime? endsOn;

  /// When Buspilot fetched the file in use (an instant; server#213).
  final DateTime? obtainedAt;

  /// Where the feed came from. Null in older files: then the area's
  /// [AreaCredit] names the source.
  final DataSource? provider;
}

/// The data repository the feeds come from, and the "processed by" line.
class AreaCredit {
  const AreaCredit({required this.providerName, this.providerUrl, this.providerLicence, required this.processedBy});

  factory AreaCredit.fromJson(Json json) {
    final p = json['provider'] is Map ? json['provider'] as Map : const {};
    return AreaCredit(
      providerName: I18nText.fromJson(p['name']),
      providerUrl: _nonEmpty(p['url']),
      providerLicence: _nonEmpty(p['licenceId']),
      processedBy: I18nText.fromJson(json['processedBy']),
    );
  }

  static const none = AreaCredit(providerName: I18nText({}), processedBy: I18nText({}));

  final I18nText providerName;
  final String? providerUrl;
  final String? providerLicence;
  final I18nText processedBy;
}

class AreaOperator {
  const AreaOperator({
    required this.id,
    required this.name,
    required this.timeZone,
    required this.realtime,
    required this.attribution,
    this.slug = '',
    this.source = 'import',
    this.rowId = '',
    this.fare,
    this.publisherRealtime = false,
  });

  factory AreaOperator.fromJson(Json json) => AreaOperator(
    id: _idOf(json, 'feedKey'),
    rowId: json['id'] as String? ?? '',
    slug: json['slug'] as String? ?? '',
    name: I18nText.fromJson(json['name']),
    timeZone: json['timeZone'] as String? ?? 'Asia/Tokyo',
    source: json['source'] as String? ?? 'import',
    realtime: json['realtime'] == true,
    publisherRealtime: json['publisherHasRealtime'] == true,
    fare: switch (json['fare']) {
      final int yen when yen >= 0 => yen,
      _ => null,
    },
    attribution: Attribution.fromJson(json['attribution']),
  );

  final String id;

  /// The operator's database row id (as long as the database has it,
  /// server#175): its rows there are replaced by this file's.
  final String rowId;
  final String slug;
  final I18nText name;
  final String timeZone;

  /// "import" (open data) or "office" (server#113).
  final String source;

  /// An operator that works with Buspilot and wants to be found in search
  /// (server#113): its ids are the database's, its buses can be live, and
  /// there is no open-data source or licence to name.
  bool get isOffice => source == 'office';

  /// Buspilot shows live status for this operator. The area files hold only
  /// the timetable, so a time from them is labelled "timetable" all the same.
  final bool realtime;

  /// The publisher of this open timetable also tells where its buses are and
  /// how late they run (server#47). The engine reads that if it is switched
  /// on; whether something is known now, only the engine can tell.
  final bool publisherRealtime;

  /// Its buses can be live: worth asking the engine for them.
  bool get canBeLive => isOffice || publisherRealtime;

  /// Yen for one ride (adult, cash) when every ride of the operator costs the
  /// same (server#111); 0: free. Null: unknown or it varies, then the app says
  /// nothing about the price. Whether a transfer costs again is not known:
  /// never add fares up.
  final int? fare;
  final Attribution attribution;

  /// This operator with its data's source [provider] named.
  AreaOperator withSource(DataSource provider) => AreaOperator(
    id: id,
    name: name,
    timeZone: timeZone,
    realtime: realtime,
    attribution: attribution.withProvider(provider),
    slug: slug,
    source: source,
    rowId: rowId,
    fare: fare,
    publisherRealtime: publisherRealtime,
  );

  tz.Location get location {
    try {
      return tz.getLocation(timeZone);
    } on tz.LocationNotFoundException {
      return tz.getLocation('Asia/Tokyo');
    }
  }
}

class AreaRoute {
  const AreaRoute({
    required this.id,
    required this.op,
    required this.name,
    this.shortName,
    this.color,
    this.textColor,
    this.type,
  });

  factory AreaRoute.fromJson(Json json) => AreaRoute(
    id: _idOf(json, 'ref'),
    op: json['op'] as int,
    name: AreaName.fromJson(json['name']),
    shortName: _nonEmpty(json['shortName']),
    color: _nonEmpty(json['color']),
    textColor: _nonEmpty(json['textColor']),
    type: (json['type'] as num?)?.toInt(),
  );

  /// This route in a file where its operator is [op] (`area_merge.dart`).
  AreaRoute movedTo(int op) =>
      AreaRoute(id: id, op: op, name: name, shortName: shortName, color: color, textColor: textColor, type: type);

  final String id;
  final int op;
  final AreaName name;
  final String? shortName;

  /// Hex without '#', both or neither (checked by the import).
  final String? color;
  final String? textColor;

  /// The GTFS route type (3: bus).
  final int? type;
}

class AreaStop {
  const AreaStop({
    required this.id,
    required this.op,
    required this.name,
    required this.lon,
    required this.lat,
    required this.group,
    this.platform,
  });

  factory AreaStop.fromJson(Json json) => AreaStop(
    id: _idOf(json, 'ref'),
    op: json['op'] as int,
    name: AreaName.fromJson(json['name']),
    lon: (json['lon'] as num).toDouble(),
    lat: (json['lat'] as num).toDouble(),
    platform: _nonEmpty(json['platform']),
    group: json['group'] as int,
  );

  /// This stop in a file where its operator is [op] and its poles are [group].
  AreaStop movedTo(int op, int group) =>
      AreaStop(id: id, op: op, name: name, lon: lon, lat: lat, platform: platform, group: group);

  final String id;
  final int op;
  final AreaName name;
  final double lon;
  final double lat;
  final String? platform;

  /// Pole group: stops of one operator with the same Japanese name.
  final int group;
}

class AreaPattern {
  const AreaPattern({
    required this.route,
    required this.stops,
    required this.times,
    this.direction,
    this.noPickup = const {},
    this.noDropOff = const {},
    this.headsigns,
  });

  factory AreaPattern.fromJson(Json json) => AreaPattern(
    route: json['route'] as int,
    direction: json['direction'] as int?,
    stops: (json['stops'] as List).cast<int>(),
    times: (json['times'] as List).cast<int>(),
    noPickup: {...?(json['noPickup'] as List?)?.cast<int>()},
    noDropOff: {...?(json['noDropOff'] as List?)?.cast<int>()},
    headsigns: json['headsigns'] is List
        ? [for (final h in json['headsigns'] as List) h is Map ? AreaName.fromJson(h) : null]
        : null,
  );

  /// This pattern in a file where its route is [route] and its stops [stops].
  AreaPattern movedTo(int route, List<int> stops) => AreaPattern(
    route: route,
    stops: stops,
    times: times,
    direction: direction,
    noPickup: noPickup,
    noDropOff: noDropOff,
    headsigns: headsigns,
  );

  final int route;
  final int? direction;

  /// Indexes into [AreaData.stops], in order; a loop can visit a stop twice.
  final List<int> stops;

  /// Arrival and departure of each stop, seconds from the trip's start.
  final List<int> times;

  /// Positions where riders cannot get on or off (server#114; left out of
  /// files that do not carry them yet: then only the last stop is not for
  /// getting on, and the first not for getting off).
  final Set<int> noPickup;
  final Set<int> noDropOff;

  /// Headsign per position (stop_headsign; server#114), null where none.
  final List<AreaName?>? headsigns;

  bool canBoard(int position) => position < stops.length - 1 && !noPickup.contains(position);
  bool canAlight(int position) => position > 0 && !noDropOff.contains(position);

  /// Where the bus says it goes at [position]: the stop's headsign, else
  /// the trip's.
  AreaName? headsignAt(int position, AreaName? trip) {
    final h = headsigns;
    return (h != null && position < h.length ? h[position] : null) ?? trip;
  }

  int arrival(int position) => times[2 * position];
  int departure(int position) => times[2 * position + 1];
}

class AreaCalendar {
  const AreaCalendar({required this.weekdays, this.start, this.end, this.added = const [], this.removed = const []});

  factory AreaCalendar.fromJson(Json json) {
    List<(DateTime, DateTime)> ranges(Object? v) => [
      if (v is List)
        for (final r in v)
          if (r is List && r.length == 2) (parseDate(r[0] as String), parseDate(r[1] as String)),
    ];
    return AreaCalendar(
      weekdays: json['weekdays'] as int? ?? 0,
      start: json['start'] is String ? parseDate(json['start'] as String) : null,
      end: json['end'] is String ? parseDate(json['end'] as String) : null,
      added: ranges(json['added']),
      removed: ranges(json['removed']),
    );
  }

  /// Bit 0 Monday … bit 6 Sunday.
  final int weekdays;
  final DateTime? start;
  final DateTime? end;
  final List<(DateTime, DateTime)> added;
  final List<(DateTime, DateTime)> removed;

  static bool _inRanges(List<(DateTime, DateTime)> ranges, DateTime d) =>
      ranges.any((r) => !d.isBefore(r.$1) && !d.isAfter(r.$2));

  /// Whether trips of this calendar run on the service date [day] (a UTC
  /// midnight date). Holidays are already in [added] and [removed].
  bool runsOn(DateTime day) {
    final d = dateOnly(day);
    if (_inRanges(added, d)) return true;
    if (start != null && d.isBefore(start!)) return false;
    if (end != null && d.isAfter(end!)) return false;
    if (weekdays & (1 << (d.weekday - 1)) == 0) return false;
    return !_inRanges(removed, d);
  }
}

class AreaTrip {
  const AreaTrip({required this.id, required this.pattern, required this.calendar, required this.start, this.headsign});

  factory AreaTrip.fromJson(Json json) => AreaTrip(
    id: _idOf(json, 'ref'),
    pattern: json['pattern'] as int,
    calendar: json['calendar'] as int,
    start: json['start'] as int,
    headsign: json['headsign'] is Map ? AreaName.fromJson(json['headsign']) : null,
  );

  /// This trip in a file with its pattern and calendar at other places.
  AreaTrip movedTo(int pattern, int calendar) =>
      AreaTrip(id: id, pattern: pattern, calendar: calendar, start: start, headsign: headsign);

  final String id;
  final int pattern;
  final int calendar;

  /// Seconds after midnight of the service day; can be 24:00 or later.
  final int start;
  final AreaName? headsign;
}

/// One area file, parsed, with the lookups search and planning need.
class AreaData {
  AreaData({
    required this.id,
    required this.name,
    required this.version,
    required this.credit,
    required this.operators,
    required this.routes,
    required this.stops,
    required this.patterns,
    required this.calendars,
    required this.trips,
    List<NameKeys>? stopKeys,
  }) : visits = {},
       tripsOf = {},
       _tripFiles = [trips] {
    _groupStops();
    for (var p = 0; p < patterns.length; p++) {
      final s = patterns[p].stops;
      for (var pos = 0; pos < s.length; pos++) {
        (visits[s[pos]] ??= []).add((pattern: p, position: pos));
      }
    }
    for (var t = 0; t < trips.length; t++) {
      (tripsOf[trips[t].pattern] ??= []).add(t);
    }
    if (stopKeys != null) {
      this.stopKeys = stopKeys;
      return;
    }
    // Poles of one name usually share it: work each name out once.
    final keys = <(String, String?, String?), NameKeys>{};
    this.stopKeys = [for (final s in stops) keys[(s.name.ja, s.name.reading, s.name.en)] ??= NameKeys(s.name)];
  }

  /// Two files as one (`area_merge.dart`), with the lookups at hand.
  AreaData.joined({
    required this.id,
    required this.name,
    required this.version,
    required this.credit,
    required this.operators,
    required this.routes,
    required this.stops,
    required this.patterns,
    required this.calendars,
    required this.trips,
    required this.stopKeys,
    required this.visits,
    required this.tripsOf,
    required this._tripFiles,
  }) {
    _groupStops();
  }

  /// The [trips] of each file, one after the other.
  final List<List<AreaTrip>> _tripFiles;

  /// Where the trip with [id] is in [trips], the last one if there are
  /// several; -1 when there is none. Looks in the files as they are, so
  /// that no trip of a joined area is moved for it.
  int indexOfTrip(String id) {
    var start = trips.length;
    for (final file in _tripFiles.reversed) {
      start -= file.length;
      final i = file.lastIndexWhere((t) => t.id == id);
      if (i >= 0) return start + i;
    }
    return -1;
  }

  void _groupStops() {
    for (var i = 0; i < stops.length; i++) {
      (groups[stops[i].group] ??= []).add(i);
    }
  }

  /// Parses an area file. Throws [FormatException] when it is not one this
  /// app reads.
  factory AreaData.fromJson(Json json, {required String version}) {
    if (json['v'] != areaFormatVersion) throw FormatException('area file v${json['v']}');
    List<T> list<T>(String key, T Function(Json) parse) => [
      for (final e in json[key] as List? ?? const []) parse((e as Map).cast<String, dynamic>()),
    ];
    try {
      final area = json['area'] as Map;
      return AreaData(
        id: area['id'] as String,
        name: I18nText.fromJson(area['name']),
        version: version,
        credit: AreaCredit.fromJson(json),
        operators: list('operators', AreaOperator.fromJson),
        routes: list('routes', AreaRoute.fromJson),
        stops: list('stops', AreaStop.fromJson),
        patterns: list('patterns', AreaPattern.fromJson),
        calendars: list('calendars', AreaCalendar.fromJson),
        trips: list('trips', AreaTrip.fromJson),
      );
    } on TypeError catch (e) {
      throw FormatException('area file: $e');
    }
  }

  final String id;
  final I18nText name;
  final String version;
  final AreaCredit credit;
  final List<AreaOperator> operators;
  final List<AreaRoute> routes;
  final List<AreaStop> stops;
  final List<AreaPattern> patterns;
  final List<AreaCalendar> calendars;
  final List<AreaTrip> trips;

  /// Pole group → its stops (indexes).
  final Map<int, List<int>> groups = {};

  /// Stop → where patterns visit it.
  final Map<int, List<({int pattern, int position})>> visits;

  /// Pattern → its trips (indexes).
  final Map<int, List<int>> tripsOf;

  /// Search keys of each stop's name, by stop index. Made with the file,
  /// so in the background when it is parsed in an isolate
  /// (`parseInIsolate`), not on the first key press.
  late final List<NameKeys> stopKeys;

  AreaOperator operatorOfStop(int stop) => operators[stops[stop].op];
  AreaRoute routeOf(AreaPattern p) => routes[p.route];
  AreaOperator operatorOfRoute(AreaRoute r) => operators[r.op];
}
