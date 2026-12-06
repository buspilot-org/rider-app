import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/api.dart';
import '../l10n/app_localizations.dart';
import '../push/push_alert.dart';
import '../push/push_service.dart';
import 'local_store.dart';

/// Push: FCM token registration and the Android notification channels. Only
/// after the user opted in (the explanation before the permission prompt).
/// Part of `AppState` (rider-app#130).
class PushRegistration {
  PushRegistration({required this.push, required this.api, required this.store});

  final PushService push;
  final BuspilotApi api;
  final LocalStore store;

  StreamSubscription<String>? _tokenSub;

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
