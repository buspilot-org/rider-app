// Which stop (place) each pole of an area belongs to, built once per area
// file: same-name stops far apart are different places (see [stopPlaces]).

import 'area_data.dart';
import 'area_search.dart';

final _cache = Expando<List<StopGroup>>('place index');

/// The place of every stop of [area], by stop index. Built once per parsed
/// area file (a new version is a new [AreaData]).
List<StopGroup> placeIndex(AreaData area) => _cache[area] ??= _build(area);

List<StopGroup> _build(AreaData area) {
  final out = List<StopGroup?>.filled(area.stops.length, null);
  for (final g in stopPlaces(area)) {
    for (final s in g.stopIndexes) {
      out[s] = g;
    }
  }
  return [
    for (final (i, g) in out.indexed) g ?? StopGroup(area: area, stopIndexes: [i]),
  ];
}

/// The stop (place) of the pole with row id [stopId] in [areas], or null
/// when no downloaded area has it.
StopGroup? placeOfStopId(List<AreaData> areas, String stopId) {
  for (final a in areas) {
    for (final (i, s) in a.stops.indexed) {
      if (s.id == stopId) return placeIndex(a)[i];
    }
  }
  return null;
}

/// The imported operator with row id [operatorId] in [areas], with its
/// publisher and licence, or null.
AreaOperator? areaOperator(List<AreaData> areas, String operatorId) {
  for (final a in areas) {
    for (final o in a.operators) {
      if (o.id == operatorId) return o;
    }
  }
  return null;
}
