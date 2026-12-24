import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The app's own folder for what must stay out of backups (rider-app#199:
/// timetables we may show but not hand out). Android: the support folder; the
/// app turns backups and transfers off for all its data (rider-app#161). iOS
/// backs that folder up but never the cache folder, so there it is the cache
/// folder, which the system may empty when space runs low: everything kept
/// here can be loaded again.
Future<Directory> folderOutOfBackups({
  bool? iOS,
  Future<Directory> Function() support = getApplicationSupportDirectory,
  Future<Directory> Function() cache = getApplicationCacheDirectory,
}) => (iOS ?? Platform.isIOS) ? cache() : support();
