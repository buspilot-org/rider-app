import 'package:flutter/foundation.dart';

import '../area/area_catalog.dart';
import '../data/api.dart';
import '../data/live_api.dart' show EngineUnavailable;
import '../data/models.dart';
import '../data/pattern_dates.dart';
import '../data/public_link.dart';
import '../data/route_editions.dart';
import '../platform/install_referrer.dart';
import 'app_state.dart';
import 'local_store.dart';

/// Public links (printed QR codes and the website's Play button): opening
/// them, and the link the app was installed from. Part of [AppState]
/// (rider-app#130).
class PublicLinks {
  PublicLinks(this.app, this.signingIn);

  final AppState app;

  /// Runs a server call that may sign in again ([AppState]'s handling of a
  /// build too old to sign in).
  final Future<T> Function<T>(Future<T> Function() call) signingIn;

  /// On the very first start only: the public link the app was installed
  /// from (the website's Play button carries it), read once.
  Future<Uri?> installLink() => readInstallLink(app.store, app.installReferrer);

  /// Opens a public link (a printed QR code): resolves the code, adds the
  /// public route (for a stop, every public route serving it) without an
  /// invite code, and says where to go. Throws [OfflineException] without
  /// network and other errors when the server did not answer usefully, so
  /// the caller can offer to try again.
  ///
  /// A readable link (server#71) is turned into its code first.
  Future<PublicOpenResult> open(AnyPublicLink any) async {
    final PublicLink link;
    switch (any) {
      case PublicLink():
        link = any;
      case ReadableLink():
        final found = await _readable(any);
        if (found.code == null) return _ended(found.operatorId);
        link = PublicLink(any.kind, found.code!);
    }
    final api = app.api;
    final resolved = await api.resolvePublicCode(link.code);
    final kind = link.kind == PublicLinkKind.stop ? 'stop' : 'route';
    // A route's code under /s/ is not found on the web page either.
    if (resolved == null || resolved.kind != kind) {
      return _endedLink(link, operatorId: resolved?.operatorId);
    }
    // An imported stop or route is shown from its area file (rider-app#127),
    // which may not be on the phone yet: kept from here until it is followed.
    final feed = isImportedId(resolved.operatorId) ? resolved.operatorId : null;
    try {
      return await _open(link, resolved);
    } finally {
      if (feed != null) app.areas.release(feed);
    }
  }

  /// The code of a readable link, or the operator to ask. Throws when the
  /// engine did not answer usefully: the link may well be fine.
  Future<({String? code, String? operatorId})> _readable(
    ReadableLink link,
  ) async {
    final engine = app.engine;
    if (engine == null) throw StateError('readable link: no engine address');
    try {
      return await engine.readableLink(
        stop: link.kind == PublicLinkKind.stop,
        name: link.name,
        slug: link.slug,
      );
    } on EngineUnavailable catch (e) {
      // No answer at all: probably no network.
      if (e.status == null &&
          (e.reason == 'timeout' || e.reason.startsWith('network'))) {
        throw OfflineException('readable link: ${e.reason}');
      }
      rethrow;
    }
  }

