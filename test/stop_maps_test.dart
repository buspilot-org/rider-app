import 'dart:async';

import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/platform/stop_map_store.dart';
import 'package:buspilot_rider/src/state/stop_maps.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_stop_maps.dart';

void main() {
  final now = DateTime.utc(2027, 1, 10, 9);
  const light = 'https://example.org/light-ja.json', dark = 'https://example.org/dark-ja.json';
  const a = LngLat(135.0, 34.7), b = LngLat(137.2, 36.7);

  StopMaps keeper(FakeStopMapStore store) => StopMaps(store, clock: () => now);

  test('a followed stop is kept in both styles, on Wi-Fi', () async {
    final store = FakeStopMapStore();
    await keeper(store).sync({'s1': a}, [light, dark]);
    expect(store.downloads, ['s1@$light', 's1@$dark']);
    expect(store.kept.map((k) => k.at), [now, now]);
  });

  test('without Wi-Fi nothing is downloaded, but unfollowed stops still go', () async {
    final store = FakeStopMapStore(wifi: false);
    final old = store.add('gone', light, now);
    await keeper(store).sync({'s1': a}, [light]);
    expect(store.downloads, isEmpty);
    expect(store.deleted, [old.id]);
  });

  test('an area of a style no longer used (another language) goes', () async {
    final store = FakeStopMapStore();
    final en = store.add('s1', 'https://example.org/light-en.json', now);
    store.add('s1', light, now);
    await keeper(store).sync({'s1': a}, [light]);
    expect(store.deleted, [en.id]);
    expect(store.downloads, isEmpty);
  });

  test('a fresh area stays; an old or cut-off one is downloaded again', () async {
    final store = FakeStopMapStore();
    store.add('fresh', light, now.subtract(const Duration(days: 29)));
    store.add('old', light, now.subtract(StopMaps.maxAge));
    store.add('cut', light, null);
    await keeper(store).sync({'fresh': a, 'old': b, 'cut': a}, [light]);
    expect(store.downloads, ['old@$light', 'cut@$light']);
  });

  test('an area dated in the future (clock changed) is downloaded again', () async {
    final store = FakeStopMapStore();
    store.add('s1', light, now.add(const Duration(days: 3)));
    await keeper(store).sync({'s1': a}, [light]);
    expect(store.downloads, ['s1@$light']);
  });

  test('after a new download the earlier area of the stop goes, not the new one', () async {
    final store = FakeStopMapStore();
    // The stop moved: its earlier area is somewhere else.
    final moved = store.add('s1', light, null);
    final k = keeper(store);
    await k.sync({'s1': b}, [light]);
    expect(store.deleted, [moved.id]);
    store.deleted.clear();
    // The same area again: MapLibre replaces it and may give the new area
    // the old id.
    final same = store.kept.single;
    store.kept
      ..clear()
      ..add(same.copyAt(null));
    store.reuseId = same.id;
    await k.sync({'s1': b}, [light]);
    expect(store.deleted, isEmpty);
    expect(store.kept.single.id, same.id);
  });

  test('a failed download ends the round; the next sync goes on', () async {
    final store = FakeStopMapStore()..failing.add('s1');
    final k = keeper(store);
    await k.sync({'s1': a, 's2': b}, [light]);
    expect(store.downloads, ['s1@$light']);
    store.failing.clear();
    store.downloads.clear();
    await k.sync({'s1': a, 's2': b}, [light]);
    expect(store.downloads, ['s1@$light', 's2@$light']);
  });

  test('a sync asked for while one runs follows with the newest stops', () async {
    final store = FakeStopMapStore()..gate = Completer<void>();
    final k = keeper(store);
    final first = k.sync({'s1': a}, [light]);
    await Future<void>.delayed(Duration.zero);
    final second = k.sync({'s1': a, 's2': b}, [light]);
    final third = k.sync({'s2': b}, [light]);
    store.gate!.complete();
    await Future.wait([first, second, third]);
    expect(store.downloads, ['s1@$light', 's2@$light']);
    expect(store.kept.map((k) => k.stopId), ['s2']);
  });

  test('stop ends a running sync (delete my data)', () async {
    final store = FakeStopMapStore()..gate = Completer<void>();
    final k = keeper(store);
    final running = k.sync({'s1': a, 's2': b}, [light]);
    await Future<void>.delayed(Duration.zero);
    k.stop();
    store.gate!.complete();
    await running;
    expect(store.downloads, ['s1@$light']);
  });
}

extension on KeptStopMap {
  KeptStopMap copyAt(DateTime? at) => KeptStopMap(id: id, stopId: stopId, style: style, at: at);
}
