// Keeps Dart files from growing past 500 lines (rider-app#131).
//
// Large files tend to keep growing: every feature adds to the file that is
// already there. Compared with a base commit (the pull request's base branch
// in CI):
//
// * a file over the limit that grows fails the check;
// * a file that crosses the limit for the first time (or a new file over it)
//   only warns, so a change can still land with a note on how it will be
//   split;
// * files already over the limit may shrink or stay the same.
//
// Generated files (*.g.dart, *.freezed.dart, lib/src/l10n/) are left out.
//
//     dart run tool/check_file_sizes.dart origin/main
//
// Files git does not track yet (before `git add`) are left out locally.
// No packages needed. Prints GitHub annotations when GITHUB_ACTIONS is set.
import 'dart:io';

const limit = 500;

/// Whether the check looks at [path]: Dart files in lib/, not generated ones.
bool checked(String path) =>
    path.startsWith('lib/') &&
    path.endsWith('.dart') &&
    !path.endsWith('.g.dart') &&
    !path.endsWith('.freezed.dart') &&
    !path.startsWith('lib/src/l10n/');

/// Lines as `wc -l` counts them: line breaks, plus a last line without one.
int lineCount(String text) {
  if (text.isEmpty) return 0;
  final breaks = '\n'.allMatches(text).length;
  return text.endsWith('\n') ? breaks : breaks + 1;
}

/// The file's lines at [base], or null when it did not exist there.
int? baseLines(String base, String path) {
  final r = Process.runSync('git', ['show', '$base:$path']);
  return r.exitCode == 0 ? lineCount(r.stdout as String) : null;
}

/// Renamed files, new path to old path, from the output of
/// `git diff -z --name-status -M` (NUL separated). A file that moved is
/// compared with its old self, so a move does not make it "a new file".
Map<String, String> renames(String nameStatusZ) {
  final parts = nameStatusZ.split('\x00');
  final moved = <String, String>{};
  for (var i = 0; i < parts.length; i++) {
    final status = parts[i];
    if (status.isEmpty) continue;
    if (status.startsWith('R') || status.startsWith('C')) {
      if (i + 2 >= parts.length) break;
      if (status.startsWith('R')) moved[parts[i + 2]] = parts[i + 1];
      i += 2;
    } else {
      i += 1;
    }
  }
  return moved;
}

/// What the check says about one file: null when it is fine.
({bool fails, String message})? verdict(String path, int now, int? before) {
  if (now <= limit) return null;
  if (before != null && before > limit) {
    if (now <= before) return null;
    return (
      fails: true,
      message: '$path grew from $before to $now lines; it is over $limit lines, so it may only shrink. Move a part into its own file.',
    );
  }
  final was = before == null ? 'a new file' : '$before lines before';
  return (
    fails: false,
    message: '$path has $now lines ($was), over the limit of $limit. Please split it soon; once over, it may not grow.',
  );
}

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/check_file_sizes.dart <base commit>');
    exit(64);
  }
  final base = args.single;
  if (Process.runSync('git', ['rev-parse', '--verify', '--quiet', '$base^{commit}']).exitCode != 0) {
    stderr.writeln('check_file_sizes: base commit $base not found (fetch it first).');
    exit(2);
  }
  final ci = Platform.environment['GITHUB_ACTIONS'] == 'true';
  final files =
      (Process.runSync('git', ['-c', 'core.quotePath=false', 'ls-files', 'lib']).stdout as String).split('\n').where(checked).toList()..sort();
  final moved = renames(
    Process.runSync('git', ['diff', '-z', '--name-status', '-M', base, '--', 'lib']).stdout as String,
  );
  var failed = 0;
  for (final path in files) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final v = verdict(path, lineCount(file.readAsStringSync()), baseLines(base, moved[path] ?? path));
    if (v == null) continue;
    if (v.fails) failed++;
    if (ci) {
      stdout.writeln('::${v.fails ? 'error' : 'warning'} file=$path,title=File size::${v.message}');
    } else {
      stdout.writeln('${v.fails ? 'error' : 'warning'}: ${v.message}');
    }
  }
  if (failed > 0) {
    stdout.writeln('$failed file(s) over $limit lines grew. See "File size" under Contributing in the README.');
    exit(1);
  }
  stdout.writeln('File sizes: OK (limit $limit lines, compared with $base).');
}
