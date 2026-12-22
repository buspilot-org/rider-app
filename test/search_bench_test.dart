// ignore_for_file: avoid_print

// Timing of stop search and ride planning over real area files. Skipped
// unless AREA_DIR names a folder of area files (`<area id>@<version>.json`,
// as the app stores them):
//
//   AREA_DIR=/path/to/areas flutter test test/search_bench_test.dart
//
// Numbers are from the test VM (JIT) on a laptop; a phone is several
// times slower.

import 'dart:convert';
import 'dart:io';

import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/area/area_search.dart';
import 'package:buspilot_rider/src/area/area_transfers.dart';
import 'package:buspilot_rider/src/area/area_trips.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;

void main() {
  final dir = Platform.environment['AREA_DIR'];
  test('stop search and planning timings', () {
    tzdata.initializeTimeZones();
    final files = Directory(dir!).listSync().whereType<File>().where((f) => f.path.contains('@')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final sw = Stopwatch()..start();
    final areas = <AreaData>[];
    for (final f in files) {
      final name = f.uri.pathSegments.last;
      final version = name.substring(name.indexOf('@') + 1, name.length - 5);
      areas.add(AreaData.fromJson((jsonDecode(f.readAsStringSync()) as Map).cast(), version: version));
    }
    final parse = sw.elapsedMilliseconds;
    final stops = areas.fold<int>(0, (n, a) => n + a.stops.length);
    final trips = areas.fold<int>(0, (n, a) => n + a.trips.length);
    print('areas ${areas.length}, stops $stops, trips $trips; parse ${parse}ms');

    sw.reset();
    final index = StopIndex(areas);
    print('index build ${sw.elapsedMilliseconds}ms');

    // What a rider types, one key at a time.
    for (final word in ['sannomiya', 'さんのみや', '三宮', 'toyama', '富山駅', 'eki', '駅']) {
      final times = <int>[];
      for (var i = 1; i <= word.length; i++) {
        final q = word.substring(0, i);
        sw.reset();
        index.search(q);
        times.add(sw.elapsedMicroseconds ~/ 1000);
      }
      print('search "$word" per key (ms): $times, total ${times.fold<int>(0, (a, b) => a + b)}');
    }

    final now = DateTime.utc(2026, 12, 22, 0); // 09:00 JST
    for (final (a, b) in [('富山駅', '高岡駅'), ('新宿駅西口', '渋谷駅')]) {
      final from = index.search(a).firstOrNull;
      final to = index.search(b).where((g) => from != null && g.area.id == from.area.id).firstOrNull;
      if (from == null || to == null) continue;
      sw.reset();
      final rides = directRides(from, to, now);
      final direct = sw.elapsedMilliseconds;
      sw.reset();
      final transfers = oneChangeRides(from, to, now);
      print(
        '$a → $b (${from.area.id}): direct ${rides.length} in ${direct}ms, '
        'one change ${transfers.length} in ${sw.elapsedMilliseconds}ms',
      );
    }
  }, skip: dir == null ? 'AREA_DIR not set' : false);
}