  Future<PublicOpenResult> _open(PublicLink link, PublicTarget resolved) async {
    final api = app.api;
    final routeIds = resolved.routeIds ?? await _routesFromAreas(resolved);
    final target = PublicTarget(
      kind: resolved.kind,
      id: resolved.id,
      operatorId: resolved.operatorId,
      routeIds: routeIds,
    );
    if (routeIds.isEmpty) return _endedLink(link, operatorId: target.operatorId);
    // An imported route is shown from its area file (rider-app#127): on a
    // first start it may still be on its way.
    bool here() => app.areas.refIndex.routes[routeIds.first] != null;
    if (isImportedId(target.operatorId) && !here()) {
      // Nothing is added yet when it did not arrive.
      await _fetchArea(target.operatorId, here);
    }
    PublicJoinStatus? problem;
    var changed = false;
    // A stop served by many public routes: the first few (the server allows
    // 30 additions an hour and 50 in all), enough to show the stop.
    for (final id in _oneEdition(routeIds).take(maxRoutesPerStopLink)) {
      // Seen already (joined operator, added before): nothing to add.
      if (app.catalog.route(id) != null) {
        if (await _joinEdition(id)) changed = true;
        continue;
      }
      final status = await signingIn(() => api.joinPublicRoute(id));
      switch (status) {
        case PublicJoinStatus.joined || PublicJoinStatus.alreadyJoined:
          changed = true;
        case PublicJoinStatus.notFound:
          break; // Made private just now; another route may still serve it.
        case PublicJoinStatus.limitReached || PublicJoinStatus.rateLimited || PublicJoinStatus.notChecked:
          problem ??= status;
      }
    }
    if (changed || _publicTarget(target) == null) await app.refresh();
    final opened = _publicTarget(target);
    if (opened != null) return opened;
    if (app.offline) throw const OfflineException('refresh after joining');
    return switch (problem) {
      PublicJoinStatus.limitReached => const PublicOpenResult(PublicOpenStatus.limitReached),
      PublicJoinStatus.rateLimited => const PublicOpenResult(PublicOpenStatus.rateLimited),
      PublicJoinStatus.notChecked => throw StateError('join_public_route: no answer'),
      _ when app.serverError => throw StateError('refresh after joining failed'),
      _ => _endedLink(link, operatorId: target.operatorId),
    };
  }

  /// Adds public route [routeId], found in search (server#113), as a printed
  /// QR code would: afterwards it is in the catalog. Throws like [open].
  Future<PublicOpenResult> add(String routeId) async {
    final opened = PublicOpenResult.opened(routeId: routeId);
    if (app.catalog.route(routeId) != null) {
      if (await _joinEdition(routeId)) await app.refresh();
      return opened;
    }
    switch (await signingIn(() => app.api.joinPublicRoute(routeId))) {
      case PublicJoinStatus.joined || PublicJoinStatus.alreadyJoined:
        break;
      case PublicJoinStatus.notFound:
        return const PublicOpenResult(PublicOpenStatus.ended);
      case PublicJoinStatus.limitReached:
        return const PublicOpenResult(PublicOpenStatus.limitReached);
      case PublicJoinStatus.rateLimited:
        return const PublicOpenResult(PublicOpenStatus.rateLimited);
      case PublicJoinStatus.notChecked:
        throw StateError('join_public_route: no answer');
    }
    await app.refresh();
    if (app.catalog.route(routeId) != null) return opened;
    if (app.offline) throw const OfflineException('refresh after adding a route');
    if (app.serverError) throw StateError('refresh after adding a route failed');
    // Made private just now.
    return const PublicOpenResult(PublicOpenStatus.ended);
  }

  /// Adds [id] when the rider has it only as another timetable edition of a
  /// line added before (#233), so the line stays when that edition is gone.
  /// Whether it was added; the line opens either way.
  Future<bool> _joinEdition(String id) async {
    final joined = app.catalog.publicRouteIds;
    if (joined.contains(id) || !app.catalog.editionsOf(id).any(joined.contains)) return false;
    try {
      return await signingIn(() => app.api.joinPublicRoute(id)) == PublicJoinStatus.joined;
    } on Exception catch (e) {
      debugPrint('later edition not added: $e');
      return false;
    }
  }

  /// [routeIds] with one route per line: its last timetable edition, which
  /// brings the others along (rider-app#233).
  List<String> _oneEdition(List<String> routeIds) {
    final out = <String>{};
    for (final id in routeIds) {
      final editions = app.areas.refIndex.editionsOf(id).where((e) => routeIds.contains(e.routeId));
      out.add(editions.isEmpty ? id : editions.last.routeId);
    }
    return out.toList();
  }

  /// The routes of an imported stop the server named without them
  /// (server#175): those whose patterns stop there in its area file, once
  /// the file is on the phone (rider-app#129). Sorted, so the same few are
  /// added each time.
  Future<List<String>> _routesFromAreas(PublicTarget target) async {
    if (target.kind != 'stop' || !isImportedId(target.operatorId)) return const [];
    // On a first start the stop's area file may still be on its way.
    bool here() => app.areas.refIndex.stops[target.id] != null;
    if (!here()) {
      await _fetchArea(target.operatorId, here);
    }
    return app.areas.refIndex.routesAt(target.id).toList()..sort();
  }

