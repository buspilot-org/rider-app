import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../data/api.dart';
import '../data/ewkb.dart';
import '../data/line_geometry.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'bus_marker.dart';
import 'foreground_ticker.dart';
import 'stop_timeline.dart' show isLoopRoute;
import 'theme.dart';
import 'widgets.dart';

/// Route line, stops and (while a trip is active and on route) the bus.
/// Shown only at map level; the server returns no geometry otherwise.
/// The vehicle position is polled while the map is on screen.
class RouteMap extends StatefulWidget {
  const RouteMap({
    super.key,
    required this.route,
    required this.pattern,
    this.tripInstanceId,
    this.arriving = false,
    this.etaMinutes,
    this.delayMinutes,
    this.engineLive = false,
    this.vehicle,
    this.vehicleMaxAge = staleVehicleAfter,
    this.stale = false,
    this.dataVersion,
    this.followedSequences = const {},
    this.passedSequences = const {},
    this.travelled = -1,
    this.estimate = false,
    this.follow = false,
    this.onFollowChanged,
    this.onBusShown,
  });

  final BusRoute route;
  final TripPattern pattern;
  final String? tripInstanceId;

  /// The bus is about to reach a stop the rider follows (まもなく到着).
  final bool arriving;

  /// Minutes until the bus reaches a stop the rider follows: the yamabuki
  /// "あと5分" label next to the bus (brand App board).
  final int? etaMinutes;

  /// Minutes the bus is late: the "+5分" badge on the bus (brand Icons board).
  final int? delayMinutes;

  /// The bus comes from the engine's live state ([vehicle]); else the map
  /// polls Supabase for it every [vehiclePoll] (fallback when the engine is
  /// not reachable).
  final bool engineLive;

  /// How old [vehicle]'s position may be before it is drawn as no signal.
  final Duration vehicleMaxAge;

  /// How often the map asks Supabase for the bus without the engine's live
  /// state (and redraws an engine position that may have gone stale).
  static const vehiclePoll = Duration(seconds: 30);

  /// The bus from the engine: null when not shown (no signal, off route,
  /// not active, not map level).
  final VehiclePosition? vehicle;

  /// The engine has no fresh position: the last one stays as "no signal".
  final bool stale;

  /// Changes whenever the app loaded fresh data (resume, pull to refresh,
  /// polling). A map without geometry (not allowed yet, or failed) then
  /// tries again, so a map permission given meanwhile shows without a
  /// restart (#17).
  final Object? dataVersion;

  /// Stops the rider follows (pattern stop sequences): the "my stop" marker.
  final Set<int> followedSequences;

  /// Stops the bus has passed (pattern stop sequences; VisitKind.passed,
  /// live or gone by the timetable): drawn muted, as the stop list greys
  /// them (#101). The route line does not change.
  final Set<int> passedSequences;

  /// How far the bus has come along the stops (BusProgress units; -1 before
  /// the start, the number of stops when finished): the line is solid up to
  /// there (the bus itself where its position is known) and light after.
  final double travelled;

  /// The trip is timetable-only and [travelled] is where its bus should be
  /// by the timetable (rider-app#80): a hollow marker there, along the shape
  /// or straight between the stops, no ETA label, no travelled line.
  final bool estimate;

  /// Follow mode (one control for the map and the stop list): the camera
  /// keeps the bus in view at the rider's zoom.
  final bool follow;

  /// The rider turned follow mode on or off with the control. A pan or zoom
  /// by hand only pauses the camera (the list keeps following), as in
  /// navigation apps; the control then brings the camera back to the bus.
  final ValueChanged<bool>? onFollowChanged;

