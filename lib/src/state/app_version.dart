import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/api.dart';
import 'local_store.dart';

/// The server's minimum and newest build for this app and platform
/// (server#149): below the minimum, the update screen (rider-app#97); below
/// the newest, a notice on the home screen (rider-app#120). Part of
/// `AppState` (rider-app#130).
class AppVersion {
  AppVersion({
    required this.api,
    required this.store,
    required this.platform,
    required this.clock,
    required this.buildNumber,
    required this.onTooOld,
    required this.onChanged,
  });

  final BuspilotApi api;
  final LocalStore store;
  final String platform;
  final DateTime Function() clock;

  /// This build's number (the `+N` in pubspec.yaml). Null, or a null
  /// answer: no check.
  final Future<int?> Function()? buildNumber;

  /// The server's minimum is above this build's: [reason] for the log.
  final void Function(String reason) onTooOld;

  /// [updateAvailable] or [newerBuildInStore] changed, or the notice was
  /// closed.
  final void Function() onChanged;

  /// How long the start waits for the minimum build before it signs in.
  /// The read runs while the splash shows; when it is slower, the start
  /// goes on and a late answer still counts.
  static const wait = Duration(milliseconds: 1500);

  /// The app checks the minimum build again when it comes back to the
  /// foreground, at most this often.
  static const recheckEvery = Duration(hours: 6);

  /// After the rider closes the "new version" notice, it stays away this
  /// long, unless an even newer build comes out.
  static const noticePause = Duration(days: 3);

  /// The server's minimum build is above this build's.
  bool get tooOld => _tooOld;
  bool _tooOld = false;

  /// The server answered (with a row or without one): a sign-in after a
  /// failed read (offline at start, then Retry) reads again first.
  bool get answered => _answered;
  bool _answered = false;

  /// A read is running.
  bool get reading => _reading;
  bool _reading = false;

  /// The running or last read, for the start to wait on.
  Future<void>? get pending => _check;
  Future<void>? _check;
  DateTime? _checkedAt;

  /// This build and the newest one in the store, from the last answer of
  /// the server; null until one came.
  int? _build;
  int? _latestBuild;

  /// A newer version is in the store: the home screen offers it, unless
  /// the rider closed the notice for this build less than [noticePause]
  /// ago. Never on a failed first read; a failed later read keeps the last
  /// answer. Never with the update screen (below the minimum).
  bool get updateAvailable {
    if (!newerBuildInStore) return false;
    final latest = _latestBuild!;
    final closed = store.updateNoticeClosed;
    if (closed == null || latest > closed.build) return true;
    // Closed "in the future" (the phone's clock was ahead): over.
    final now = clock();
    return now.isBefore(closed.at) || now.difference(closed.at) >= noticePause;
  }

  /// A newer version is in the store, whether or not the rider closed the
  /// notice: a dot on "What's new" in settings and on the settings button
  /// (rider-app#121). Never with the update screen.
  bool get newerBuildInStore {
    final build = _build;
    final latest = _latestBuild;
    return build != null && latest != null && build < latest && !_tooOld;
  }

  /// The rider closed the "new version" notice (nothing to close before
  /// the first answer).
  Future<void> closeNotice() async {
    final latest = _latestBuild;
    if (latest == null) return;
    await store.setUpdateNoticeClosed(clock(), latest);
    onChanged();
  }

  /// Reads the server's minimum and newest build for this app and platform.
  /// A failed read (offline, server error, no row, no table) never blocks
  /// and shows nothing new.
  Future<void> check() {
    final readBuild = buildNumber;
    if (readBuild == null || _tooOld) return Future.value();
    _checkedAt = clock();
    _reading = true;
    return _check = () async {
      try {
        final build = await readBuild();
        if (build == null) return;
        final policy = await api.fetchVersionPolicy(platform: platform);
        _answered = true;
        final before = (updateAvailable, newerBuildInStore);
        _build = build;
        _latestBuild = policy?.latestBuild;
        final minBuild = policy?.minBuild;
        if (minBuild == null || build >= minBuild) {
          if ((updateAvailable, newerBuildInStore) != before) onChanged();
          return;
        }
        _tooOld = true;
        onTooOld('build $build is below the minimum $minBuild');
      } catch (e) {
        if (e is! OfflineException) debugPrint('Minimum build not read: $e');
      } finally {
        _reading = false;
      }
    }();
  }

  /// Back in the foreground: checks again, at most every [recheckEvery].
  void recheck() {
    final last = _checkedAt;
    if (last == null || clock().difference(last) < recheckEvery) return;
    unawaited(check());
  }
}
