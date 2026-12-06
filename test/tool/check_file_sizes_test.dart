// The file-size rule of tool/check_file_sizes.dart (rider-app#131).
import 'package:flutter_test/flutter_test.dart';

import '../../tool/check_file_sizes.dart';

void main() {
  test('counts lines as wc -l does, plus a last line without a break', () {
    expect(lineCount(''), 0);
    expect(lineCount('a\n'), 1);
    expect(lineCount('a\nb'), 2);
    expect(lineCount('a\nb\n'), 2);
  });

  test('a file over the limit may shrink or stay, but not grow', () {
    expect(verdict('lib/a.dart', 600, 600), isNull);
    expect(verdict('lib/a.dart', 590, 600), isNull);
    final grew = verdict('lib/a.dart', 601, 600)!;
    expect(grew.fails, isTrue);
    expect(grew.message, contains('grew from 600 to 601'));
  });

  test('crossing the limit, or a new file over it, only warns', () {
    expect(verdict('lib/a.dart', 500, 400), isNull);
    expect(verdict('lib/a.dart', 501, 500)!.fails, isFalse);
    final created = verdict('lib/b.dart', 700, null)!;
    expect(created.fails, isFalse);
    expect(created.message, contains('a new file'));
  });
}
