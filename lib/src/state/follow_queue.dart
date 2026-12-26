import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/api.dart';
import '../data/models.dart';

/// The rider's changes to their follows, applied on the phone first and
/// sent when there is signal (rider-app#174).
///
/// Each change is safe to send again: a new follow carries an id made here,
/// so an answer lost on a weak link does not make a second follow
/// (server#358). They go in order, one at a time. What waits is kept on the
/// phone until it is sent; [overlay] lays it over what the server says.
class FollowQueue {
  FollowQueue({
    required this.api,
    required this.read,
    required this.write,
    required this.onSent,
    required this.onRefused,
    required this.onChanged,
    required this.onMoved,
  }) {
    _load();
  }

  final BuspilotApi api;

  /// The kept list on the phone.
  final String? Function() read;
  final Future<void> Function(String? value) write;

  /// Everything that waited was sent: read the server again.
  final void Function() onSent;

  /// The server refused a change (to this follow, when it is one) after the
  /// screen was left.
  final void Function(Object error, Subscription? follow) onRefused;
  final void Function() onChanged;

  /// [moved] made a change that has to be sent.
  final void Function() onMoved;

  /// After as many failures that are neither a missing network nor a
  /// refusal, a change is given up: it must not hold up the others for ever.
  /// At one try per poll that is about half an hour with the app open.
  static const maxFailures = 60;

  List<_Change> _changes = [];
  Future<void>? _sending;
  int _generation = 0;
  int _number = 0;

  /// The changes made from now on, for [waitingSince].
  int get mark => _number;

  /// Whether a change made after [mark] is not sent yet.
  bool waitingSince(int mark) => _changes.any((c) => !c.sent && c.number >= mark);

  /// The sending now under way, or null.
  Future<void>? get sending => _sending;

  bool get hasWaiting => _changes.any((c) => !c.sent);

  /// Whether follow [id] has a change that is not sent yet, and whether it
  /// is a new follow (no alerts until then; one that takes the place of
  /// another still has the alerts of that one).
  ({bool waiting, bool isNew}) stateOf(String? id) {
    final own = _changes.where((c) => c.id == id && !c.sent);
    return (waiting: own.isNotEmpty, isNew: own.any((c) => c.kind == _Kind.create && c.replaces == null));
  }

  /// A new follow [s] with the id [Subscription.id]; [replaces]: the follow
  /// it takes the place of. [ends]: follows that this one makes needless;
  /// they go once it is saved, never when it is refused.
  Future<void> create(Subscription s, {String? replaces, List<String> ends = const []}) =>
      _add(_Change(_Kind.create, s.id!, follow: s, replaces: replaces, ends: ends));

  /// Other days, alert or pause of a follow; [ends] as in [create].
  Future<void> settings(Subscription s, {List<String> ends = const []}) {
    // Only the last word counts.
    final all = [...ends];
    _changes.removeWhere((c) {
      if (c.kind != _Kind.settings || c.id != s.id || !c.idle) return false;
      all.addAll(c.ends);
      return true;
    });
    return _add(_Change(_Kind.settings, s.id!, follow: s, ends: all));
  }

  Future<void> remove(String id) {
    final others = <String>[];
    var unknown = true;
    _changes.removeWhere((c) {
      if (c.id != id || !c.idle || c.kind == _Kind.notice) return false;
      others.addAll([?c.replaces, ...c.ends]);
      if (c.kind == _Kind.create) {
        // Never sent: the server does not know it.
        unknown = c.tries > 0;
      }
      return true;
    });
    if (!unknown) {
      _changes.add(_hidden(id));
      _added();
    }
    return Future.wait([
      for (final other in others) _add(_Change(_Kind.remove, other)),
      if (unknown) _add(_Change(_Kind.remove, id)),
    ]);
  }

  /// Follow [id] is not on the server: only the app's own catalog has it,
  /// until the next load.
  _Change _hidden(String id) => _Change(_Kind.remove, id)..sent = true;

  /// The note that a follow ended was closed.
  Future<void> closeNotice(String id) => _add(_Change(_Kind.notice, id));

  /// The rider left [operatorId]: its waiting follows are void.
  void forgetOperator(String operatorId) {
    _changes.removeWhere((c) => c.idle && c.follow?.operatorId == operatorId);
    _keep();
  }

  /// "Delete my data".
  void clear() {
    _generation++;
    _changes = [];
    _joinedOwn.clear();
    _stopped.clear();
    _sending = null;
  }

  /// Sends what waits. Never fails: a refused change ends the future its
  /// caller got with the error, or calls [onRefused] once nobody waits.
  Future<void> send() {
    if (_sending case final running?) return running;
    late final Future<void> run;
    run = _sendAll().whenComplete(() {
      // Not the one after [clear].
      if (identical(_sending, run)) _sending = null;
    });
    return _sending = run;
  }

