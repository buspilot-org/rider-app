import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/api.dart';
import '../l10n/app_localizations.dart';
import '../push/push_alert.dart';
import '../push/push_service.dart';
import 'local_store.dart';

/// This phone's device row: kept fresh (`last_seen_at`, language), and push
/// (FCM token registration, the Android notification channels) only after
/// the user opted in (the explanation before the permission prompt). Part
/// of `AppState` (rider-app#130).
class DeviceRegistration {
  DeviceRegistration({required this.push, required this.api, required this.store});

  final PushService push;
  final BuspilotApi api;
  final LocalStore store;

  StreamSubscription<String>? _tokenSub;

  /// Keeps `device.last_seen_at` fresh: at most twice a day while the app
  /// is used, the start included (rider-app#146). Sooner with [force] (the
  /// rider chose another language), or when the signed-in [user] or the
  /// [language] differ from the last update (a new session has no row
  /// yet; the phone's language changed).
  Future<void> touch({
    required String platform,
    required String language,
    required DateTime now,
    String? user,
    bool force = false,
  }) async {
    final last = store.deviceTouchedAt;
    final before = store.deviceTouched;
    final changed = (user != null && user != before.user) || language != before.language;
    if (!force && !changed && last != null && !now.isBefore(last) && now.difference(last) < const Duration(hours: 12)) {
      return;
    }
    try {
      final hasToken = await api.touchDevice(platform: platform, language: language);
      await store.setDeviceTouched(at: now, user: user ?? before.user, language: language);
      // No token on the row: the engine cleared one FCM rejected, or the
      // row is new. Register again, also the same token.
      if (!hasToken) {
        await store.setPushTokenSent(null);
        if (listening) unawaited(register());
      }
    } catch (e) {
      // Next time.
      if (e is! OfflineException) debugPrint('Device update failed: $e');
    }
  }

  /// Token updates are being sent to the server.
  bool get listening => _tokenSub != null;

  /// Android notification channels, named in [language]. Only once the user
  /// opted in to push: before that nothing is sent to this phone.
  Future<void> createChannels(String language) async {
    if (!push.available || !store.pushOptedIn) return;
    final l = lookupAppLocalizations(Locale(language));
    await push.createChannels({
      arrivalAlertsChannel: l.channelArrivalAlerts,
      tripChangesChannel: l.channelTripChanges,
      newsChannel: l.channelNews,
    });
  }

  /// Registers for push. Only after the user opted in, whatever the OS
  /// permission says: on Android 12 and older notifications are allowed by
  /// default.
  void listen() {
    if (!store.pushOptedIn) return;
    _tokenSub ??= push.tokenRefresh.listen((t) => unawaited(_send(t)));
    unawaited(register());
  }

  /// Registers with FCM and stores the current token, unless the server has
  /// it already (rider-app#146).
  Future<void> register() async {
    final token = await push.token();
    if (token == null) return;
    await _send(token);
  }

  /// The network is back after a failed start or refresh: what could not
  /// reach the server then is sent now, not only at the next start
  /// (rider-app#174). A start without network never got to [listen].
  void reconnected() {
    if (!listening) {
      listen();
    } else if (store.pushTokenSent == null || _unsent) {
      unawaited(register());
    }
  }

  /// A newer token than the server's did not reach it.
  bool _unsent = false;

  Future<void> _send(String token) async {
    if (token == store.pushTokenSent) return;
    _unsent = true;
    try {
      // Recorded only when the row took it: an update of a row not there
      // yet (no device update so far) changes nothing.
      if (await api.setPushToken(token)) {
        await store.setPushTokenSent(token);
        _unsent = false;
      }
    } catch (e) {
      // Registered again once the network is back, or on the next start.
      debugPrint('Push token not stored: $e');
    }
  }

  /// Stops sending token updates ("delete my data").
  Future<void> stop() async {
    final sub = _tokenSub;
    _tokenSub = null;
    await sub?.cancel();
  }

  void dispose() {
    _tokenSub?.cancel();
  }
}