  /// Whether the map shows a bus (live or estimated) and so its follow
  /// control, after each change; the stop list offers its own switch
  /// otherwise (no map data, no place for the bus).
  final ValueChanged<bool>? onBusShown;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// A bus position older than this is shown as "no signal" (位置不明): grey
/// tile, no dot. The same default as the admin console.
/// Measured with the phone's clock: a clock more than this fast shows every
/// bus as no signal (the admin console has the same limit with the browser's).
const staleVehicleAfter = Duration(minutes: 2);

/// The same for a publisher's bus (server#47): many publish only once a
/// minute, and the engine shows them for this long.
const stalePublisherVehicleAfter = Duration(minutes: 3);

/// The bus marker for [vehicle] at [now]: no signal when the position is
/// stale, else arriving (yamabuki halo) or the plain bus.
String busMarkerFor(
  VehiclePosition vehicle, {
  required DateTime now,
  required bool arriving,
  Duration maxAge = staleVehicleAfter,
}) {
  final at = vehicle.recordedAt;
  if (at != null && now.difference(at) > maxAge) return 'assets/markers/bus-no-signal.png';
  return arriving ? 'assets/markers/bus-arriving.png' : 'assets/markers/bus-marker.png';
}

/// Which end of the route a stop marker is (brand README, "First and last
/// stop").
enum RouteEnd { start, destination, loop }

/// One marker on the route map: the stop at [index] of the pattern, its
/// brand marker [icon], [end] for the first and last stop (labelled), and
/// [passed] when the bus has passed every visit of that stop (#101).
typedef MapStopMarker = ({int index, String icon, RouteEnd? end, bool mine, bool passed});

/// Opacity of a passed plain stop marker (#101): muted, as the stop list
/// greys passed stops, but still visible on the light and the dark map.
const passedStopOpacity = 0.4;

/// Opacity of a passed "my stop" or end marker (#101): a little muted, so
/// the rider's own stop stays recognisable and the 「始発」/「終点」 label
/// painted into an end marker stays readable.
const passedMyStopOpacity = 0.75;

/// The icon opacity of [marker] on the map (#101): full until the bus has
/// passed the stop, then muted ("my stop" and the ends less so).
double stopMarkerOpacity(MapStopMarker marker) {
  if (!marker.passed) return 1;
  return marker.mine || marker.end != null ? passedMyStopOpacity : passedStopOpacity;
}

/// The stop markers of a pattern ([stopIds] and [sequences] in route order):
/// the start and destination markers on the first and last stop (one "start
/// and end" marker on a loop), "my stop" on followed stops, the plain stop
/// marker elsewhere. A followed first or last stop keeps its shape with the
/// "my stop" ring (the `-my-stop` files). A stop visited twice gets one
/// marker, "my stop" if either visit is followed; a stop that is also the
/// first or last stop gets only the terminal marker. Ends come last, so
/// they are drawn above the other stops. A marker is [MapStopMarker.passed]
/// when every visit of its stop is in [passed] (#101), so a loop's start
/// stays as it is until the bus is back.
List<MapStopMarker> mapStopMarkers({
  required List<String> stopIds,
  required List<int> sequences,
  required Set<int> followed,
  required bool dark,
  Set<int> passed = const {},
}) {
  final n = stopIds.length;
  if (n == 0) return const [];
  final suffix = dark ? '-dark' : '';
  final loop = isLoopRoute(stopIds);
  bool mine(int i) => followed.contains(sequences[i]);
  String endIcon(String name, bool mine) => 'assets/markers/$name${mine ? '-my-stop' : ''}$suffix.png';

  // "My stop" on an end if any visit of that stop is followed (a route may
  // pass its first or last stop in between too).
  bool anyMine(String id) {
    for (var i = 0; i < n; i++) {
      if (stopIds[i] == id && mine(i)) return true;
    }
    return false;
  }

  // Passed only once the bus has passed every visit of the stop (#101).
  bool allPassed(String id) {
    for (var i = 0; i < n; i++) {
      if (stopIds[i] == id && !passed.contains(sequences[i])) return false;
    }
    return true;
  }

  final ends = <MapStopMarker>[];
  final startMine = anyMine(stopIds.first);
  final startPassed = allPassed(stopIds.first);
  if (loop) {
    ends.add((index: 0, icon: endIcon('loop', startMine), end: RouteEnd.loop, mine: startMine, passed: startPassed));
  } else {
    ends.add((
      index: 0,
      icon: endIcon('start', startMine),
      end: RouteEnd.start,
      mine: startMine,
      passed: startPassed,
    ));
    if (n > 1) {
      final m = anyMine(stopIds.last);
      ends.add((
        index: n - 1,
        icon: endIcon('destination', m),
        end: RouteEnd.destination,
        mine: m,
        passed: allPassed(stopIds.last),
      ));
    }
  }
  final endStops = {for (final e in ends) stopIds[e.index]};

  final stops = <MapStopMarker>[];
  final drawn = <String, int>{};
  for (var i = 1; i < n - 1; i++) {
    final id = stopIds[i];
    if (endStops.contains(id)) continue;
    final m = mine(i);
    final at = drawn[id];
    if (at != null) {
      // Visited again: upgrade to "my stop" if this visit is followed.
      if (m && !stops[at].mine) {
        stops[at] = (index: i, icon: 'assets/markers/my-stop.png', end: null, mine: true, passed: stops[at].passed);
      }
      continue;
    }
    drawn[id] = stops.length;
    stops.add((
      index: i,
      icon: m ? 'assets/markers/my-stop.png' : 'assets/markers/stop$suffix.png',
      end: null,
      mine: m,
      passed: allPassed(id),
    ));
  }
  // Plain stops, then my stops, then the ends (drawing order).
  stops.sort((a, b) => (a.mine ? 1 : 0) - (b.mine ? 1 : 0));
  return [...stops, ...ends];
}

/// The side for the label of a first or last stop at [stop]: away from the
/// route, opposite the neighbouring stops ([neighbours], the next stop for
/// the start, the previous one for the destination, both on a loop), so the
/// label does not cover the line or the next stop marker.
LabelSide endLabelSide(LngLat stop, List<LngLat> neighbours) {
  final k = math.cos(stop.lat * math.pi / 180);
  var x = 0.0, y = 0.0;
  for (final n in neighbours) {
    final dx = (n.lng - stop.lng) * k, dy = n.lat - stop.lat;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len == 0) continue;
    x += dx / len;
    y += dy / len;
  }
  if (x == 0 && y == 0) return LabelSide.below;
  // Opposite the route; up is north.
  if (x.abs() > y.abs()) return x > 0 ? LabelSide.left : LabelSide.right;
  return y > 0 ? LabelSide.below : LabelSide.above;
}

