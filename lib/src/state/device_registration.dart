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

  /// Keeps `device.last_seen_at` fresh: on every start and at most twice a
  /// day while the app is used ([force]: now, e.g. a new [language]).
  Future<void> touch({required String platform, required String language, required DateTime now, bool force = false}) async {
    final last = store.deviceTouchedAt;
    if (!force && last != null && now.difference(last) < const Duration(hours: 12)) {
      return;
    }
    try {
      final hasToken = await api.touchDevice(platform: platform, language: language);
      await store.setDeviceTouchedAt(now);
      // The engine clears a token FCM rejected: register again. (On start
      // the app registers anyway once the catalog is loaded.)
      if (!hasToken && listening) unawaited(register());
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
    _tokenSub ??= push.tokenRefresh.listen((t) async {
      try {
        await api.setPushToken(t);
      } catch (e) {
        // Registered again on the next start.
        debugPrint('Push token not stored: $e');
      }
    });
    unawaited(register());
  }

  /// Registers with FCM and stores the current token.
  Future<void> register() async {
    final token = await push.token();
    if (token == null) return;
    try {
      await api.setPushToken(token);
    } catch (e) {
      // Registered again on the next start.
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
