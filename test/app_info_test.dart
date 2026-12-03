// The phone's OS and version for the feedback email (rider-app#103).
import 'package:buspilot_rider/src/platform/app_info.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('org.buspilot.rider/system');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  test('Android: the release from MainActivity', () async {
    messenger.setMockMethodCallHandler(_channel, (call) async => call.method == 'osVersion' ? '15' : null);
    expect(await AppInfo.readSystem(), 'Android 15');
  });

  test('Android: just "Android" when MainActivity does not answer', () async {
    messenger.setMockMethodCallHandler(_channel, (call) async => throw MissingPluginException());
    expect(await AppInfo.readSystem(), 'Android');
  });

  test('Android: just "Android" with no handler at all', () async {
    expect(await AppInfo.readSystem(), 'Android');
  });

  test('iOS: the version number only', () {
    expect(AppInfo.iosSystem('Version 18.1 (Build 22B83)'), 'iOS 18.1');
    expect(AppInfo.iosSystem('unknown'), 'iOS');
  });
}
