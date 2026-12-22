import 'dart:async';
import 'dart:math' show Point;

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../../area/area_data.dart';
import '../../area/area_nearby.dart';
import '../../area/area_places.dart';
import '../../area/area_search.dart';
import '../../data/ewkb.dart' show LngLat;
import '../../state/app_state.dart';
import '../widgets.dart';
import 'find_search_screen.dart';
import 'find_widgets.dart';
import 'open_data_info.dart';
import 'stop_departures_screen.dart';

/// "Stops near you" (rider-app#68): the stops of the downloaded areas on a
/// map, and, only when the rider chooses to use their position, the nearest
/// ones in a list. The position is asked on a tap, after one sentence, and
/// stays on the phone. Without it the map works by picking a stop.
class NearbyScreen extends StatefulWidget {
  const NearbyScreen({super.key});

  @override
  State<NearbyScreen> createState() => _NearbyScreenState();
}

class _NearbyScreenState extends State<NearbyScreen> {
  LngLat? _at;

  /// The rider asked and no position came (refused or unknown).
  bool _unknown = false;
  bool _asking = false;

  Future<void> _usePosition() async {
    final l = context.l10n;
    final state = AppScope.read(context);
    // One sentence why, before the system asks.
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.my_location),
        title: Text(l.nearbyAskTitle),
        content: Text(l.nearbyAskBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.notNow)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.continueButton)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _asking = true);
    LngLat? at;
    try {
      at = await state.position.current();
    } catch (_) {
      at = null;
    }
    if (!mounted) return;
    setState(() {
      _asking = false;
      _at = at;
      _unknown = at == null;
    });
  }

  void _open(StopGroup stop) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => StopDeparturesScreen(stop: stop)));

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final areas = state.areas.areas;
    final at = _at;
    final near = at == null ? const <NearbyStop>[] : nearestStops(areas, at);
    final hasMap = state.maps.url.isNotEmpty && areas.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(l.nearbyTitle)),
      body: ListView(
        children: [
          if (hasMap)
            SizedBox(
              height: 320,
              child: _NearbyMap(
                key: ValueKey('nearby-map-${at != null}'),
                areas: areas,
                at: at,
                near: near,
                onStop: _open,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(l.findPrivacy, style: theme.textTheme.bodySmall),
          ),
          if (state.position.available && at == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: FilledButton.tonalIcon(
                key: const ValueKey('nearby-use-position'),
                onPressed: _asking ? null : _usePosition,
                icon: const Icon(Icons.my_location),
                label: Text(l.nearbyUsePosition),
              ),
            ),
          if (_unknown)
            Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(l.nearbyNoPosition))
          else if (at == null && hasMap)
            Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(l.nearbyPickOnMap)),
          if (at != null && near.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(l.nearbyNone)),
          for (final n in near)
            ListTile(
              key: ValueKey('nearby-${n.stop.key}'),
              onTap: () => _open(n.stop),
              leading: const Icon(Icons.signpost_outlined),
              title: StopNameText(n.stop.name),
              subtitle: Text(
                [
                  l.nearbyDistance((n.metres / 10).round() * 10, walkMinutes(n.metres)),
                  for (final op in n.stop.operators) op.name.resolve(lang),
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: OutlinedButton.icon(
              key: const ValueKey('nearby-search'),
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FindSearchScreen())),
              icon: const Icon(Icons.search),
              label: Text(l.findField),
            ),
          ),
          if (areas.isNotEmpty)
            OpenDataInfo(
              entries: [for (final a in areas) ...openDataEntries(a, a.operators)],
            ),
        ],
      ),
    );
  }
}

/// The stops of the areas as dots; a tap opens the stop's next buses. The
/// rider's position, when they chose to use it, is a dot drawn by the app
/// (MapLibre's own location layer stays off), and the map then shows them
/// and their nearest stops (rider-app#180).
class _NearbyMap extends StatefulWidget {
  const _NearbyMap({super.key, required this.areas, required this.at, required this.near, required this.onStop});

  final List<AreaData> areas;
  final LngLat? at;
  final List<NearbyStop> near;
  final void Function(StopGroup) onStop;

