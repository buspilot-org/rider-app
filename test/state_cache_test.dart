// The cache of the last catalog and trips (rider-app#142): its own file,
// written only when it changed and at most every few minutes, or when the
// app goes to the background.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:buspilot_rider/src/state/local_store.dart';
import 'package:buspilot_rider/src/state/state_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final t0 = DateTime.utc(2026, 12, 16, 3);
  Map<String, dynamic> catalog(int v) => {
    'routes': [
      {'id': 'r$v'},
    ],
    'catalog_loaded_at': '2026-12-16T03:00:00Z',
  };
  final trips = [
    {'id': 'ti-1', 'status': 'active'},
  ];

  late MemoryCacheFile file;

  Future<LocalStore> open() async => LocalStore.open(cacheFile: file);

  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    file = MemoryCacheFile();
  });

  test('the first state is written at once; the same content again is not written', () async {
    final store = await open();
    await store.writeCache(catalog(1), trips, t0);
    expect(file.writes, 1);
    // A refresh every 30 s with nothing new: nothing written.
    for (var i = 1; i <= 20; i++) {
      final at = t0.add(Duration(seconds: 30 * i));
      await store.writeCache(catalog(1), trips, at);
    }
    expect(file.writes, 1);
    await store.flushCache();
    expect(file.writes, 1, reason: 'fetched less than an hour after the written state');
  });

  test('a change is held until 5 minutes after the last write, or the app goes to the background', () async {
    final store = await open();
    await store.writeCache(catalog(1), trips, t0);
    await store.writeCache(catalog(2), trips, t0.add(const Duration(minutes: 1)));
    expect(file.writes, 1);
    expect(store.readCache()!.catalog, catalog(2), reason: 'the newest state, in memory');
    await store.writeCache(catalog(3), trips, t0.add(const Duration(minutes: 5)));
    expect(file.writes, 2);
    expect(jsonDecode(file.body!)['catalog'], catalog(3));

    await store.writeCache(catalog(4), trips, t0.add(const Duration(minutes: 6)));
    expect(file.writes, 2);
    await store.flushCache();
    expect(file.writes, 3);
    await store.flushCache();
    expect(file.writes, 3, reason: 'nothing new');
  });

  test('only a newer fetch time: written once an hour', () async {
    final store = await open();
    await store.writeCache(catalog(1), trips, t0);
    await store.writeCache(catalog(1), trips, t0.add(const Duration(minutes: 59)));
    expect(file.writes, 1);
    await store.writeCache(catalog(1), trips, t0.add(const Duration(minutes: 65)));
    expect(file.writes, 2);
    expect(jsonDecode(file.body!)['fetched_at'], '2026-12-16T04:05:00.000Z');
  });

  test('read back on the next start; the same state is not written again', () async {
    final store = await open();
    await store.writeCache(catalog(1), trips, t0);
    final again = await open();
    final cached = again.readCache()!;
    expect(cached.catalog, catalog(1));
    expect(cached.instances, trips);
    expect(cached.fetchedAt, t0);
    expect(again.hasCache, isTrue);
    await again.writeCache(catalog(1), trips, t0.add(const Duration(minutes: 1)));
    expect(file.writes, 1);
  });

  test('a cache in SharedPreferences from an older build moves to the file', () async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
      'cache.catalog': jsonEncode(catalog(1)),
      'cache.instances': jsonEncode(trips),
      'cache.fetched_at': t0.toIso8601String(),
    });
    final store = await open();
    expect(store.readCache()!.catalog, catalog(1));
    final prefs = await SharedPreferencesWithCache.create(cacheOptions: SharedPreferencesWithCacheOptions(allowList: LocalStore.keys));
    expect(prefs.getString('cache.catalog'), isNull);
    expect(prefs.getString('cache.instances'), isNull);
    // Written before the keys went.
    expect(file.writes, 1);
    expect(jsonDecode(file.body!)['catalog'], catalog(1));
    await store.flushCache();
    expect(file.writes, 1);
  });

  test('an old cache of another shape is dropped; the app still opens', () async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
      'cache.catalog': jsonEncode([1, 2]),
      'cache.instances': jsonEncode([1]),
      'cache.fetched_at': t0.toIso8601String(),
    });
    final store = await open();
    expect(store.hasCache, isFalse);
    final prefs = await SharedPreferencesWithCache.create(cacheOptions: SharedPreferencesWithCacheOptions(allowList: LocalStore.keys));
    expect(prefs.getString('cache.catalog'), isNull);
  });

  test('a state that arrives during a write is written after it; delete my data during a write leaves no file', () async {
    final slow = _SlowFile();
    final store = await LocalStore.open(cacheFile: slow);
    final first = store.writeCache(catalog(1), trips, t0);
    await Future<void>.delayed(Duration.zero);
    await store.writeCache(catalog(2), trips, t0.add(const Duration(minutes: 1)));
    await store.flushCache();
    slow.release();
    await first;
    expect(slow.writes, 2);
    expect(jsonDecode(slow.body!)['catalog'], catalog(2));

    slow.hold();
    final pending = store.writeCache(catalog(3), trips, t0.add(const Duration(minutes: 10)));
    await Future<void>.delayed(Duration.zero);
    final clearing = store.clear();
    slow.release();
    await pending;
    await clearing;
    expect(slow.body, isNull);
  });

  test('the file and a temporary file a crash left are both deleted', () async {
    final dir = await Directory.systemTemp.createTemp('state_cache_test');
    addTearDown(() => dir.delete(recursive: true));
    final f = FileCacheFile(() async => dir);
    await f.write('{"x":1}');
    expect(await f.read(), '{"x":1}');
    File('${dir.path}/state_cache.json.tmp').writeAsStringSync('left over');
    await f.delete();
    expect(dir.listSync(), isEmpty);
  });

  test('an unreadable file counts as no cache', () async {
    file.body = '{"catalog": ';
    final store = await open();
    expect(store.readCache(), isNull);
    expect(store.hasCache, isFalse);
  });

  test('delete my data: the file goes, and a pending state is not written back', () async {
    final store = await open();
    await store.writeCache(catalog(1), trips, t0);
    await store.writeCache(catalog(2), trips, t0.add(const Duration(minutes: 1)));
    await store.clear();
    expect(file.body, isNull);
    expect(store.readCache(), isNull);
    await store.flushCache();
    expect(file.body, isNull);
  });

  test('the content hash is stable', () {
    expect(StateCache.contentHash(''), 'cbf29ce484222325');
    expect(StateCache.contentHash('a'), 'af63dc4c8601ec8c');
  });
}

/// A cache file whose writes wait until [release].
class _SlowFile extends MemoryCacheFile {
  Completer<void>? _gate = Completer<void>();

  void hold() => _gate = Completer<void>();
  void release() => _gate?.complete();

  @override
  Future<void> write(String body) async {
    await _gate?.future;
    await super.write(body);
  }
}