  /// Downloads the area file of [operator] until [here]. Throws when it did
  /// not arrive (the sync does not): try again, not "ended".
  Future<void> _fetchArea(String operator, bool Function() here) async {
    // Some files need a session, which may be gone (rider-app#199).
    await signingIn(app.api.ensureSignedIn);
    await app.areas.want(operator, found: here);
    if (here() || !app.areas.incompleteFor(operator)) return;
    if (app.areas.refused) throw StateError('area file for a public code: refused');
    throw const OfflineException('area file for a public code');
  }

  /// Where [target] is in the catalog: the route, or for a stop the first
  /// route and pattern that serve it, at its first visit.
  PublicOpenResult? _publicTarget(PublicTarget target) {
    final catalog = app.catalog;
    if (target.kind == 'route') {
      final route = catalog.route(target.id);
      return route == null ? null : PublicOpenResult.opened(routeId: catalog.editionToday(route.id, app.clock()));
    }
    final routes = catalog.eachLineOnce([
      for (final id in target.routeIds ?? const <String>[]) ?catalog.route(id),
    ], app.clock());
    for (final route in routes) {
      // Today's timetable first, none that is over (rider-app#249).
      final at = catalog
          .positionsServed(target.id, app.clock(), instances: app.instances)
          .where((p) => p.route.id == route.id)
          .firstOrNull;
      if (at != null) {
        return PublicOpenResult.opened(routeId: route.id, patternId: at.pattern.id, stopSequence: at.sequence);
      }
    }
    return null;
  }

  /// "Not shown here any more", with the operator's contact where the
  /// server names the operator (the public page's 404 does while the
  /// operator has a public route; a school's never).
  Future<PublicOpenResult> _endedLink(PublicLink link, {String? operatorId}) async => _ended(
    operatorId ?? await app.engine?.endedLinkOperator(stop: link.kind == PublicLinkKind.stop, code: link.code),
  );

  Future<PublicOpenResult> _ended(String? id) async {
    Operator? contact;
    try {
      // An imported operator (feed key) is in the area files, not the
      // database; it has no contact links.
      final json = id == null
          ? null
          : isImportedId(id)
          ? areaOperatorJson(app.areas.refIndex, id)
          : await app.api.fetchOperatorContact(id);
      if (json != null) contact = Operator(json);
    } catch (e) {
      // The notice shows without a contact.
      debugPrint('Operator contact not loaded: $e');
    }
    return PublicOpenResult(PublicOpenStatus.ended, contact: contact);
  }
}

/// On the very first start only: the public link the app was installed
/// from (the website's Play button carries it), read once.
Future<Uri?> readInstallLink(LocalStore store, InstallReferrer installReferrer) async {
  if (store.onboarded || store.installReferrerRead) return null;
  final String? referrer;
  try {
    referrer = await installReferrer.read();
  } catch (e) {
    // Play did not answer (yet): try again on the next start.
    debugPrint('Install referrer not read: $e');
    return null;
  }
  // Play answered (with or without a referrer): never again.
  await store.setInstallReferrerRead();
  return publicLinkFromReferrer(referrer)?.uri;
}

/// Public routes added at most from one stop's QR code.
const maxRoutesPerStopLink = 5;

enum PublicOpenStatus {
  /// Added (or seen already): open [PublicOpenResult.routeId].
  opened,

  /// Unknown, revoked, not public (any more) or deleted.
  ended,

  /// The phone has the most public routes the server allows.
  limitReached,
  rateLimited,
}

/// What opening a public link found.
class PublicOpenResult {
  const PublicOpenResult(this.status, {this.routeId, this.patternId, this.stopSequence, this.contact});

  const PublicOpenResult.opened({required String this.routeId, this.patternId, this.stopSequence})
    : status = PublicOpenStatus.opened,
      contact = null;

  final PublicOpenStatus status;
  final String? routeId;
  final String? patternId;

  /// For a stop link: the stop's (first) place on [patternId].
  final int? stopSequence;

  /// For [PublicOpenStatus.ended]: the operator, with its contact links.
  final Operator? contact;
}
