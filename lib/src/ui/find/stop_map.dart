import 'dart:async';
import 'dart:math' show Point;

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../../area/area_data.dart';
import '../../area/area_nearby.dart';
import '../../area/area_search.dart';
import '../../area/stop_map_data.dart';
import '../../data/ewkb.dart' show LngLat;
import '../../state/app_state.dart';
import '../../state/local_store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'find_widgets.dart';

/// The stops of the downloaded areas on a map (rider-app#74): circles with a
/// count from far away, one marker for each stop closer in, its poles and
/// their names at street level. A tap opens the stop's next buses, a tap on
/// a count zooms in. The field on top finds a stop by name and moves the map
/// there.
///
/// It opens on the rider and their nearest stops when they use their
/// position, else where they last looked, else on their prefecture; it never
/// goes to the rider by itself. The rider is a dot drawn by the app
/// (MapLibre's own location layer stays off).
class StopMap extends StatefulWidget {
  const StopMap({
    super.key,
    required this.areas,
    required this.at,
    required this.minMetres,
    required this.near,
    required this.onStop,
    required this.onSearching,
    this.asked = false,
  });

  final List<AreaData> areas;
  final LngLat? at;

  /// The rider asked for their position just now: the map goes there, also
  /// when it shows a stop they picked.
  final bool asked;

  /// The least the map shows across around [at], in metres.
  final double minMetres;
  final List<NearbyStop> near;
  final void Function(StopGroup) onStop;

  /// The rider types in the field, or stopped: the map needs the room.
  final void Function(bool) onSearching;

  @override
  State<StopMap> createState() => _StopMapState();
}

class _StopMapState extends State<StopMap> with WidgetsBindingObserver {
  static const _places = 'bp-stops',
      _poles = 'bp-stop-poles',
      _selectedSrc = 'bp-stop-selected',
      _meSrc = 'bp-stops-me';
  static const _clusterLayer = 'bp-stops-cluster', _countLayer = 'bp-stops-count';
  static const _placeLayer = 'bp-stops-place', _placeNames = 'bp-stops-place-name';
  static const _poleLayer = 'bp-stops-pole', _poleNames = 'bp-stops-pole-name';
  static const _selectedLayer = 'bp-stop-selected', _selectedName = 'bp-stop-selected-name', _meLayer = 'bp-stops-me';

  static const _selectedPoles = 'bp-stop-selected-poles';

  /// Bottom to top.
  static const _layers = [
    _clusterLayer,
    _countLayer,
    _placeLayer,
    _poleLayer,
    _selectedPoles,
    _placeNames,
    _poleNames,
    _selectedLayer,
    _selectedName,
    _meLayer,
  ];
  static const _sources = [_places, _poles, _selectedSrc, _meSrc];

  /// Counts up to here, then every stop on its own.
  static const _clusterMaxZoom = 13.0;
  static const _namesFrom = 14.0;

  /// From here each pole of a stop instead of one marker.
  static const _polesFrom = 16.0;

  MapLibreMapController? _controller;
  late LocalStore _store;
  StopMapData? _data;
  StopGroup? _selected;
  bool _searching = false;
  final _search = GlobalKey<StopMapSearchState>();

  /// Where the map opened, once its size is known.
  MapView? _start;

  /// A view was saved since the map opened.
  bool _kept = false;

  /// The view was fitted to the rider once; a style that loads again
  /// (theme, language) leaves the camera where the rider moved it.
  bool _fitted = false;