  Future<void> _sendAll() async {
    final generation = _generation;
    var any = false;
    while (true) {
      final next = _changes.where((c) => !c.sent).firstOrNull;
      if (next == null) break;
      next.busy = true;
      Object? refused;
      try {
        await _call(next);
        if (generation != _generation) return;
        next.sent = any = true;
        for (final id in next.ends) {
          _changes.add(_Change(_Kind.remove, id));
        }
      } on OfflineException {
        next.tries++;
        break;
      } catch (e) {
        if (generation != _generation) return;
        debugPrint('Follow change not saved: $e');
        next
          ..tries += 1
          ..failures += 1;
        if (api.isPassing(e) && next.failures < maxFailures) break;
        refused = e;
      } finally {
        next.busy = false;
        if (generation == _generation) _keep();
      }
      if (refused != null) {
        any = true;
        _changes.remove(next);
        if (next.kind == _Kind.create) _changes.add(_hidden(next.id));
        _keep();
        if (next.waiter case final w? when !w.isCompleted) {
          w.completeError(refused);
        } else {
          onRefused(refused, next.follow);
        }
      } else if (next.waiter case final w? when !w.isCompleted) {
        w.complete();
      }
    }
    if (generation != _generation) return;
    // No signal: the screens go on, the rest is sent later.
    leave();
    if (!any) return;
    onSent();
    onChanged();
  }

  /// Nobody waits for an answer any more: a refusal goes to [onRefused].
  void leave() {
    for (final c in _changes) {
      if (c.waiter case final w? when !w.isCompleted) w.complete();
    }
  }

  Future<void> _call(_Change c) async {
    switch (c.kind) {
      case _Kind.create:
        await api.createSubscription(c.follow!, replaces: c.replaces);
      case _Kind.settings:
        await api.saveSubscription(c.follow!);
      case _Kind.remove:
        await api.deleteSubscription(c.id);
      case _Kind.notice:
        await api.dismissFollowNotice(c.id);
    }
  }

  Future<void> _add(_Change c) {
    c.number = _number++;
    _changes.add(c);
    c.waiter = Completer<void>();
    // Nobody may be listening any more when it is refused.
    unawaited(c.waiter!.future.catchError((_) {}));
    _added();
    return c.waiter!.future;
  }

  void _added() {
    _keep();
    onChanged();
  }

  // ------------------------------------------------------------------
  // Over what the server says
  // ------------------------------------------------------------------

  /// What is sent by now: a load that starts now has it.
  Set<Object> get sentNow => {
    for (final c in _changes)
      if (c.sent) c,
  };

  /// Whether a follow that moved went on as one the rider had there already,
  /// by its old id; told when its notice first comes.
  final _joinedOwn = <String, bool>{};

  /// Moved follows the rider stopped or replaced, by their old id.
  final _stopped = <String>{};

  /// What the server has now ([server]: a catalog): a follow the rider
  /// changed may have moved to the new timetable first (server#487), under
  /// another id. The change goes to the follow that goes on. Not to one that
  /// was the rider's own before ([known]: the follows on the phone until
  /// now), and stopping one bus does not stop the alert that goes on for
  /// another one too.
  void moved(Json server, {required Set<String> known}) {
    final to = <String, String>{
      for (final n in (server['follow_notices'] as List? ?? const []).whereType<Map>())
        if (n['kind'] == 'moved')
          if ((n['subscription_id'], n['new_subscription_id']) case (final String from, final String to)) from: to,
    };
    for (final MapEntry(key: from, value: next) in to.entries) {
      // One that another follow moved to before is not the rider's own.
      _joinedOwn[from] ??=
          known.contains(next) && !to.entries.any((e) => e.value == next && _joinedOwn[e.key] == false);
    }
    if (to.isEmpty || _changes.isEmpty) return;

    // What follow [id] goes on as; it may have moved more than once.
    ({String id, bool own}) goesOnAs(String id) {
      var (at, own) = (id, false);
      for (var i = 0; i < to.length; i++) {
        final next = to[at];
        if (next == null) break;
        own = own || _joinedOwn[at]!;
        at = next;
      }
      return (id: at, own: own);
    }

    // The follow to stop when the rider stops [old]; null: it stays.
    String? toStop(String old) {
      final (:id, :own) = goesOnAs(old);
      final shared = to.keys.any((o) => o != old && !_stopped.contains(o) && !to.containsValue(o) && goesOnAs(o).id == id);
      return own || shared ? null : id;
    }

    for (final c in _changes) {
      if (c.kind == _Kind.remove && to.containsKey(c.id)) _stopped.add(c.id);
      if (c.replaces case final old? when to.containsKey(old)) _stopped.add(old);
    }
    final next = <_Change>[];
    var again = false;
    for (final c in _changes) {
      // On its way: with the load after it.
      if (c.busy || c.kind == _Kind.notice) {
        next.add(c);
        continue;
      }
      if (c.kind != _Kind.create && to.containsKey(c.id)) {
        final target = goesOnAs(c.id);
        final id = c.kind == _Kind.remove ? toStop(c.id) : (target.own ? null : target.id);
        if (id != null) {
          again = true;
          next.add(_Change(c.kind, id, follow: c.follow?.copyWith(id: id), ends: c.ends)..number = c.number);
        }
        if (c.waiter case final w? when !w.isCompleted) w.complete();
        continue;
      }
      next.add(c);
      // Took the place of a follow that is another one now.
      if (c.replaces case final old? when to.containsKey(old)) {
        c.replaces = null;
        final id = toStop(old);
        if (id == null || id == c.id) continue;
        if (c.sent) {
          again = true;
          next.add(_Change(_Kind.remove, id));
        } else if (c.tries > 0) {
          // It may be there already, and then what it replaces is not read
          // again: ended once it is saved.
          c.ends = [...c.ends, id];
        } else {
          c.replaces = id;
        }
      }
    }
    _changes = next;
    _keep();
    if (again) onMoved();
  }

