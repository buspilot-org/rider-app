import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/area/area_search.dart';
import 'package:buspilot_rider/src/area/area_transfers.dart';
import 'package:buspilot_rider/src/area/area_trips.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// 2026-11-23 (Monday) hh:mm in Toyama.
DateTime toyama(int h, int m, {int day = 23}) => DateTime.utc(2026, 11, day, h - 9, m);

/// East buses from 富山駅前 at 10:21, 10:30 and 11:30 every day.
AreaData _area({String version = 'v1'}) =>
    AreaData.fromJson(areaFile(eastStarts: const [37260, 37800, 41400]), version: version);

StopGroup _group(AreaData a, String ja) => StopGroup.named(a, ja);

void main() {
  setUpAll(initTimeZones);

  test('one change at a stop of the same name when no bus goes directly', () {
    final a = _area();
    final from = _group(a, '西町');
    final to = _group(a, '総合病院前');
    expect(directRides(from, to, toyama(10, 0)), isEmpty);

    final trips = oneChangeRides(from, to, toyama(10, 0));
    final first = trips.first;
    // West loop 10:05 from 西町, 10:19 at 富山駅前; the 10:21 east bus is too
    // soon to change (3 min), so the 10:30 one, at 10:40 at the hospital.
    expect(first.departure, toyama(10, 5));
    expect(first.first.toStop.name.ja, '富山駅前');
    expect(first.first.arrival, toyama(10, 19));
    expect(first.second.departure, toyama(10, 30));
    expect(first.arrival, toyama(10, 40));
    expect(first.wait, const Duration(minutes: 11));
    expect(first.duration, const Duration(minutes: 35));
    // The west loop ends at the pole the east route starts from.
    expect(first.otherPole, isFalse);

    // The 10:35 west bus would also reach the 11:30 east bus, but the 11:05
    // one does too and leaves later: only that one is offered.
    final today = [for (final t in trips) if (t.first.run.serviceDate == DateTime.utc(2026, 11, 23)) t.departure];
    expect(today, [toyama(10, 5), toyama(11, 5)]);
    // Tomorrow's first ones follow, soonest first.
    expect(trips[2].departure, toyama(10, 5, day: 24));
    expect([for (final t in trips) t.departure], orderedEquals([...trips.map((t) => t.departure)]..sort()));
  });

  test('no change offered between unrelated stops, at the same stop or across area versions', () {
    final a = _area();
    // Nothing leaves 総合病院前 (the east route's end).
    expect(oneChangeRides(_group(a, '総合病院前'), _group(a, '西町'), toyama(8, 0)), isEmpty);
    expect(oneChangeRides(_group(a, '西町'), _group(a, '西町'), toyama(8, 0)), isEmpty);
    final b = _area(version: 'v2');
    expect(oneChangeRides(_group(a, '西町'), _group(b, '総合病院前'), toyama(10, 0)), isEmpty);
  });

  test('a stop of the same name in another town is not a change', () {
    final json = areaFile(eastStarts: const [37800]);
    // The east route starts from a 富山駅前 5 km away: same name, other place.
    final stops = (json['stops'] as List).cast<Map<String, dynamic>>();
    stops.add({...stops[1], 'id': 'stop-eki-far', 'ref': toyamaRef('stop-eki-far'), 'lat': 36.65});
    final east = (json['patterns'] as List)[1] as Map<String, dynamic>;
    east['stops'] = [stops.length - 1, 5, 6];
    final a = AreaData.fromJson(json, version: 'v1');
    expect(oneChangeRides(_group(a, '西町'), _group(a, '総合病院前'), toyama(10, 0)), isEmpty);
    // The same file with the pole back at the station: a change again.
    east['stops'] = [1, 5, 6];
    final b = AreaData.fromJson(json, version: 'v1');
    expect(oneChangeRides(_group(b, '西町'), _group(b, '総合病院前'), toyama(10, 0)), isNotEmpty);
  });

  test('no change when the next bus is more than 90 minutes later', () {
    // Only the weekday 09:00 east bus: nothing after a west bus.
    final a = AreaData.fromJson(areaFile(), version: 'v1');
    expect(oneChangeRides(_group(a, '西町'), _group(a, '総合病院前'), toyama(10, 0)), isEmpty);
  });
}