  @override
  State<_NearbyMap> createState() => _NearbyMapState();
}

class _NearbyMapState extends State<_NearbyMap> {
  static const _src = 'bp-nearby-stops';
  static const _layer = 'bp-nearby-stops';
  static const _meSrc = 'bp-nearby-me';
  static const _meLayer = 'bp-nearby-me';

  MapLibreMapController? _controller;

  /// Feature id → stop, for taps.
  final _stops = <String, StopGroup>{};

  @override
  void dispose() {
    _controller?.onFeatureTapped.remove(_onTap);
    super.dispose();
  }

  void _onTap(Point<double> _, LatLng _, String id, String layerId, Annotation? _) {
    if (layerId != _layer) return;
    final stop = _stops[id];
    if (stop != null) widget.onStop(stop);
  }

  Future<void> _draw() async {
    final c = _controller;
    if (c == null || !mounted) return;
    final lang = context.lang;
    final scheme = Theme.of(context).colorScheme;
    final features = <Map<String, dynamic>>[];
    _stops.clear();
    for (final a in widget.areas) {
      final places = placeIndex(a);
      for (final (i, s) in a.stops.indexed) {
        final id = '${a.id}:$i';
        _stops[id] = places[i];
        features.add({
          'type': 'Feature',
          'id': id,
          'properties': {'name': s.name.resolve(lang)},
          'geometry': {
            'type': 'Point',
            'coordinates': [s.lon, s.lat],
          },
        });
      }
    }
    String hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    // Idempotent: a style that loads again keeps nothing from before.
    for (final id in [_meLayer, _layer]) {
      try {
        await c.removeLayer(id);
      } catch (_) {}
    }
    for (final id in [_meSrc, _src]) {
      try {
        await c.removeSource(id);
      } catch (_) {}
    }
    try {
      await c.addGeoJsonSource(_src, {'type': 'FeatureCollection', 'features': features});
      await c.addCircleLayer(
        _src,
        _layer,
        CircleLayerProperties(
          circleRadius: 6,
          circleColor: hex(scheme.surface),
          circleStrokeColor: hex(scheme.primary),
          circleStrokeWidth: 3,
        ),
      );
      final at = widget.at;
      if (at != null) {
        await c.addGeoJsonSource(_meSrc, {
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'properties': <String, dynamic>{},
              'geometry': {
                'type': 'Point',
                'coordinates': [at.lng, at.lat],
              },
            },
          ],
        });
        await c.addCircleLayer(
          _meSrc,
          _meLayer,
          CircleLayerProperties(
            circleRadius: 7,
            circleColor: hex(scheme.tertiary),
            circleStrokeColor: '#ffffff',
            circleStrokeWidth: 2,
          ),
          enableInteraction: false,
        );
      }
    } catch (e) {
      debugPrint('Nearby map not drawn: $e');
    }
    await _showRider();
  }

  /// The rider and their nearest stops in view. The rider agreed to this
  /// with the position question, which says that the map loads the area
  /// around them.
  Future<void> _showRider() async {
    final c = _controller;
    final at = widget.at;
    if (c == null || at == null || !mounted) return;
    final view = nearbyView(at, widget.near);
    try {
      await c.moveCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(southwest: LatLng(view.sw.lat, view.sw.lng), northeast: LatLng(view.ne.lat, view.ne.lng)),
          left: 40,
          top: 40,
          right: 40,
          bottom: 40,
        ),
      );
    } catch (e) {
      debugPrint('Nearby map not moved: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    // Without the rider's position: the first area. With it: them, so the
    // map does not first load the whole area (rider-app#180).
    final at = widget.at;
    final centre = at ?? centreOf(widget.areas.first);
    return MapLibreMap(
      styleString: state.maps.styleFor(Theme.of(context).brightness, context.lang),
      initialCameraPosition: CameraPosition(target: LatLng(centre.lat, centre.lng), zoom: at == null ? 11 : 15),
      myLocationEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      attributionButtonPosition: AttributionButtonPosition.bottomRight,
      onMapCreated: (c) {
        _controller = c;
        c.onFeatureTapped.add(_onTap);
      },
      onStyleLoadedCallback: () => unawaited(_draw()),
    );
  }
}
