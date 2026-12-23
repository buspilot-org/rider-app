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
  }) {
    _load();
  }

  final BuspilotApi api;

  /// The kept list on the phone.
  final String? Function() read;
  final Future<void> Function(String? value) write;

  /// Everything that waited was sent: read the server again.
  final void Function() onSent;

  /// The server refused a change after the screen was left.
  final void Function() onRefused;
  final void Function() onChanged;

  /// After as many failures that are not a missing network, a change is
  /// given up (as refused): it must not hold up the others for ever.
  static const maxTries = 10;

  List<_Change> _changes = [];
  Future<void>? _sending;
  int _generation = 0;

  /// The sending now under way, or null.
  Future<void>? get sending => _sending;

  bool get hasWaiting => _changes.any((c) => !c.sent);

  /// Whether follow [id] has a change that is not sent yet, and whether it
  /// is a new follow (no alerts until then).
  ({bool waiting, bool isNew}) stateOf(String? id) {
    final own = _changes.where((c) => c.id == id && !c.sent);
    return (waiting: own.isNotEmpty, isNew: own.any((c) => c.kind == _Kind.create));
  }

  /// A new follow [s] with the id [Subscription.id]; [replaces]: the follow
  /// it takes the place of.
  Future<void> create(Subscription s, {String? replaces}) =>
      _add(_Change(_Kind.create, s.id!, follow: s, replaces: replaces));

  /// Other days, alert or pause of a follow.
  Future<void> settings(Subscription s) {
    // Only the last word counts.
    _changes.removeWhere((c) => c.kind == _Kind.settings && c.id == s.id && c.idle);
    return _add(_Change(_Kind.settings, s.id!, follow: s));
  }

  Future<void> remove(String id) {
    String? replaced;
    var unknown = true;
    _changes.removeWhere((c) {
      if (c.id != id || !c.idle || c.kind == _Kind.notice) return false;
      if (c.kind == _Kind.create) {
        replaced = c.replaces;
        // Never sent: the server does not know it.
        unknown = c.tries > 0;
      }
      return true;
    });
    if (replaced != null) _changes.add(_Change(_Kind.remove, replaced!));
    if (!unknown) {
      _changes.add(_hidden(id));
      _added();
      return Future.value();
    }
    return _add(_Change(_Kind.remove, id));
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
  }

  /// Sends what waits. Never fails: a refused change ends the future its
  /// caller got with the error, or calls [onRefused] once nobody waits.
  Future<void> send() => _sending ??= _sendAll().whenComplete(() => _sending = null);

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
      } on OfflineException {
        next.tries++;
        break;
      } catch (e) {
        if (generation != _generation) return;
        debugPrint('Follow change not saved: $e');
        next.tries++;
        if (api.isPassing(e) && next.tries < maxTries) break;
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
          onRefused();
        }
      } else if (next.waiter case final w? when !w.isCompleted) {
        w.complete();
      }
    }
    // No signal: the screens go on, the rest is sent later.
    leave();
    if (any) onSent();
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
  Set<Object> get sentNow => {for (final c in _changes) if (c.sent) c};

  /// A load that started after [sent] was sent is here.
  void loaded(Set<Object> sent) => _changes.removeWhere(sent.contains);

  bool get isEmpty => _changes.isEmpty;

  /// [json] (a catalog, as the server or the app has it) with the changes
  /// that it may not have yet.
  Json overlay(Json json) {
    if (_changes.isEmpty) return json;
    final follows = [
      for (final s in (json['subscriptions'] as List? ?? const [])) (s as Map).cast<String, dynamic>(),
    ];
    final notices = [...(json['follow_notices'] as List? ?? const [])];
    for (final c in _changes) {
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
    final waiting = [for (final c in _changes) if (!c.sent) c.toJson()];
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
  _Change(this.kind, this.id, {this.follow, this.replaces, this.tries = 0});

  factory _Change.fromJson(Json json) => _Change(
    _Kind.values.byName(json['kind'] as String),
    json['id'] as String,
    follow: json['follow'] is Map ? Subscription.fromJson((json['follow'] as Map).cast<String, dynamic>()) : null,
    replaces: json['replaces'] as String?,
    tries: (json['tries'] as num?)?.toInt() ?? 0,
  );

  final _Kind kind;

  /// The follow's id (or the notice's).
  final String id;
  final Subscription? follow;
  final String? replaces;

  /// How often sending failed: the server may have it all the same.
  int tries;
  bool busy = false, sent = false;
  Completer<void>? waiter;

  bool get idle => !busy && !sent;

  Json toJson() => {
    'kind': kind.name,
    'id': id,
    'follow': ?follow?.toJson(),
    'replaces': ?replaces,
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