  /// The rider picked something to look at: a position that comes by itself
  /// does not take the map away.
  bool _looked = false;
  bool _drawn = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// The system may end the app while it is not shown.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _keepView();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = AppScope.read(context).store;
  }

  /// The timetables of the area the rider is in may come after the map.
  @override
  void didUpdateWidget(StopMap old) {
    super.didUpdateWidget(old);
    String key(List<AreaData> areas) => [for (final a in areas) '${a.id}@${a.version}'].join(',');
    // The rider looks at a stop they picked, or a place they tapped: the map stays there.
    if (old.at != widget.at) _fitted = (_selected != null || _looked) && !widget.asked;
    // So may the rider's position: the same map, so nothing typed is lost.
    if (_drawn && (key(old.areas) != key(widget.areas) || old.at != widget.at)) unawaited(_draw());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keepView();
    _controller?.onFeatureTapped.remove(_onTap);
    super.dispose();
  }

  /// The map opens here again. Not while it shows where the rider is: their
  /// position is not kept.
  void _keepView() {
    final camera = _controller?.cameraPosition, start = _start;
    if (camera == null || start == null || widget.at != null) return;
    final view = (centre: LngLat(camera.target.longitude, camera.target.latitude), zoom: camera.zoom);
    // Not moved: another prefecture opens on that one later.
    if (!_kept && distanceMetres(view.centre, start.centre) < 50 && (view.zoom - start.zoom).abs() < 0.1) return;
    _kept = true;
    unawaited(_store.setStopMapView(encodeView(view)));
  }

  MapView _startView(BoxConstraints size) {
    // With the rider's position: them, so the map does not first load the
    // whole area (rider-app#180).
    if (widget.at case final at?) return (centre: at, zoom: 14);
    final last = decodeView(_store.stopMapView);
    if (last != null && viewInAreas(last, widget.areas)) return last;
    final chosen = AppScope.read(context).areas.chosen;
    final area = widget.areas.firstWhere((a) => a.id == chosen.firstOrNull, orElse: () => widget.areas.first);
    return viewOfArea(area, width: size.maxWidth, height: size.maxHeight);
  }

  /// The rider turns to the map: it stays where they look. Unless they asked
  /// to be shown where they are and only closed the search ([picked] nothing).
  void _endSearch({required bool picked}) {
    if (_searching && (picked || !widget.asked)) _looked = _fitted = true;
    _search.currentState?.close();
  }

  void _open(StopGroup stop) {
    _endSearch(picked: true);
    unawaited(_select(stop));
    widget.onStop(stop);
  }

  void _onTap(Point<double> point, LatLng at, String id, String layerId, Annotation? _) {
    if (layerId == _clusterLayer) {
      _endSearch(picked: true);
      unawaited(_openCluster(point, at));
    } else if (layerId == _selectedLayer || layerId == _selectedName) {
      if (_selected case final stop?) widget.onStop(stop);
    } else if (_data?.stop(id) case final stop?) {
      _open(stop);
    }
  }

  /// Next to a marker: the nearest one within a finger's width.
  Future<void> _onMapClick(Point<double> point, LatLng at) async {
    final c = _controller;
    if (c == null) return _endSearch(picked: false);
    StopGroup? best;
    try {
      final hits = await c.queryRenderedFeaturesInRect(
        Rect.fromCenter(center: Offset(point.x, point.y), width: 48, height: 48),
        const [_placeLayer, _poleLayer],
        null,
      );
      var metres = double.infinity;
      for (final h in hits) {
        final stop = _data?.stop('${(h as Map)['id']}');
        final p = ((h['geometry'] as Map?)?['coordinates'] as List?)?.cast<num>();
        if (stop == null || p == null) continue;
        final d = distanceMetres(LngLat(at.longitude, at.latitude), LngLat(p[0].toDouble(), p[1].toDouble()));
        if (d < metres) (best, metres) = (stop, d);
      }
    } catch (e) {
      debugPrint('Stop map: nothing found at the tap: $e');
    }
    // Not before: closing the search may move the map under the finger.
    if (!mounted) return;
    best == null ? _endSearch(picked: false) : _open(best);
  }

  /// Zooms in to where the circle falls apart.
  Future<void> _openCluster(Point<double> point, LatLng at) async {
    final c = _controller;
    if (c == null) return;
    var target = at;
    var zoom = (c.cameraPosition?.zoom ?? 10) + 2;
    try {
      final hits = await c.queryRenderedFeaturesInRect(
        Rect.fromCenter(center: Offset(point.x, point.y), width: 24, height: 24),
        const [_clusterLayer],
        null,
      );
      if (hits.isNotEmpty) {
        final hit = hits.first as Map;
        final p = ((hit['geometry'] as Map)['coordinates'] as List).cast<num>();
        target = LatLng(p[1].toDouble(), p[0].toDouble());
        final id = ((hit['properties'] as Map)['cluster_id'] as num).toInt();
        zoom = await c.getClusterExpansionZoom(_places, id) + 0.5;
      }
    } catch (e) {
      debugPrint('Stop map: circle not opened exactly: $e');
    }
    if (mounted) await _move(target, zoom);
  }

  Future<void> _move(LatLng to, double zoom) async {
    try {
      await _controller?.animateCamera(CameraUpdate.newLatLngZoom(to, zoom));
    } catch (e) {
      debugPrint('Stop map not moved: $e');
    }
  }

  Future<void> _select(StopGroup? stop) async {
    setState(() => _selected = stop);
    if (!_drawn) return;
    try {
      final c = _controller, lang = context.lang;
      await c?.setGeoJsonSource(_selectedSrc, _selectedPoint(lang));
      await c?.setLayerFilter(_placeNames, _otherPlaces);
      await c?.setLayerFilter(_selectedPoles, _isSelected);
    } catch (e) {
      debugPrint('Stop map: selection not drawn: $e');
    }
  }

  /// Not a circle with a count.
  static const List<Object> _single = [
    '!',
    ['has', 'point_count'],
  ];

  List<Object> get _isSelected => [
    '==',
    ['get', 'stop'],
    _selected?.key ?? '',
  ];

  /// The selected stop has a larger name of its own.
  List<Object> get _otherPlaces => [
    'all',
    _single,
    ['!', _isSelected],
  ];

  Map<String, dynamic> _selectedPoint(String lang) => switch (_selected) {
    final s? => onePoint(placePoint(s), name: s.name.resolve(lang)),
    null => emptyFeatures,
  };

  /// Picked from the list of the field.
  void _goTo(StopGroup stop) {
    _looked = _fitted = true;
    unawaited(_select(stop));
    final p = placePoint(stop);
    unawaited(_move(LatLng(p.lat, p.lng), _polesFrom - 0.5));
  }

  void _setSearching(bool on) {
    if (on == _searching) return;
    setState(() => _searching = on);
    widget.onSearching(on);
    if (on || !_drawn) return;
    unawaited(_showRider());
  }

  /// One after the other: timetables may come while the style still loads.
  Future<void> _drawing = Future.value();
  Future<void> _draw() => _drawing = _drawing.then((_) => _drawNow());

  Future<void> _drawNow() async {
    final c = _controller;
    if (c == null || !mounted) return;
    _drawn = true;
    final lang = context.lang;
    final bp = context.brand;
    final data = _data = StopMapData(widget.areas, lang);
    // The stop as the new timetables have it, or none.
    if (_selected case final s?) setState(() => _selected = data.byKey(s.key));
    String hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final primary = hex(bp.primary), onPrimary = hex(bp.onPrimary), surface = hex(bp.surface), text = hex(bp.text);
    // Idempotent: a style that loads again keeps nothing from before.
    for (final id in _layers.reversed) {
      try {
        await c.removeLayer(id);
      } catch (_) {}
    }
    for (final id in _sources) {
      try {
        await c.removeSource(id);
      } catch (_) {}
    }
    // The base map's own bus stops, without timetables here.
    try {
      await c.setLayersVisibility(const ['poi-bus-stop'], false);
    } catch (_) {}
    SymbolLayerProperties names({bool always = false}) => SymbolLayerProperties(
      textField: ['get', 'name'],
      // The fonts of the Buspilot map styles.
      textFont: ['MPLUSRounded1c-${always ? 'Bold' : 'Medium'}'],
      textSize: always ? 14 : 13,
      textColor: text,
      textHaloColor: surface,
      textHaloWidth: 1.6,
      // Under the marker, or beside it where another name is in the way;
      // one that fits nowhere waits until the map is closer.
      textVariableAnchor: ['top', 'left', 'right', 'bottom'],
      textRadialOffset: always ? 1.3 : 1.1,
      textJustify: 'auto',
      textMaxWidth: 9,
      textAllowOverlap: always,
      // Larger stops first.
      symbolSortKey: always
          ? null
          : [
              '-',
              0,
              [
                'coalesce',
                ['get', 'poles'],
                1,
              ],
            ], //
    );
    CircleLayerProperties marker({required String fill, required String ring, double radius = 8}) =>
        CircleLayerProperties(circleRadius: radius, circleColor: fill, circleStrokeColor: ring, circleStrokeWidth: 3);
    try {
      await c.addSource(
        _places,
        GeojsonSourceProperties(data: emptyFeatures, cluster: true, clusterRadius: 48, clusterMaxZoom: _clusterMaxZoom),
      );
      // Set apart, so the features keep their ids.
      await c.setGeoJsonSource(_places, data.places);
      await c.addGeoJsonSource(_poles, data.poles);
      await c.addGeoJsonSource(_selectedSrc, _selectedPoint(lang));
      await c.addCircleLayer(
        _places,
        _clusterLayer,
        CircleLayerProperties(
          circleRadius: [
            'step',
            ['get', 'point_count'],
            16,
            10,
            19,
            100,
            23,
            1000,
            28,
          ], //
          circleColor: primary,
          circleStrokeColor: surface,
          circleStrokeWidth: 2,
        ),
        filter: ['has', 'point_count'],
      );
      await c.addSymbolLayer(
        _places,
        _countLayer,
        SymbolLayerProperties(
          textField: [
            'to-string',
            ['get', 'point_count'],
          ], //
          textFont: ['MPLUSRounded1c-Bold'],
          textSize: 13,
          textColor: onPrimary,
          textAllowOverlap: true,
          textIgnorePlacement: true,
        ),
        filter: ['has', 'point_count'],
        enableInteraction: false,
      );
      final selected = marker(fill: hex(bp.accent), ring: hex(bp.primaryStrong), radius: 11);
      await c.addCircleLayer(
        _places,
        _placeLayer,
        marker(fill: surface, ring: primary),
        filter: _single,
        maxzoom: _polesFrom,
      );
      await c.addCircleLayer(
        _poles,
        _poleLayer,
        marker(fill: surface, ring: primary),
        minzoom: _polesFrom,
      );
      await c.addCircleLayer(_poles, _selectedPoles, selected, filter: _isSelected, minzoom: _polesFrom);
      await c.addSymbolLayer(
        _places,
        _placeNames,
        names(),
        filter: _otherPlaces,
        minzoom: _namesFrom,
        maxzoom: _polesFrom,
      );
      await c.addSymbolLayer(_poles, _poleNames, names(), minzoom: _polesFrom);
      await c.addCircleLayer(_selectedSrc, _selectedLayer, selected, maxzoom: _polesFrom);
      await c.addSymbolLayer(_selectedSrc, _selectedName, names(always: true), maxzoom: _polesFrom);
      if (widget.at case final at?) {
        await c.addGeoJsonSource(_meSrc, onePoint(at));
        await c.addCircleLayer(
          _meSrc,
          _meLayer,
          CircleLayerProperties(
            circleRadius: 7,
            circleColor: hex(bp.accent),
            circleStrokeColor: '#ffffff',
            circleStrokeWidth: 2,
          ),
          enableInteraction: false,
        );
      }
    } catch (e) {
      debugPrint('Stop map not drawn: $e');
    }
    await _showRider();
  }

  /// The rider and their nearest stops in view.
  Future<void> _showRider() async {
    final c = _controller;
    final at = widget.at;
    if (c == null || at == null || !mounted || _fitted) return;
    // Under the list of the search: when that ends.
    if (_searching) return;
    _fitted = true;
    final view = nearbyView(at, widget.near, minMetres: widget.minMetres);
    try {
      await c.moveCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(southwest: LatLng(view.sw.lat, view.sw.lng), northeast: LatLng(view.ne.lat, view.ne.lng)),
          left: 40,
          // Under the search field.
          top: 88,
          right: 40,
          bottom: 40,
        ),
      );
    } catch (e) {
      debugPrint('Stop map not moved: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final selected = _selected;
    return Stack(
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, size) {
              final start = _start ??= _startView(size);
              return MapLibreMap(
                styleString: state.maps.styleFor(Theme.of(context).brightness, context.lang),
                initialCameraPosition: CameraPosition(
                  target: LatLng(start.centre.lat, start.centre.lng),
                  zoom: start.zoom,
                ),
                trackCameraPosition: true,
                myLocationEnabled: false,
                rotateGesturesEnabled: false,
                tiltGesturesEnabled: false,
                attributionButtonPosition: AttributionButtonPosition.bottomRight,
                onMapCreated: (c) {
                  _controller = c;
                  c.onFeatureTapped.add(_onTap);
                },
                onMapClick: (point, at) => unawaited(_onMapClick(point, at)),
                onStyleLoadedCallback: () => unawaited(_draw()),
              );
            },
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          top: 12,
          bottom: 12,
          child: LayoutBuilder(
            builder: (context, size) {
              final card = !_searching && selected != null;
              // Landscape, or large text on a small phone: one at a time.
              final low = size.maxHeight < MediaQuery.textScalerOf(context).scale(200);
              return Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Offstage(
                      offstage: low && card,
                      child: StopMapSearch(key: _search, onPick: _goTo, onSearching: _setSearching),
                    ),
                  ),
                  if (card)
                    Flexible(
                      flex: low ? 1000 : 1,
                      child: Padding(
                        // Above the map's attribution.
                        padding: EdgeInsets.only(bottom: low ? 0 : 28),
                        child: SingleChildScrollView(
                          child: _SelectedCard(
                            stop: selected,
                            onOpen: () => widget.onStop(selected),
                            onClose: () => unawaited(_select(null)),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The stop picked on the map, by name; a tap opens its next buses.
class _SelectedCard extends StatelessWidget {
  const _SelectedCard({required this.stop, required this.onOpen, required this.onClose});

  final StopGroup stop;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('stop-map-selected'),
    elevation: 3,
    borderRadius: BorderRadius.circular(12),
    clipBehavior: Clip.antiAlias,
    color: Theme.of(context).colorScheme.surface,
    child: ListTile(
      onTap: onOpen,
      leading: const Icon(Icons.schedule),
      title: StopNameText(stop.name),
      subtitle: Text(context.l10n.findTimetableButton),
      trailing: IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        icon: const Icon(Icons.close),
        onPressed: onClose,
      ),
    ),
  );
}

/// Finds a stop by name on the map: the field, and under it what matches.
/// The search runs on the phone, as on the search screen.
class StopMapSearch extends StatefulWidget {
  const StopMapSearch({super.key, required this.onPick, required this.onSearching});

  final void Function(StopGroup) onPick;
  final void Function(bool) onSearching;

  @override
  State<StopMapSearch> createState() => StopMapSearchState();
}

class StopMapSearchState extends State<StopMapSearch> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  /// The keyboard's search key was pressed: what was found stays open. On
  /// the iPhone the field loses the focus with the keyboard.
  bool _done = false;
  bool get _searching => _focus.hasFocus || _done;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (_focus.hasFocus) _done = false;
    _changed();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    widget.onSearching(_searching);
  }

  /// The rider turned to the map.
  void close() {
    _done = false;
    _focus.unfocus();
    _changed();
  }

  void _submit() {
    _done = _text.text.trim().isNotEmpty;
    _focus.unfocus();
    _changed();
  }

  void _clear() {
    _text.clear();
    _done = false;
    _changed();
  }

  void _pick(StopGroup stop) {
    _text.clear();
    widget.onPick(stop);
    close();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final theme = Theme.of(context);
    final query = _text.text.trim();
    final open = _searching && query.isNotEmpty;
    final found = open ? AppScope.of(context).areas.index.search(query, limit: 20) : const <StopGroup>[];
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('stop-map-query'),
            controller: _text,
            focusNode: _focus,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: l.findField,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              suffixIcon: _text.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                      icon: const Icon(Icons.clear),
                      onPressed: _clear,
                    ),
            ),
            onChanged: (_) => setState(() {}),
            onEditingComplete: _submit,
          ),
          if (open && found.isEmpty)
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Text(l.findNoMatch(query)),
              ),
            )
          else if (open)
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  for (final g in found)
                    ListTile(
                      key: ValueKey('stop-map-${g.key}'),
                      onTap: () => _pick(g),
                      title: StopNameText(g.name),
                      subtitle: Text(
                        [for (final op in g.operators) op.name.resolve(lang), g.area.name.resolve(lang)].join(' · '),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
