import 'dart:async';
import 'dart:math' as math show max, min;

import 'package:material_ui/material_ui.dart';

import '../../area/area_nearby.dart';
import '../../area/area_search.dart';
import '../../data/ewkb.dart' show LngLat;
import '../../state/app_state.dart';
import '../page_width.dart';
import '../widgets.dart';
import 'find_search_screen.dart';
import 'find_widgets.dart';
import 'open_data_info.dart';
import 'stop_departures_screen.dart';
import 'stop_map.dart';

/// "Stops near you" (rider-app#68): the stops of the downloaded areas on a
/// map and, with the rider's position, the nearest ones in a list, with the
/// map showing the rider (rider-app#180). The position is read on a tap of
/// "use my position" (the system asks the first time), or when the screen
/// opens once location is allowed. It stays on the phone. Without it the
/// map works by picking a stop.
class NearbyScreen extends StatefulWidget {
  const NearbyScreen({super.key});

  @override
  State<NearbyScreen> createState() => _NearbyScreenState();
}

class _NearbyScreenState extends State<NearbyScreen> {
  LngLat? _at;

  /// How far off [_at] may be (metres), when known.
  double? _accuracy;

  /// No position came: location not allowed, or allowed but not found.
  _Missing? _missing;
  bool _asking = false;

  /// [_at] came because the rider tapped for it.
  bool _asked = false;

  /// The rider types in the map's search field.
  bool _searching = false;

  /// An approximate position (Android "approximate", iOS precise off) is
  /// not shown at street level, and the distances get a note.
  static const _approximate = 300.0;

  @override
  void initState() {
    super.initState();
    // Allowed before: no need to tap again. Nothing to sort without areas.
    final state = AppScope.read(context);
    final position = state.position;
    if (position.available && state.areas.areas.isNotEmpty) {
      unawaited(
        position.allowed().then((yes) {
          if (yes && mounted && _at == null && !_asking) unawaited(_usePosition());
        }),
      );
    }
  }

  Future<void> _usePosition({bool asked = false}) async {
    final position = AppScope.read(context).position;
    setState(() {
      _asking = true;
      _missing = null;
    });
    LngLat? at;
    var allowed = false;
    try {
      at = await position.current();
      if (at == null) allowed = await position.allowed();
    } catch (_) {
      at = null;
    }
    if (!mounted) return;
    // In another prefecture than before: its timetables too (rider-app#144).
    if (at != null) unawaited(AppScope.read(context).areas.chooseNear(at));
    setState(() {
      _asking = false;
      _at = at;
      _asked = asked;
      _accuracy = at == null ? null : position.lastAccuracy;
      _missing = at != null ? null : (allowed ? _Missing.notFound : _Missing.notAllowed);
    });
  }

  void _open(StopGroup stop) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => StopDeparturesScreen(stop: stop)));

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final state = AppScope.of(context);
    final areas = state.areas.areas;
    final at = _at;
    final near = at == null ? const <NearbyStop>[] : nearestStops(areas, at);
    final hasMap = state.maps.url.isNotEmpty && areas.isNotEmpty;
    // The field went with the map.
    if (!hasMap) _searching = false;
    return Scaffold(
      appBar: AppBar(title: Text(l.nearbyTitle)),
      body: Column(
        children: [
          // Beside the list, not in it: a finger moves the map, not the page.
          if (hasMap)
            Expanded(
              flex: at == null ? 3 : 2,
              child: StopMap(
                key: const ValueKey('nearby-map'),
                areas: areas,
                at: at,
                asked: _asked,
                // An approximate position: the area it may be in.
                minMetres: math.max(400, math.min(2 * (_accuracy ?? 0), 6000)),
                near: near,
                onStop: _open,
                onSearching: (on) => setState(() => _searching = on),
              ),
            ),
          // Out of the way while the rider types.
          if (!_searching) Expanded(flex: 2, child: _list(context, near, hasMap: hasMap)),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, List<NearbyStop> near, {required bool hasMap}) {
    final l = context.l10n;
    final lang = context.lang;
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final areas = state.areas.areas;
    final at = _at;
    return PageListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(l.findPrivacy, style: theme.textTheme.bodySmall),
        ),
        if (state.position.available && at == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: FilledButton.tonalIcon(
              key: const ValueKey('nearby-use-position'),
              onPressed: _asking ? null : () => _usePosition(asked: true),
              icon: const Icon(Icons.my_location),
              label: Text(l.nearbyUsePosition),
            ),
          ),
        if (_asking)
          Padding(
            key: const ValueKey('nearby-finding'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(l.nearbyFinding),
          )
        else if (_missing == _Missing.notAllowed)
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(l.nearbyNoPosition))
        else if (_missing == _Missing.notFound)
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(l.nearbyNoFix))
        else if (at == null && hasMap)
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(l.nearbyPickOnMap)),
        if (at != null && near.isNotEmpty && (_accuracy ?? 0) > _approximate)
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(l.nearbyApproximate)),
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
        // On the map there is a field for it.
        if (!hasMap)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: OutlinedButton.icon(
              key: const ValueKey('nearby-search'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FindSearchScreen())),
              icon: const Icon(Icons.search),
              label: Text(l.findField),
            ),
          ),
        if (areas.isNotEmpty) OpenDataInfo(entries: [for (final a in areas) ...openDataEntries(a, a.operators)]),
      ],
    );
  }
}

/// Why "Stops near you" has no position.
enum _Missing { notAllowed, notFound }
