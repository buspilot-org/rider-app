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

  /// Asked places, by call.
  late List<List<String>> asked;
  setUp(() => asked = []);

  /// Syncs the followed stops of [places] (and [alsoFollowed], without a
  /// known place) in [styles].
  Future<void> sync(
    StopMaps k,
    Map<String, LngLat> places,
    List<String> styles, {
    Set<String> alsoFollowed = const {},
  }) => k.sync({...places.keys, ...alsoFollowed}, styles, (ids) async {
    asked.add(ids);
    return {for (final id in ids) id: ?places[id]};
  });

  test('a followed stop is kept in both styles, on Wi-Fi', () async {
    final store = FakeStopMapStore();
    await sync(keeper(store), {'s1': a}, [light, dark]);
    expect(store.downloads, ['s1@$light', 's1@$dark']);
    expect(store.kept.map((k) => k.at), [now, now]);
    expect(asked, [
      ['s1'],
    ]);
  });

  test('without Wi-Fi nothing is downloaded nor read, but unfollowed stops still go', () async {
    final store = FakeStopMapStore(wifi: false);
    final old = store.add('gone', light, now);
    await sync(keeper(store), {'s1': a}, [light]);
    expect(store.downloads, isEmpty);
    expect(store.deleted, [old.id]);
    expect(asked, isEmpty);
  });

  test('with every area fresh, no place is read', () async {
    final store = FakeStopMapStore();
    store.add('s1', light, now.subtract(const Duration(days: 1)));
    await sync(keeper(store), {'s1': a}, [light]);
    expect(asked, isEmpty);
    expect(store.downloads, isEmpty);
  });

  test('a followed stop whose place is not known keeps its area', () async {
    final store = FakeStopMapStore();
    final kept = store.add('s9', light, null);
    await sync(keeper(store), {'s1': a}, [light], alsoFollowed: {'s9'});
    expect(store.deleted, isEmpty);
    expect(store.downloads, ['s1@$light']);
    expect(store.kept, contains(kept));
  });

  test('an area of a style no longer used (another language) goes', () async {
    final store = FakeStopMapStore();
    final en = store.add('s1', 'https://example.org/light-en.json', now);
    store.add('s1', light, now);
    await sync(keeper(store), {'s1': a}, [light]);
    expect(store.deleted, [en.id]);
    expect(store.downloads, isEmpty);
  });

  test('a fresh area stays; an old or cut-off one is downloaded again', () async {
    final store = FakeStopMapStore();
    store.add('fresh', light, now.subtract(const Duration(days: 29)));
    store.add('old', light, now.subtract(StopMaps.maxAge));
    store.add('cut', light, null);
    await sync(keeper(store), {'fresh': a, 'old': b, 'cut': a}, [light]);
    expect(store.downloads, ['old@$light', 'cut@$light']);
  });

  group('the address of the tiles changed:', () {
    const before = 'https://tiles.example.org/1/{z}/{x}/{y}.mvt', after = 'https://tiles.example.org/2/{z}/{x}/{y}.mvt';

    test('the area is downloaded again, once, and the earlier one goes', () async {
      final store = FakeStopMapStore()..addresses[light] = after;
      final old = store.add('s1', light, now, tiles: before);
      final k = keeper(store);
      await sync(k, {'s1': a}, [light]);
      expect(store.downloads, ['s1@$light']);
      expect(store.deleted, [old.id]);
      expect(store.kept.single.tiles, after);
      await sync(k, {'s1': a}, [light]);
      expect(store.downloads, hasLength(1));
    });

    test('the earlier area stays without Wi-Fi and when the download fails', () async {
      final store = FakeStopMapStore(wifi: false)..addresses[light] = after;
      final old = store.add('s1', light, now, tiles: before);
      final k = keeper(store);
      await sync(k, {'s1': a}, [light]);
      expect(store.downloads, isEmpty);
      store
        ..wifi = true
        ..failing.add('s1');
      await sync(k, {'s1': a}, [light]);
      expect(store.downloads, hasLength(1));
      expect(store.deleted, isEmpty);
      expect(store.kept, [old]);
    });

    test('only in the style it changed for', () async {
      final store = FakeStopMapStore()..addresses.addAll({light: after, dark: before});
      store
        ..add('s1', light, now, tiles: before)
        ..add('s1', dark, now, tiles: before);
      await sync(keeper(store), {'s1': a}, [light, dark]);
      expect(store.downloads, ['s1@$light']);
    });

    test('an area of an older app, without an address, is downloaded again', () async {
      final store = FakeStopMapStore()..addresses[light] = after;
      store.add('s1', light, now);
      await sync(keeper(store), {'s1': a}, [light]);
      expect(store.downloads, ['s1@$light']);
    });

    test('when the current address is not known, the area stays', () async {
      final store = FakeStopMapStore();
      store.add('s1', light, now, tiles: before);
      await sync(keeper(store), {'s1': a}, [light]);
      expect(store.downloads, isEmpty);
    });
  });

  test('a new area never has the bounds of a kept one, which the plugin would delete first', () {
    final box = boundsAround(a);
    expect(unusedBounds(box, [boundsAround(b)]), box);
    final second = unusedBounds(box, [box]);
    expect(second, isNot(box));
    expect(second.northeast.latitude, closeTo(box.northeast.latitude, 2e-6));
    expect(unusedBounds(box, [box, second]), isNot(anyOf(box, second)));
    expect(unusedBounds(box, [second]), box);
  });

  test('an area dated in the future (clock changed) is downloaded again', () async {
    final store = FakeStopMapStore();
    store.add('s1', light, now.add(const Duration(days: 3)));
    await sync(keeper(store), {'s1': a}, [light]);
    expect(store.downloads, ['s1@$light']);
  });

  test('after a new download the earlier area of the stop goes, not the new one', () async {
    final store = FakeStopMapStore();
    // The stop moved: its earlier area is somewhere else.
    final moved = store.add('s1', light, null);
    final k = keeper(store);
    await sync(k, {'s1': b}, [light]);
    expect(store.deleted, [moved.id]);
    store.deleted.clear();
    // Should the store give the new area the old id, it stays.
    final same = store.kept.single;
    store.kept
      ..clear()
      ..add(KeptStopMap(id: same.id, stopId: same.stopId, style: same.style, at: null));
    store.reuseId = same.id;
    await sync(k, {'s1': b}, [light]);
    expect(store.deleted, isEmpty);
    expect(store.kept.single.id, same.id);
  });

  test('a failed area does not keep the others from downloading', () async {
    final store = FakeStopMapStore()..failing.add('s1');
    await sync(keeper(store), {'s1': a, 's2': b}, [light]);
    expect(store.downloads, ['s1@$light', 's2@$light']);
    expect(store.kept.map((k) => k.stopId), ['s2']);
  });

  test('when Wi-Fi goes between areas, the rest waits', () async {
    final store = FakeStopMapStore()..wifiFor = 1;
    await sync(keeper(store), {'s1': a, 's2': b}, [light]);
    expect(store.downloads, ['s1@$light']);
  });

  test('a sync asked for while one runs follows with the newest stops', () async {
    final store = FakeStopMapStore()..gate = Completer<void>();
    final k = keeper(store);
    final first = sync(k, {'s1': a}, [light]);
    await pumpEventQueue();
    final second = sync(k, {'s1': a, 's2': b}, [light]);
    final third = sync(k, {'s2': b}, [light]);
    store.gate!.complete();
    await Future.wait([first, second, third]);
    expect(store.downloads, ['s1@$light', 's2@$light']);
    expect(store.kept.map((k) => k.stopId), ['s2']);
  });

  test('stop ends a running sync and removes the area it just finished (delete my data)', () async {
    final store = FakeStopMapStore()..gate = Completer<void>();
    final k = keeper(store);
    final running = sync(k, {'s1': a, 's2': b}, [light]);
    await pumpEventQueue();
    k.stop();
    store.gate!.complete();
    await running;
    expect(store.downloads, ['s1@$light']);
    expect(store.kept, isEmpty);
  });

  test('the kept area is about 5 km across', () {
    // Near Osaka, 34.7° N: a degree of longitude is about 91.5 km.
    final box = boundsAround(a);
    expect((box.northeast.latitude - box.southwest.latitude) * 111.32, closeTo(5, 0.01));
    expect((box.northeast.longitude - box.southwest.longitude) * 91.5, closeTo(5, 0.05));
    expect((box.northeast.latitude + box.southwest.latitude) / 2, closeTo(a.lat, 1e-9));
  });
}