class _RouteMapState extends State<RouteMap> {
  MapLibreMapController? _controller;
  MapData? _data;
  VehiclePosition? _vehicle;

  /// Where the timetable-only bus should be (rider-app#80), if shown.
  LngLat? _estimated;

  /// The estimated bus carries its label (first time per route).
  bool? _estimateLabel;

  /// Last reported to [RouteMap.onBusShown] (null: not yet, so a new map
  /// always reports).
  bool? _busShown;

  /// The bus the camera follows: the live one, else the estimate.
  LngLat? get _busPosition => _vehicle?.position ?? _estimated;

  /// The trip [_vehicle] belongs to.
  String? _vehicleTrip;
  bool _styleLoaded = false;
  /// Asks for the bus every [vehiclePoll] while the map is on screen and
  /// the app in the foreground (rider-app#143).
  late final ForegroundTicker _ticker;
  bool _failed = false;

  /// Painted bus markers already added to the current style.
  final Set<String> _images = {};

  /// Icon offsets (dp) of the painted end markers, by image name.
  final Map<String, List<double>> _offsets = {};

  /// The map style is dark (only with a dark style URL); else the light
  /// casing, stop marker and colours are used in both app themes.
  bool _dark = false;

  /// The style URL the map shows (or is loading).
  String _style = '';

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = ForegroundTicker(interval: RouteMap.vehiclePoll, clock: AppScope.read(context).clock, onTick: _loadVehicle)..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ticker.current = ModalRoute.of(context)?.isCurrent ?? true;
    final state = AppScope.of(context);
    final brightness = Theme.of(context).brightness;
    final dark = state.maps.isDark(brightness);
    final style = state.maps.styleFor(brightness, context.lang);
    if (style != _style || dark != _dark) {
      // The style changes (theme or language): lines, symbols and images
      // are drawn again once it has loaded.
      _dark = dark;
      _style = style;
      _styleLoaded = false;
      _styleGen++;
    }
  }

  @override
  void didUpdateWidget(RouteMap old) {
    super.didUpdateWidget(old);
    if (widget.follow != old.follow) _paused = false;
    if (widget.follow && !old.follow) {
      final c = _controller;
      if (c != null) unawaited(_centerOnBus(c).catchError((Object _) {}));
    }
    if (old.pattern.id != widget.pattern.id || old.pattern.shapeId != widget.pattern.shapeId) {
      // Another pattern: its own line and stops, framed anew.
      setState(() {
        _data = null;
        _failed = false;
      });
      // The map widget is rebuilt with the new data: wait for its style.
      _controller = null;
      _styleLoaded = false;
      _layersAdded = false;
      _fitted = false;
      _load();
      return;
    }
    if (old.dataVersion != widget.dataVersion && (_failed || (_data?.isEmpty ?? false))) {
      if (_failed) setState(() => _failed = false);
      _load();
    }
    if (old.tripInstanceId != widget.tripInstanceId ||
        old.engineLive != widget.engineLive ||
        (widget.engineLive && !_samePosition(old.vehicle, widget.vehicle)) ||
        old.stale != widget.stale) {
      _loadVehicle();
    } else if (old.arriving != widget.arriving ||
        old.etaMinutes != widget.etaMinutes ||
        old.delayMinutes != widget.delayMinutes ||
        old.travelled != widget.travelled ||
        old.estimate != widget.estimate ||
        !setEquals(old.followedSequences, widget.followedSequences) ||
        !setEquals(old.passedSequences, widget.passedSequences)) {
      _draw();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  /// Route line and stops, once.
  Future<void> _load() async {
    final pattern = widget.pattern;
    // Another pattern was chosen meanwhile: its own load answers.
    bool current() => mounted && widget.pattern.id == pattern.id && widget.pattern.shapeId == pattern.shapeId;
    try {
      final data = await AppScope.read(context).mapData(
        routeId: widget.route.id,
        direction: pattern.direction,
        shapeId: pattern.shapeId,
        stopIds: [for (final s in pattern.stops) s.stopId],
      );
      if (!current()) return;
      setState(() => _data = data);
      await _draw(fit: true);
      await _loadVehicle();
    } catch (_) {
      // Offline or not allowed: no map.
      if (current() && _data == null) setState(() => _failed = true);
    }
  }

  static bool _samePosition(VehiclePosition? a, VehiclePosition? b) =>
      a?.position.lng == b?.position.lng && a?.position.lat == b?.position.lat && a?.recordedAt == b?.recordedAt;

  /// Sets the bus; rebuilds when the follow control comes or goes with it.
  void _setVehicle(VehiclePosition? v, String? trip) {
    final had = _vehicle != null;
    _vehicle = v;
    _vehicleTrip = trip;
    if (had != (v != null) && mounted) setState(() {});
  }

  /// The bus: from the engine when it has the trip's live state, else
  /// polled from Supabase while the map is on screen (LiveSource).
  Future<void> _loadVehicle() async {
    final id = widget.tripInstanceId;
    if (widget.engineLive) {
      // Without a fresh position the engine sends none: keep the last one
      // of this trip, drawn as no signal once it is old.
      final keep = widget.stale && _vehicleTrip == id ? _vehicle : null;
      _setVehicle(id == null ? null : (widget.vehicle ?? keep), id);
      await _draw();
      return;
    }
    try {
      final v = id == null ? null : await AppScope.read(context).live.fetchVehicle(id);
      if (!mounted) return;
      _setVehicle(v, id);
      await _draw();
    } catch (_) {
      // Keep the last position until the next poll, but redraw: it may have
      // become stale (no signal).
      if (mounted) await _draw();
    }
  }

  // Draws one at a time: a poll during a refit must not add a second bus.
  Future<void> _drawing = Future.value();

  Future<void> _draw({bool fit = false}) {
    final next = _drawing.then((_) => _drawNow(fit: fit)).catchError((Object e) {
      debugPrint('Map draw failed: $e');
    });
    _drawing = next;
    return next;
  }

  /// Sources and layers of the current style are in place.
  bool _layersAdded = false;

  /// Bumped with every style (re)load: a draw that started on an older style
  /// must not mark the new one as set up.
  int _styleGen = 0;

  /// The camera was fitted to the route (once per pattern and map size, not
  /// on every style reload, so the rider's pan stays).
  bool _fitted = false;

  /// The map's size, to fit the route again when it changes (full screen).
  Size? _size;

  /// Follow mode is on, but the rider panned or zoomed by hand: the camera
  /// stays where they put it (the list keeps following) until the control
  /// brings it back to the bus.
  bool _paused = false;


  static const _srcRoute = 'bp-route';
  static const _srcDone = 'bp-route-done';
  static const _srcRest = 'bp-route-rest';
  static const _srcStops = 'bp-stops';
  static const _srcBus = 'bp-bus';

  static Map<String, dynamic> _collection(List<Map<String, dynamic>> features) => {
    'type': 'FeatureCollection',
    'features': features,
  };

  static Map<String, dynamic> _lineFeature(List<LngLat> line) => {
    'type': 'Feature',
    'properties': <String, dynamic>{},
    'geometry': {
      'type': 'LineString',
      'coordinates': [
        for (final p in line) [p.lng, p.lat],
      ],
    },
  };

  static Map<String, dynamic> _pointFeature(LngLat p, Map<String, dynamic> props) => {
    'type': 'Feature',
    'properties': props,
    'geometry': {
      'type': 'Point',
      'coordinates': [p.lng, p.lat],
    },
  };

  /// Adds a brand marker (the 3x PNG) to the style under its asset name.
  Future<void> _addMarker(MapLibreMapController c, String asset) async {
    if (!_images.add(asset)) return;
    try {
      final name = asset.split('/').last;
      final data = await rootBundle.load('assets/markers/3.0x/$name');
      await c.addImage(asset, data.buffer.asUint8List(), false, 3);
    } catch (e) {
      _images.remove(asset);
      rethrow;
    }
  }

  /// The chevron in [color], once per style.
  Future<String> _addChevron(MapLibreMapController c, Color color) async {
    final name = 'arrow|${_hex(color)}';
    if (_images.add(name)) {
      try {
        await c.addImage(name, await paintChevron(color), false, busMarkerPixelRatio);
      } catch (_) {
        _images.remove(name);
        rethrow;
      }
    }
    return name;
  }

  /// The route as a line with sources for the travelled and remaining
  /// part, chevrons, stops and the bus, on GeoJSON layers above the basemap.
  /// Stops and the bus always show, also over each other and the basemap
  /// labels (otherwise the map hides stop markers where a street name is,
  /// #15); stops push chevrons and basemap labels aside.
  Future<void> _addLayers(
    MapLibreMapController c,
    String hex,
    String casing, {
    required String arrowAhead,
    required String arrowDone,
  }) async {
    // Idempotent: a setup that failed half-way is redone from scratch.
    for (final id in [
      'bp-bus',
      'bp-stops',
      'bp-arrows-done',
      'bp-arrows-rest',
      'bp-route-done',
      'bp-route-rest',
      'bp-route-casing',
    ]) {
      try {
        await c.removeLayer(id);
      } catch (_) {}
    }
    final empty = _collection(const []);
    for (final id in [_srcRoute, _srcDone, _srcRest, _srcStops, _srcBus]) {
      try {
        await c.removeSource(id);
      } catch (_) {}
      await c.addGeoJsonSource(id, empty);
    }
    // Route: 6 px in the route colour with a 2 px casing (brand README, Map
    // markers); the part still ahead lighter.
    await c.addLineLayer(
      _srcRoute,
      'bp-route-casing',
      LineLayerProperties(lineColor: casing, lineWidth: 10, lineJoin: 'round', lineCap: 'round'),
    );
    await c.addLineLayer(
      _srcRest,
      'bp-route-rest',
      LineLayerProperties(lineColor: hex, lineOpacity: 0.35, lineWidth: 6, lineJoin: 'round', lineCap: 'round'),
    );
    await c.addLineLayer(
      _srcDone,
      'bp-route-done',
      LineLayerProperties(lineColor: hex, lineWidth: 6, lineJoin: 'round', lineCap: 'round'),
    );
    // Direction of travel: chevrons on the line every 120 px, rotated with
    // it (brand README, "Direction of travel"). They give way to the stop
    // markers (collision), so they are not drawn through a stop. On the
    // travelled part in onPrimary, as in the brand; on the light part still
    // ahead a white chevron would hardly show, so it takes the route colour.
    for (final (src, id, icon) in [(_srcRest, 'bp-arrows-rest', arrowAhead), (_srcDone, 'bp-arrows-done', arrowDone)]) {
      await c.addSymbolLayer(
        src,
        id,
        SymbolLayerProperties(
          iconImage: icon,
          symbolPlacement: 'line',
          symbolSpacing: 120,
          iconRotationAlignment: 'map',
          iconKeepUpright: false,
        ),
      );
    }
    // Stops always show (allow overlap) but take their place in the
    // collision index, so chevrons and basemap labels below give way.
    await c.addSymbolLayer(
      _srcStops,
      'bp-stops',
      const SymbolLayerProperties(
        iconImage: ['get', 'icon'],
        // The end markers' labels are beside the marker: the image is moved
        // so the marker stays on the stop.
        iconOffset: ['get', 'offset'],
        iconAllowOverlap: true,
        iconIgnorePlacement: false,
        symbolSortKey: ['get', 'z'],
        // Passed stops muted (#101): a feature property, so the layer stays
        // and only the source changes when the bus moves on.
        iconOpacity: ['get', 'opacity'],
      ),
    );
    await c.addSymbolLayer(
      _srcBus,
      'bp-bus',
      const SymbolLayerProperties(
        iconImage: ['get', 'icon'],
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
        symbolSortKey: ['get', 'z'],
      ),
    );
  }

  Future<void> _drawNow({bool fit = false}) async {
    if (!mounted) return;
    final c = _controller;
    final d = _data;
    if (c == null || d == null || !_styleLoaded) return;
    final now = AppScope.read(context).clock();
    final l = context.l10n;
    // Colours of the map, not of the app: the light basemap keeps the light
    // palette in the dark theme. Route: primary, 2 px casing in white (light)
    // or the background colour (dark) (brand README, Map markers).
    final bp = _dark ? BuspilotColors.dark : BuspilotColors.light;
    final hex = _hex(parseHexColor(widget.route.color) ?? bp.primary);
    final casing = _dark ? _hex(bp.background) : '#FFFFFF';
    final gen = _styleGen;
    if (!_layersAdded) {
      final ahead = await _addChevron(c, parseHexColor(widget.route.color) ?? bp.primary);
      final done = await _addChevron(c, bp.onPrimary);
      await _addLayers(c, hex, casing, arrowAhead: ahead, arrowDone: done);
      // The style changed meanwhile: the next draw sets up the new one.
      if (gen != _styleGen || !mounted) return;
      _layersAdded = true;
    }
    if (!_fitted) fit = true;

    // Stops in route order, with their places along the line.
    final patternStops = widget.pattern.stops;
    final positions = [for (final s in patternStops) d.stops[s.stopId]];
    final line = MeasuredLine(d.line);
    final measures = line.measureStops(positions);
    final markers = mapStopMarkers(
      stopIds: [for (final s in patternStops) s.stopId],
      sequences: [for (final s in patternStops) s.sequence],
      followed: widget.followedSequences,
      dark: _dark,
      passed: widget.passedSequences,
    );
    final stopFeatures = <Map<String, dynamic>>[];
    for (final (z, m) in markers.indexed) {
      final p = positions[m.index];
      if (p == null) continue;
      final end = m.end;
      var icon = m.icon;
      var offset = const [0.0, 0.0];
      if (end == null) {
        await _addMarker(c, m.icon);
      } else {
        // The neighbouring stops with a known place.
        LngLat? near(int from, int step) {
          for (var i = from; i >= 0 && i < positions.length; i += step) {
            final q = positions[i];
            if (q != null && (q.lat != p.lat || q.lng != p.lng)) return q;
          }
          return null;
        }

        final neighbours = [
          if (end != RouteEnd.destination) ?near(1, 1),
          if (end != RouteEnd.start) ?near(positions.length - 2, -1),
        ];
        icon = await _endIcon(c, m.icon, end, endLabelSide(p, neighbours), bp, l);
        offset = _offsets[icon] ?? offset;
      }
      if (!mounted || gen != _styleGen) return;
      stopFeatures.add(_pointFeature(p, {'icon': icon, 'z': z, 'offset': offset, 'opacity': stopMarkerOpacity(m)}));
    }
    await c.setGeoJsonSource(_srcStops, _collection(stopFeatures));

    final v = _vehicle;
    final fresh = v != null && busMarkerFor(v, now: now, arriving: false, maxAge: widget.vehicleMaxAge) != 'assets/markers/bus-no-signal.png';
    if (line.points.length >= 2) {
      // By the timetable nothing is known to be travelled: the line stays
      // light, only the hollow bus moves.
      final at = widget.estimate
          ? 0.0
          : line.travelledDistance(
              travelled: widget.travelled,
              stopMeasures: measures,
              vehicle: fresh && widget.tripInstanceId != null ? v.position : null,
            );
      final split = line.splitAt(at);
      await c.setGeoJsonSource(_srcRoute, _collection([_lineFeature(line.points)]));
      await c.setGeoJsonSource(_srcDone, _collection([if (split.done.length >= 2) _lineFeature(split.done)]));
      await c.setGeoJsonSource(_srcRest, _collection([if (split.rest.length >= 2) _lineFeature(split.rest)]));
    }

    if (fit) {
      final all = [...d.line, ...d.stops.values];
      if (all.isNotEmpty) {
        await c.moveCamera(CameraUpdate.newLatLngBounds(_bounds(all), left: 32, right: 72, top: 32, bottom: 32));
        _fitted = true;
      }
    }
    if (v != null) {
      _setEstimated(null);
      final base = busMarkerFor(v, now: now, arriving: widget.arriving, maxAge: widget.vehicleMaxAge);
      await _addMarker(c, base);
      final icon = await _busIcon(c, base, bp, l);
      if (!mounted) return;
      await c.setGeoJsonSource(
        _srcBus,
        _collection([
          _pointFeature(v.position, {'icon': icon, 'z': 2}),
        ]),
      );
      // Not awaited: newer positions must not wait behind the animation.
      if (widget.follow && !_paused) unawaited(_centerOnBus(c).catchError((Object _) {}));
    } else if (widget.estimate && widget.tripInstanceId == null) {
      final p = estimatedPosition(travelled: widget.travelled, stops: positions, line: line, stopMeasures: measures);
      _setEstimated(p);
      if (p == null) {
        await c.setGeoJsonSource(_srcBus, _collection(const []));
        return;
      }
      final icon = await _estimateIcon(c, bp, l);
      if (!mounted || gen != _styleGen) return;
      await c.setGeoJsonSource(
        _srcBus,
        _collection([
          _pointFeature(p, {'icon': icon, 'z': 1}),
        ]),
      );
      if (widget.follow && !_paused) unawaited(_centerOnBus(c).catchError((Object _) {}));
    } else {
      _setEstimated(null);
      await c.setGeoJsonSource(_srcBus, _collection(const []));
    }
  }

  /// Sets the estimated bus; rebuilds when the follow control comes or goes.
  void _setEstimated(LngLat? p) {
    final had = _estimated != null;
    _estimated = p;
    if (had != (p != null) && mounted) setState(() {});
  }

  /// The hollow marker of the estimated bus, with its label the first time
  /// per route (and for as long as this map is open then).
  Future<String> _estimateIcon(MapLibreMapController c, BuspilotColors bp, AppLocalizations l) async {
    final store = AppScope.read(context).store;
    final routeId = widget.route.id;
    _estimateLabel ??= !store.estimateLabelSeen(routeId);
    final label = _estimateLabel! ? l.mapEstimateLabel : null;
    final name = 'estimate|$_dark|${label ?? ''}';
    if (_images.add(name)) {
      try {
        final bytes = await paintEstimatedBusMarker(
          colors: bp,
          casing: _dark ? bp.background : const Color(0xFFFFFFFF),
          label: label,
        );
        await c.addImage(name, bytes, false, busMarkerPixelRatio);
      } catch (_) {
        _images.remove(name);
        rethrow;
      }
    }
    // Seen once it is on the map.
    if (label != null) unawaited(store.setEstimateLabelSeen(routeId));
    return name;
  }

  /// Moves the camera to the bus, keeping the zoom.
  Future<void> _centerOnBus(MapLibreMapController c) async {
    final p = _busPosition;
    if (p == null) return;
    // No duration: iOS would fly (zoom out and in) on longer moves.
    await c.animateCamera(CameraUpdate.newLatLng(LatLng(p.lat, p.lng)));
  }

  void _setFollow(bool on) => widget.onFollowChanged?.call(on);

  /// [base], or [base] with the ETA label and delay badge painted on. No
  /// labels without a signal: the position and the times are not known.
  Future<String> _busIcon(MapLibreMapController c, String base, BuspilotColors bp, AppLocalizations l) async {
    if (base == 'assets/markers/bus-no-signal.png') return base;
    final eta = widget.etaMinutes;
    final delay = widget.delayMinutes;
    final etaText = eta != null && eta > 0 ? l.mapEtaLabel(eta) : null;
    final delayText = delay != null && delay > 0 ? l.mapDelayBadge(delay) : null;
    if (etaText == null && delayText == null) return base;
    final name = 'bus|$base|$_dark|${etaText ?? ''}|${delayText ?? ''}';
    if (_images.add(name)) {
      try {
        final bytes = await paintBusMarker(markerAsset: base, colors: bp, eta: etaText, delay: delayText);
        await c.addImage(name, bytes, false, busMarkerPixelRatio);
      } catch (_) {
        _images.remove(name);
        return base;
      }
    }
    return name;
  }

  /// The first or last stop marker [base] with its label (「始発」/「終点」,
  /// on a loop 「始発・終点」) painted on [side], its icon offset in
  /// [_offsets]; [base] alone if painting fails.
  Future<String> _endIcon(
    MapLibreMapController c,
    String base,
    RouteEnd end,
    LabelSide side,
    BuspilotColors bp,
    AppLocalizations l,
  ) async {
    final label = switch (end) {
      RouteEnd.start => l.routeStart,
      RouteEnd.destination => l.routeDestination,
      RouteEnd.loop => l.routeStartAndDestination,
    };
    final name = 'end|$base|$label|${side.name}';
    if (_images.add(name)) {
      try {
        final painted = await paintTerminalMarker(
          markerAsset: base,
          label: label,
          colors: bp,
          casing: _dark ? bp.background : const Color(0xFFFFFFFF),
          side: side,
        );
        await c.addImage(name, painted.png, false, busMarkerPixelRatio);
        _offsets[name] = [painted.offset.dx, painted.offset.dy];
      } catch (_) {
        _images.remove(name);
        await _addMarker(c, base);
        return base;
      }
    }
    return name;
  }

  LatLngBounds _bounds(List<LngLat> points) {
    var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0;
    for (final p in points) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLng = math.min(minLng, p.lng);
      maxLng = math.max(maxLng, p.lng);
    }
    return LatLngBounds(southwest: LatLng(minLat, minLng), northeast: LatLng(maxLat, maxLng));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    if (_failed) {
      // A next step: try again (brand voice).
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.mapFailed, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  setState(() => _failed = false);
                  _load();
                },
                child: Text(l.retry),
              ),
            ],
          ),
        ),
      );
    }
    if (_data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_data!.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(l.mapUnavailable, textAlign: TextAlign.center),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (_size != null && _size != size) {
          // Full screen or back: frame the route for the new size.
          _fitted = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _draw();
          });
        }
        _size = size;
        // The bus is only there at map level (the engine sends no position
        // otherwise), so the control is too.
        // Always a Stack, so the map view is not rebuilt when the control
        // comes and goes.
        final showFollow = (_vehicle != null && widget.tripInstanceId != null) || _estimated != null;
        if (showFollow != _busShown) {
          _busShown = showFollow;
          WidgetsBinding.instance.addPostFrameCallback((_) => widget.onBusShown?.call(showFollow));
        }
        final l = context.l10n;
        return Stack(
          children: [
            Positioned.fill(child: _map(context)),
            if (showFollow)
              Positioned(
                left: 8,
                bottom: 8,
                // One toggle button, so screen readers announce its state.
                // Following: stop. Paused by a pan: back to the bus. Off: on.
                child: IconButton.filledTonal(
                  key: const Key('map-follow'),
                  tooltip: !widget.follow
                      ? l.mapFollowBus
                      : _paused
                      ? l.mapBackToBus
                      : l.mapStopFollowing,
                  isSelected: widget.follow && !_paused,
                  icon: Icon(widget.follow ? Icons.my_location : Icons.navigation_outlined),
                  selectedIcon: const Icon(Icons.navigation),
                  onPressed: () {
                    if (widget.follow && _paused) {
                      setState(() => _paused = false);
                      final c = _controller;
                      if (c != null) unawaited(_centerOnBus(c).catchError((Object _) {}));
                    } else {
                      _setFollow(!widget.follow);
                    }
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _map(BuildContext context) {
    return MapLibreMap(
      styleString: _style,
      initialCameraPosition: CameraPosition(
        target: LatLng(_data!.line.firstOrNull?.lat ?? 35.68, _data!.line.firstOrNull?.lng ?? 139.76),
        zoom: 13,
      ),
      myLocationEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      attributionButtonPosition: AttributionButtonPosition.bottomRight,
      onMapCreated: (c) => _controller = c,
      // A pan or zoom by hand ends auto-follow, as in navigation apps.
      onCameraMoveStarted: (reason) {
        if (reason == CameraMoveReason.gesture && widget.follow && !_paused) setState(() => _paused = true);
      },
      onStyleLoadedCallback: () {
        _styleLoaded = true;
        _styleGen++;
        _layersAdded = false;
        _images.clear();
        _offsets.clear();
        _draw();
      },
    );
  }
}
