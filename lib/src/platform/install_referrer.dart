import 'package:flutter/services.dart';

/// The Google Play install referrer: what the store link that installed the
/// app carried in `referrer=` (Android only; see MainActivity.kt). Read on
/// the phone through Play's Install Referrer API; nothing is sent anywhere.
abstract class InstallReferrer {
  /// The referrer, or null (not from Play, or not supported). Throws when
  /// Play did not answer, so the caller can ask again on the next start.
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
  Future<String?> read() =>
      // MainActivity answers null itself without a Play Store; a timeout or
      // a channel error reaches the caller.
      _channel.invokeMethod<String>('read').timeout(const Duration(seconds: 5));
}