  /// A load that started after [sent] was sent is here.
  void loaded(Set<Object> sent) => _changes.removeWhere(sent.contains);

  bool get isEmpty => _changes.isEmpty;

  /// [json] (a catalog, as the server or the app has it) with the changes
  /// that it may not have yet.
  Json overlay(Json json) {
    if (_changes.isEmpty) return json;
    final follows = [for (final s in (json['subscriptions'] as List? ?? const [])) (s as Map).cast<String, dynamic>()];
    final notices = [...(json['follow_notices'] as List? ?? const [])];
    for (final c in _changes) {
      if (c.ends.isNotEmpty) follows.removeWhere((s) => c.ends.contains(s['id']));
      final at = follows.indexWhere((s) => s['id'] == c.id);
      switch (c.kind) {
        case _Kind.create:
          if (c.replaces != null) follows.removeWhere((s) => s['id'] == c.replaces);
          if (!follows.any((s) => s['id'] == c.id)) follows.add(followRow(c.follow!));
        case _Kind.settings:
          if (at >= 0) follows[at] = {...follows[at], ...c.follow!.settingsJson()};
        case _Kind.remove:
          follows.removeWhere((s) => s['id'] == c.id);
        case _Kind.notice:
          notices.removeWhere((n) => (n as Map)['id'] == c.id);
      }
    }
    return {...json, 'subscriptions': follows, 'follow_notices': notices};
  }

  // ------------------------------------------------------------------
  // On the phone
  // ------------------------------------------------------------------

  void _keep() {
    final waiting = [
      for (final c in _changes)
        if (!c.sent) c.toJson(),
    ];
    unawaited(write(waiting.isEmpty ? null : jsonEncode(waiting)));
  }

  void _load() {
    final kept = read();
    if (kept == null) return;
    try {
      _changes = [for (final c in jsonDecode(kept) as List) _Change.fromJson((c as Map).cast<String, dynamic>())];
    } catch (e) {
      debugPrint('Waiting follow changes not read: $e');
    }
  }
}

/// The ids of the follows in a catalog.
Set<String> followIds(Json json) => {
  for (final s in (json['subscriptions'] as List? ?? const []).whereType<Map>())
    if (s['id'] case final String id) id,
};

/// Follow [s] as the server returns it, an imported stop by its refs.
Json followRow(Subscription s) => {
  ...s.toJson(),
  if (s.stopId != null && isImportedId(s.stopId!)) ...{
    'feed_key': s.operatorId,
    'stop_ref': s.stopId,
    'trip_ref': s.tripId,
    'subscription_route': [
      for (final r in s.routeIds) {'route_id': r, 'route_ref': r},
    ],
  },
};

enum _Kind { create, settings, remove, notice }

class _Change {
  _Change(this.kind, this.id, {this.follow, this.replaces, this.ends = const [], this.tries = 0, this.failures = 0});

  factory _Change.fromJson(Json json) => _Change(
    _Kind.values.byName(json['kind'] as String),
    json['id'] as String,
    follow: json['follow'] is Map ? Subscription.fromJson((json['follow'] as Map).cast<String, dynamic>()) : null,
    replaces: json['replaces'] as String?,
    ends: [...(json['ends'] as List? ?? const []).cast<String>()],
    tries: (json['tries'] as num?)?.toInt() ?? 0,
    failures: (json['failures'] as num?)?.toInt() ?? 0,
  );

  final _Kind kind;

  /// The follow's id (or the notice's).
  final String id;
  final Subscription? follow;
  String? replaces;

  /// Follows that go once this is saved.
  List<String> ends;

  /// How often sending was tried: the server may have it all the same.
  int tries;

  /// How often the server answered with an error.
  int failures;

  /// In the order the rider made them; -1: none of theirs.
  int number = -1;
  bool busy = false, sent = false;
  Completer<void>? waiter;

  bool get idle => !busy && !sent;

  Json toJson() => {
    'kind': kind.name,
    'id': id,
    'follow': ?follow?.toJson(),
    'replaces': ?replaces,
    if (ends.isNotEmpty) 'ends': ends,
    if (failures > 0) 'failures': failures,
    // On its way: it may arrive even if the app is closed now.
    'tries': busy ? tries + 1 : tries,
  };
}

/// A random id for a new follow (UUID version 4).
String newFollowId([Random? random]) {
  final r = random ?? Random.secure();
  final b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}
