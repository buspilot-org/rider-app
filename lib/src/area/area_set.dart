// One set of area files on the phone: a catalogue and the files of the areas
// the rider uses. [Areas] has three: the public one, the one for signed-in
// clients (rider-app#199: operators whose licence lets us show their timetables
// but not hand them out), and the one of the Office operators that are listed
// in search (server#113). They are fetched and stored apart.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../data/models.dart' show Json;
import 'area_data.dart';
import 'area_service.dart';

class AreaSet {
  AreaSet({
    required this.source,
    required this.cache,
    required DateTime Function() clock,
    required JsonDecoder decode,
    required AreaParser parse,
    required bool Function(AreaSet set, AreaInfo a) keeps,
    required bool Function(AreaSet set) looksEverywhere,
    required VoidCallback onChange,
  }) : _clock = clock, // ignore: prefer_initializing_formals
       _decode = decode, // ignore: prefer_initializing_formals
       _parse = parse, // ignore: prefer_initializing_formals
       _keeps = keeps, // ignore: prefer_initializing_formals
       _looksEverywhere = looksEverywhere, // ignore: prefer_initializing_formals
       _onChange = onChange; // ignore: prefer_initializing_formals

  final AreaSource source;
  final AreaCache cache;
  final DateTime Function() _clock;
  final JsonDecoder _decode;
  final AreaParser _parse;
  final bool Function(AreaSet set, AreaInfo a) _keeps;
  final bool Function(AreaSet set) _looksEverywhere;
  final VoidCallback _onChange;

  AreaCatalogue? catalogue;

  /// The version (ETag) of [catalogue], while the files on the phone are all
  /// of that version; else null.
  String? get etag => _etag;
  String? _etag;

  /// The files on the phone, by area id.
  final Map<String, AreaData> loaded = {};

  /// When the catalogue last answered (200 or 304).
  DateTime? checkedAt;

  /// The last check failed (offline, server, or an area did not arrive);
  /// the stored areas are used.
  bool checkFailed = false;
  bool syncing = false;

  /// The last check failed for want of a session ([AreaUnauthorized]).
  bool unauthorized = false;

  Future<void>? get running => _running;
  Future<void>? _running;

  /// The areas to keep changed while a sync ran.
  bool _keptChanged = false;
  void keptChanged() => _keptChanged = true;

  /// Bumped by [clear]: a sync still running from before must not write.
  int _generation = 0;

  /// The server asked to wait (`Retry-After`): no request before then, and
  /// one check after it, at most [_maxRetries] in a row (then the next
  /// ordinary check asks again).
  DateTime? _notBefore;
  Timer? _retry;
  int _retries = 0;
  static const _maxRetries = 4;
  static const _longestWait = Duration(hours: 1);

  /// Waiting for the server: a check comes by itself.
  bool get waiting => _retry != null;

  /// The last check failed because the server refused it (busy, or no
  /// session), not for want of a network.
  bool get refused => checkFailed && (unauthorized || _notBefore != null);

  AreaInfo? info(String id) => catalogue?.areas.where((a) => a.id == id).firstOrNull;

  /// The stored catalogue and the files [wanted] says to read.
  Future<void> loadStored(bool Function(AreaInfo a) wanted) async {
    final gen = _generation;
    AreaCatalogue? stored;
    String? etag;
    try {
      final c = await cache.readCatalogue();
      if (c != null) {
        stored = AreaCatalogue.fromJson(await _decode(c.body));
        etag = c.etag;
      }
    } catch (e) {
      // A damaged catalogue: ask the server in full.
      debugPrint('Stored area catalogue not read: $e');
    }
    if (gen != _generation) return;
    catalogue = stored;
    _etag = etag;
    for (final a in stored?.areas ?? const <AreaInfo>[]) {
      if (!wanted(a)) continue;
      try {
        final bytes = await cache.readFile(a.id, a.version);
        if (bytes != null) {
          final data = await _parse(bytes, a.version);
          if (gen != _generation) return;
          loaded[data.id] = data;
        }
      } catch (e) {
        // This one area is downloaded again; the others stay.
        debugPrint('Stored area ${a.id} not read: $e');
      }
    }
  }

  /// Checks the catalogue (at most every [Areas.minInterval] unless [force])
  /// and downloads areas whose version changed.
  Future<void> sync({bool force = false}) {
    final last = checkedAt;
    if (!force && last != null && _clock().difference(last) < Areas.minInterval) return Future.value();
    if (_running case final running?) return running; // it takes areas chosen meanwhile too
    if (_notBefore case final t? when _clock().isBefore(t)) {
      // Asked for ("try again") with no check on its way any more: one comes
      // when the time is over.
      if (force && _retry == null) {
        _retryIn(t.difference(_clock()));
        _onChange();
      }
      return Future.value();
    }
    return _running = _syncAll().whenComplete(() => _running = null);
  }

  Future<void> _syncAll() async {
    final gen = _generation;
    do {
      _keptChanged = false;
      await _sync();
      // Told to wait: the changed areas come with the next check.
    } while (_keptChanged && _notBefore == null && gen == _generation);
  }

