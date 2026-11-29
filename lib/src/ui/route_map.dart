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
    this.stale = false,
    this.dataVersion,
    this.followedSequences = const {},
    this.travelled = -1,
    this.follow = false,
    this.onFollowChanged,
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
  /// polls Supabase for it (fallback when the engine is not reachable).
  final bool engineLive;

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

  /// How far the bus has come along the stops (BusProgress units; -1 before
  /// the start, the number of stops when finished): the line is solid up to
  /// there (the bus itself where its position is known) and light after.
  final double travelled;

  /// Follow mode (one control for the map and the stop list): the camera
  /// keeps the bus in view at the rider's zoom.
  final bool follow;

  /// The rider turned follow mode on or off with the control. A pan or zoom
  /// by hand only pauses the camera (the list keeps following), as in
  /// navigation apps; the control then brings the camera back to the bus.
  final ValueChanged<bool>? onFollowChanged;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// A bus position older than this is shown as "no signal" (位置不明): grey
/// tile, no dot. The same default as the admin console.
/// Measured with the phone's clock: a clock more than this fast shows every
/// bus as no signal (the admin console has the same limit with the browser's).
const staleVehicleAfter = Duration(minutes: 2);

/// The bus marker for [vehicle] at [now]: no signal when the position is
/// stale, else arriving (yamabuki halo) or the plain bus.
String busMarkerFor(VehiclePosition vehicle, {required DateTime now, required bool arriving}) {
  final at = vehicle.recordedAt;
  if (at != null && now.difference(at) > staleVehicleAfter) return 'assets/markers/bus-no-signal.png';
  return arriving ? 'assets/markers/bus-arriving.png' : 'assets/markers/bus-marker.png';
}

class _RouteMapState extends State<RouteMap> {
  MapLibreMapController? _controller;
  MapData? _data;
  VehiclePosition? _vehicle;

  /// The trip [_vehicle] belongs to.
  String? _vehicleTrip;
  bool _styleLoaded = false;
  Timer? _timer;
  bool _failed = false;

  /// Painted bus markers already added to the current style.
  final Set<String> _images = {};

  /// The map style is dark (only with a dark style URL); else the light
  /// casing, stop marker and colours are used in both app themes.
  bool _dark = false;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _loadVehicle());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = AppScope.of(context).mapIsDark(Theme.of(context).brightness);
    if (dark != _dark) {
      // The style changes (only with a dark style URL): lines, symbols and
      // images are drawn again once it has loaded.
      _dark = dark;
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
        !setEquals(old.followedSequences, widget.followedSequences)) {
      _draw();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Route line and stops, once.
  Future<void> _load() async {
    try {
      final data = await AppScope.read(context).api.fetchMapData(
        shapeId: widget.pattern.shapeId,
        stopIds: [for (final s in widget.pattern.stops) s.stopId],
      );
      if (!mounted) return;
      setState(() => _data = data);
      await _draw(fit: true);
      await _loadVehicle();
    } catch (_) {
      // Offline or not allowed: no map.
      if (mounted && _data == null) setState(() => _failed = true);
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

  /// The route as a line with sources for the travelled and remaining
  /// part, stops and the bus, on GeoJSON layers above the basemap. Symbols
  /// may overlap each other and the basemap labels: otherwise the map hides
  /// stop markers where a street name is (#15).
  Future<void> _addLayers(MapLibreMapController c, String hex, String casing) async {
    // Idempotent: a setup that failed half-way is redone from scratch.
    for (final id in ['bp-bus', 'bp-stops', 'bp-route-done', 'bp-route-rest', 'bp-route-casing']) {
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
    const symbols = SymbolLayerProperties(
      iconImage: ['get', 'icon'],
      iconAllowOverlap: true,
      iconIgnorePlacement: true,
      symbolSortKey: ['get', 'z'],
    );
    await c.addSymbolLayer(_srcStops, 'bp-stops', symbols);
    await c.addSymbolLayer(_srcBus, 'bp-bus', symbols);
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
    final stopIcon = _dark ? 'assets/markers/stop-dark.png' : 'assets/markers/stop.png';
    const myStopIcon = 'assets/markers/my-stop.png';
    final gen = _styleGen;
    if (!_layersAdded) {
      await _addMarker(c, stopIcon);
      await _addMarker(c, myStopIcon);
      await _addLayers(c, hex, casing);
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
    final stopFeatures = <Map<String, dynamic>>[];
    final drawn = <String>{};
    for (var i = 0; i < patternStops.length; i++) {
      final p = positions[i];
      if (p == null) continue;
      final mine = widget.followedSequences.contains(patternStops[i].sequence);
      // A loop visits a stop twice: one marker, "my stop" if either visit is
      // followed.
      final key = patternStops[i].stopId;
      if (!mine && drawn.contains(key)) continue;
      drawn.add(key);
      stopFeatures.add(_pointFeature(p, {'icon': mine ? myStopIcon : stopIcon, 'z': mine ? 1 : 0}));
    }
    await c.setGeoJsonSource(_srcStops, _collection(stopFeatures));

    final v = _vehicle;
    final fresh = v != null && busMarkerFor(v, now: now, arriving: false) != 'assets/markers/bus-no-signal.png';
    if (line.points.length >= 2) {
      final at = line.travelledDistance(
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
      final base = busMarkerFor(v, now: now, arriving: widget.arriving);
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
    } else {
      await c.setGeoJsonSource(_srcBus, _collection(const []));
    }
  }

  /// Moves the camera to the bus, keeping the zoom.
  Future<void> _centerOnBus(MapLibreMapController c) async {
    final v = _vehicle;
    if (v == null) return;
    // No duration: iOS would fly (zoom out and in) on longer moves.
    await c.animateCamera(CameraUpdate.newLatLng(LatLng(v.position.lat, v.position.lng)));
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
        final showFollow = _vehicle != null && widget.tripInstanceId != null;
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
      styleString: AppScope.of(context).mapStyleFor(Theme.of(context).brightness),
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
        _draw();
      },
    );
  }
}
