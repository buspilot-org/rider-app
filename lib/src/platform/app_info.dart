import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The app version and the phone's OS and version, for the settings screen
/// and the feedback email (rider-app#103). Nothing else: no IDs, no device
/// model.
class AppInfo {
  const AppInfo({required this.version, required this.system});

  /// For example "1.0.0 (10)".
  final String version;

  /// For example "Android 15" or "iOS 18.1".
  final String system;

  static const _channel = MethodChannel('org.buspilot.rider/system');

  static Future<AppInfo>? _loaded;

  /// Read once per app start (neither changes while the app runs).
  static Future<AppInfo> load() => _loaded ??= _read();

  /// This build's number (versionCode / CFBundleVersion, the `+N` in
  /// pubspec.yaml); null when the platform gives none.
  static Future<int?> buildNumber() async => int.tryParse((await PackageInfo.fromPlatform()).buildNumber);

  /// Tests set other package info between tests.
  static void debugReset() => _loaded = null;

  static Future<AppInfo> _read() async {
    final info = await PackageInfo.fromPlatform();
    final build = info.buildNumber;
    final version = build.isEmpty ? info.version : '${info.version} ($build)';
    return AppInfo(version: version, system: await readSystem());
  }

  /// The OS and its version. [defaultTargetPlatform] rather than dart:io's
  /// Platform, so tests can choose the platform (#103).
  @visibleForTesting
  static Future<String> readSystem() async {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        // Dart only knows the kernel here; MainActivity answers the Android
        // release ("15").
        try {
          final release = await _channel.invokeMethod<String>('osVersion');
          if (release != null && release.isNotEmpty) return 'Android $release';
        } catch (_) {}
        return 'Android';
      case TargetPlatform.iOS:
        return iosSystem(Platform.operatingSystemVersion);
      default:
        return defaultTargetPlatform.name;
    }
  }

  /// "Version 18.1 (Build 22B83)" → "iOS 18.1": the version number only.
  @visibleForTesting
  static String iosSystem(String operatingSystemVersion) {
    final m = RegExp(r'\d+(\.\d+)*').firstMatch(operatingSystemVersion);
    return m == null ? 'iOS' : 'iOS ${m[0]}';
  }
}
