import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

/// The Google Play install referrer: what the store link that installed the
/// app carried in `referrer=` (Android only; see MainActivity.kt). Read on
/// the phone through Play's Install Referrer API; nothing is sent anywhere.
abstract class InstallReferrer {
  /// The referrer, or null (not from Play, not supported, or not Android).
  Future<String?> read();
}

class NoInstallReferrer implements InstallReferrer {
  const NoInstallReferrer();

  @override
  Future<String?> read() async => null;
}

class PlayInstallReferrer implements InstallReferrer {
  const PlayInstallReferrer();

  static const _channel = MethodChannel('org.buspilot.rider/install_referrer');

  @override
  Future<String?> read() async {
    try {
      return await _channel.invokeMethod<String>('read').timeout(const Duration(seconds: 5));
    } catch (e) {
      // No Play Store, an old Play Store, or no answer in time: the rider
      // can still scan the code again.
      debugPrint('Install referrer not read: $e');
      return null;
    }
  }
}
