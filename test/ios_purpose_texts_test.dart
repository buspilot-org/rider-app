import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// iOS shows these texts when it asks for a permission, and Apple checks that
/// they exist when a build is uploaded.
void main() {
  final english = {
    for (final m in RegExp(r'<key>(NS\w+UsageDescription)</key>\s*<string>([^<]*)</string>')
        .allMatches(File('ios/Runner/Info.plist').readAsStringSync()))
      m[1]!: m[2]!,
  };
  final japanese = {
    for (final m in RegExp(r'"(NS\w+UsageDescription)" = "([^"]*)";')
        .allMatches(File('ios/Runner/ja.lproj/InfoPlist.strings').readAsStringSync()))
      m[1]!: m[2]!,
  };

  test('both location texts are present', () {
    // The second one is needed because of the libraries, see Info.plist.
    expect(
      english.keys,
      containsAll(['NSLocationWhenInUseUsageDescription', 'NSLocationAlwaysAndWhenInUseUsageDescription']),
    );
  });

  test('both location texts say the same', () {
    for (final texts in [english, japanese]) {
      expect(texts['NSLocationAlwaysAndWhenInUseUsageDescription'], texts['NSLocationWhenInUseUsageDescription']);
    }
  });

  test('every text is there in English and Japanese', () {
    expect(japanese.keys.toSet(), english.keys.toSet());
    expect([...english.values, ...japanese.values], everyElement(isNotEmpty));
  });
}