  Future<void> _sync() async {
    final gen = _generation;
    _retry?.cancel();
    _retry = null;
    syncing = true;
    _onChange();
    var failed = false, gone = false;
    AreaBusy? busy;
    unauthorized = false;
    try {
      final stored = await cache.readCatalogue();
      // Unchanged (304): the stored one; areas it names that are kept but
      // not here yet are downloaded all the same.
      var answer = await source.fetchCatalogue(etag: catalogue == null ? null : stored?.etag);
      if (answer.body == null && stored == null) answer = await source.fetchCatalogue();
      final body = answer.body ?? stored!.body;
      final json = await _decode(body);
      final fresh = AreaCatalogue.fromJson(json);
      if (gen != _generation) return;
      catalogue = fresh;
      checkedAt = _clock();
      bool keeps(AreaInfo a) => _keeps(this, a);
      final wantedFirst = fresh.areas.where(keeps).toList();
      for (final a in [...wantedFirst, ...fresh.areas.where((a) => !wantedFirst.contains(a))]) {
        if (loaded[a.id]?.version == a.version || !(keeps(a) || _looksEverywhere(this))) continue;
        try {
          var bytes = await cache.readFile(a.id, a.version);
          final AreaData data;
          if (bytes == null) {
            bytes = await source.fetchAreaFile(a.url);
            // Parsed before it is stored: a broken download is never kept.
            data = await _parse(bytes, a.version);
            if (gen != _generation) return;
            await cache.writeFile(a.id, a.version, bytes);
          } else {
            data = await _parse(bytes, a.version);
          }
          if (gen != _generation) return await _clearedMeanwhile();
          loaded[data.id] = data;
          _onChange();
        } on AreaFileGone {
          // The catalogue was older than the files: ask again next time.
          failed = gone = true;
          checkedAt = null;
        } on AreaBusy catch (e) {
          // No more downloads now; what is here stays.
          busy = e;
          failed = true;
          break;
        } on AreaUnauthorized {
          failed = unauthorized = true;
          break;
        } catch (e) {
          // This area keeps its old version; the others go on.
          debugPrint('Area ${a.id} not updated: $e');
          failed = true;
        }
      }
      if (gen != _generation) return;
      final keep = {
        for (final a in fresh.areas)
          if (keeps(a)) a.id,
      };
      loaded.removeWhere((id, _) => !keep.contains(id));
      // The stored catalogue names the versions that are on the phone: after
      // an update cut off half-way it still starts offline with every area,
      // some of them older ones. Then without the ETag, so that the next
      // check gets the full answer again.
      final late = {
        for (final a in fresh.areas)
          if (loaded[a.id]?.version case final v? when v != a.version) a.id: v,
      };
      if (late.isNotEmpty) {
        final old = stored == null ? null : (await _decode(stored.body))['areas'] as List?;
        final Json mixed = {
          ...json,
          'areas': [
            for (final a in json['areas'] as List)
              old?.where((o) => (o as Map)['id'] == (a as Map)['id'] && o['version'] == late[a['id']]).firstOrNull ?? a,
          ],
        };
        if (gen != _generation) return;
        await cache.writeCatalogue(jsonEncode(mixed), null);
      } else if (answer.body != null || gone) {
        await cache.writeCatalogue(body, failed ? null : answer.etag);
      }
      if (gen != _generation) return await _clearedMeanwhile();
      await cache.prune({for (final a in loaded.values) '${a.id}@${a.version}'});
      checkFailed = failed;
      _etag = failed ? null : (answer.etag ?? stored?.etag);
    } on AreaBusy catch (e) {
      busy = e;
      if (gen == _generation) checkFailed = true;
    } on AreaUnauthorized {
      if (gen == _generation) checkFailed = unauthorized = true;
    } catch (e) {
      debugPrint('Areas not updated: $e');
      if (gen == _generation) checkFailed = true;
    } finally {
      if (gen == _generation) {
        if (busy != null) {
          _wait(busy.retryAfter);
        } else if (_pressing && checkFailed) {
          _wait(null);
        } else {
          _pressing = false;
          _retries = 0;
          _notBefore = null;
        }
        syncing = false;
        _onChange();
      }
    }
  }

  void _wait(Duration? retryAfter) {
    // At least 5, 10, 20, 40 seconds, whatever a server that stays busy says.
    final least = Duration(seconds: 5 << math.min(_retries, 3));
    final asked = retryAfter ?? const Duration(seconds: 30);
    final wait = asked < least ? least : (asked > _longestWait ? _longestWait : asked);
    _notBefore = _clock().add(wait);
    // The next ordinary check may ask as soon as the wait is over.
    checkedAt = null;
    if (_retries++ >= _maxRetries) {
      _retries = 0;
      return;
    }
    _retryIn(wait);
  }

  /// A failed check is tried again by itself until one succeeds.
  bool _pressing = false;

  /// After a failed check that matters: again by itself, a few times.
  void retrySoon() {
    _pressing = true;
    if (_retry == null) _wait(null);
  }

  void _retryIn(Duration wait) {
    _retry = Timer(wait, () {
      _retry = null;
      _notBefore = null;
      unawaited(sync(force: true));
    });
  }

  /// "Delete my data" ran while a file was being written: it goes too.
  Future<void> _clearedMeanwhile() async {
    if (loaded.isEmpty) await cache.clear();
  }

  void stop() {
    _retry?.cancel();
    _retry = null;
  }

  /// Forgets everything, on the phone too. A sync still running is dropped,
  /// not waited for.
  Future<void> clear() async {
    _generation++;
    stop();
    _notBefore = null;
    _retries = 0;
    _running = null;
    _keptChanged = false;
    _pressing = false;
    syncing = false;
    checkFailed = false;
    unauthorized = false;
    catalogue = null;
    _etag = null;
    checkedAt = null;
    loaded.clear();
    await cache.clear();
  }
}
