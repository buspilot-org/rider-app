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

  test('a file over the guide that grows gets a note; shrinking or staying does not', () {
    expect(verdict('lib/a.dart', 600, 600), isNull);
    expect(verdict('lib/a.dart', 590, 600), isNull);
    final grew = verdict('lib/a.dart', 601, 600)!;
    expect(grew.grew, isTrue);
    expect(grew.message, contains('grew from 600 to 601'));
  });

  test('crossing the guide, or a new file over it, gets a note', () {
    expect(verdict('lib/a.dart', 500, 400), isNull);
    expect(verdict('lib/a.dart', 501, 500)!.grew, isFalse);
    final created = verdict('lib/b.dart', 700, null)!;
    expect(created.grew, isFalse);
    expect(created.message, contains('a new file'));
  });

  test('a file that drops under the guide gets no note', () {
    expect(verdict('lib/a.dart', 450, 600), isNull);
  });

  test('generated files and translations are left out', () {
    expect(checked('lib/src/app.dart'), isTrue);
    expect(checked('lib/src/app.g.dart'), isFalse);
    expect(checked('lib/src/app.freezed.dart'), isFalse);
    expect(checked('lib/src/l10n/app_localizations.dart'), isFalse);
    expect(checked('test/app_test.dart'), isFalse);
    expect(checked('lib/README.md'), isFalse);
  });

  test('a moved file is compared with its old path', () {
    const z = 'M\x00lib/a.dart\x00R087\x00lib/old.dart\x00lib/new.dart\x00'
        'C100\x00lib/x.dart\x00lib/y.dart\x00A\x00lib/b.dart\x00';
    expect(renames(z), {'lib/new.dart': 'lib/old.dart'});
    expect(renames(''), isEmpty);
  });
}
