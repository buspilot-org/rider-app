import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The app version and the phone's system, for the settings screen and the
/// feedback email (rider-app#103). Nothing else: no IDs, no device model.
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

  /// Tests set other package info between tests.
  static void debugReset() => _loaded = null;

  static Future<AppInfo> _read() async {
    final info = await PackageInfo.fromPlatform();
    final build = info.buildNumber;
    final version = build.isEmpty ? info.version : '${info.version} ($build)';
    return AppInfo(version: version, system: await _system());
  }

  static Future<String> _system() async {
    if (Platform.isAndroid) {
      // Dart only knows the kernel here; MainActivity answers the Android
      // release ("15").
      try {
        final release = await _channel.invokeMethod<String>('osVersion');
        if (release != null && release.isNotEmpty) return 'Android $release';
      } catch (_) {}
      return 'Android';
    }
    if (Platform.isIOS) {
      // "Version 18.1 (Build 22B83)": the version number only.
      final m = RegExp(r'\d+(\.\d+)*').firstMatch(Platform.operatingSystemVersion);
      return m == null ? 'iOS' : 'iOS ${m[0]}';
    }
    return Platform.operatingSystem;
  }
}
