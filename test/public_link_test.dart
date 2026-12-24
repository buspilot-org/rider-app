import 'dart:async';

import 'package:buspilot_rider/src/app.dart';
import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/public_link.dart';
import 'package:buspilot_rider/src/platform/install_referrer.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:buspilot_rider/src/ui/scan_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';

class _NoAnswer implements InstallReferrer {
  @override
  Future<String?> read() async => throw TimeoutException('no answer');
}

class _Referrer implements InstallReferrer {
  _Referrer(this.value);
  final String? value;
  int reads = 0;

  @override
  Future<String?> read() async {
    reads++;
    return value;
  }
}

/// What the website's Play button carries (InstallBanner.astro), as Play
/// hands it to the app.
String referrerFor(String page) => 'link=${Uri.encodeComponent(page)}';

void main() {
  setUpAll(initTimeZones);

  group('publicLinkFrom', () {
    test('stop and route links', () {
      expect(publicLinkFrom('https://buspilot.org/s/5f11dww'), const PublicLink(PublicLinkKind.stop, '5f11dww'));
      expect(publicLinkFrom('https://buspilot.org/r/r5hn21b'), const PublicLink(PublicLinkKind.route, 'r5hn21b'));
      // Printed sheets add ?src=<sheet id>; a trailing slash, www and an
      // upper-case code work too.
      expect(
        publicLinkFrom('https://buspilot.org/s/5f11dww?src=abc'),
        const PublicLink(PublicLinkKind.stop, '5f11dww'),
      );
      expect(publicLinkFrom(' https://www.buspilot.org/R/R5HN21B/ '), isNull, reason: 'kind is lower case');
      expect(publicLinkFrom('https://www.buspilot.org/r/R5HN21B/'), const PublicLink(PublicLinkKind.route, 'r5hn21b'));
      expect(publicLinkFrom('https://buspilot.org/s/5f11dww').toString(), contains('5f11dww'));
      expect(const PublicLink(PublicLinkKind.stop, '5f11dww').uri.toString(), 'https://buspilot.org/s/5f11dww');
    });

    test('anything else is not a public link', () {
      for (final raw in [
        '',
        'http://buspilot.org/s/5f11dww', // not https
        'https://example.org/s/5f11dww',
        'https://app.buspilot.org/s/5f11dww',
        'https://buspilot.org:8443/s/5f11dww',
        'https://buspilot.org/s/5f11dww#x',
        'https://buspilot.org/s/5f11dw', // 6 characters
        'https://buspilot.org/s/5f11dwww',
        'https://buspilot.org/s/5f11dwo', // o, i, l, u are not used
        'https://buspilot.org/s/demo', // a name alone
        'https://buspilot.org/s/demo/hotel/x',
        'https://buspilot.org/s/demo/a_b',
        'https://buspilot.org/s/demo/%E0%A4', // a malformed escape
        'https://buspilot.org/s/-demo/hotel',
        'https://buspilot.org/s/demo//',
        'https://buspilot.org/s/demo/${'x' * 64}',
        'https://buspilot.org/s/5f11dww/live', // the web page's live times
        'https://buspilot.org/x/5f11dww',
        'https://buspilot.org/join#code=DEMO-KOBE-2026',
        'DEMO-KOBE-2026',
      ]) {
        expect(publicLinkFrom(raw), isNull, reason: raw);
      }
    });

    test('readable links with a name the operator chose (server#71)', () {
      const lobby = ReadableLink(PublicLinkKind.stop, 'hotel-sakura', 'lobby');
      expect(
        publicLinkFrom('https://buspilot.org/s/hotel-sakura/lobby'),
        lobby,
      );
      expect(
        publicLinkFrom(
          'https://www.buspilot.org/s/Hotel-Sakura/LOBBY/?lang=en',
        ),
        lobby,
      );
      expect(
        publicLinkFrom('https://buspilot.org/r/hotel-sakura/live'),
        const ReadableLink(PublicLinkKind.route, 'hotel-sakura', 'live'),
      );
      expect(lobby.uri.toString(), 'https://buspilot.org/s/hotel-sakura/lobby');
      expect(publicLinkFromReferrer(referrerFor(lobby.uri.toString())), lobby);
      expect(scannedFrom(lobby.uri.toString()), isA<ScannedPublic>());
    });

    test('the install referrer the website sends', () {
      expect(
        publicLinkFromReferrer(referrerFor('https://buspilot.org/s/5f11dww')),
        const PublicLink(PublicLinkKind.stop, '5f11dww'),
      );
      expect(
        publicLinkFromReferrer('utm_source=other&link=https%3A%2F%2Fbuspilot.org%2Fr%2Fr5hn21b'),
        const PublicLink(PublicLinkKind.route, 'r5hn21b'),
      );
      // An organic install, a broken escape, other sites.
      expect(publicLinkFromReferrer('utm_source=google-play&utm_medium=organic'), isNull);
      expect(publicLinkFromReferrer('link=%E0%A4%A'), isNull);
      expect(publicLinkFromReferrer(referrerFor('https://example.org/s/5f11dww')), isNull);
      expect(publicLinkFromReferrer(''), isNull);
      expect(publicLinkFromReferrer(null), isNull);
    });

    test('the scanner tells public links from invites', () {
      expect(scannedFrom('https://buspilot.org/s/5f11dww?src=x'), isA<ScannedPublic>());
      expect((scannedFrom('https://buspilot.org/join#code=DEMO-KOBE-2026') as ScannedInvite).code, 'DEMO-KOBE-2026');
      expect(scannedFrom('DEMO-KOBE-2026'), isA<ScannedInvite>());
      expect(scannedFrom('https://example.org/'), isNull);
    });
  });

  group('install referrer', () {
    test('read once, on the very first start', () async {
      final store = await freshStore(onboarded: false);
      final referrer = _Referrer(referrerFor('https://buspilot.org/s/5f11dww'));
      final state = AppState(api: FakeApi(), store: store, installReferrer: referrer);
      expect(await state.links.installLink(), Uri.parse('https://buspilot.org/s/5f11dww'));
      expect(await state.links.installLink(), isNull);
      expect(referrer.reads, 1);
      // "Delete my data" must not open that stop again.
      await store.clear();
      expect(store.installReferrerRead, isTrue);
      expect(await state.links.installLink(), isNull);
    });

    test('Play did not answer: asked again on the next start', () async {
      final store = await freshStore(onboarded: false);
      final state = AppState(api: FakeApi(), store: store, installReferrer: _NoAnswer());
      expect(await state.links.installLink(), isNull);
      expect(store.installReferrerRead, isFalse);
    });

    test('not read when the app was used before, nothing for an organic install', () async {
      final referrer = _Referrer(referrerFor('https://buspilot.org/s/5f11dww'));
      final used = AppState(api: FakeApi(), store: await freshStore(), installReferrer: referrer);
      expect(await used.links.installLink(), isNull);
      expect(referrer.reads, 0);

      final organic = _Referrer('utm_source=google-play&utm_medium=organic');
      final fresh = AppState(api: FakeApi(), store: await freshStore(onboarded: false), installReferrer: organic);
      expect(await fresh.links.installLink(), isNull);
      expect(organic.reads, 1);
    });
  });

  group('opening a link', () {
    testWidgets('first start from a stop code: no language screen, the next bus at that stop first', (tester) async {
      final api = FakeApi();
      final links = StreamController<Uri>()..add(Uri.parse('https://buspilot.org/s/5f11dww?src=sheet-1'));
      final state = AppState(
        api: api,
        store: await freshStore(onboarded: false, language: null),
        clock: () => mondayMorning,
        phoneLanguage: () => 'en',
        mapStyleUrl: '',
        mapStyleUrlDark: '',
      );
      await tester.pumpWidget(RiderApp(state: state, links: links.stream));
      // The first start finishes on its own (real async, like the app).
      await tester.runAsync(() async {
        await state.start();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(state.store.onboarded, isTrue);
      expect(state.preferences.chosenLanguage, isNull, reason: 'follows the phone; changeable in settings');
      expect(find.byKey(const Key('language-continue')), findsNothing);
      expect(api.calls, containsAllInOrder(['resolve:5f11dww', 'joinPublic:$routeId']));
      // The route at Sannomiya, with that stop's next bus on top.
      expect(find.text('Morning route A'), findsOneWidget);
      final card = find.byKey(const Key('link-stop'));
      expect(card, findsOneWidget);
      expect(find.descendant(of: card, matching: find.textContaining('Sannomiya', findRichText: true)), findsWidgets);
      // Back goes home, where the route now is.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Morning route A'), findsOneWidget);
      await links.close();
    });

    testWidgets('a route code opens the route', (tester) async {
      final api = FakeApi();
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/r/r5hn21b'));
      await tester.pumpAndSettle();
      expect(api.publicJoined, isTrue);
      expect(find.text('Morning route A'), findsOneWidget);
      expect(find.byKey(const Key('link-stop')), findsNothing);
      await links.close();
    });

    testWidgets('a route the phone already has is not added again', (tester) async {
      final api = FakeApi(joined: true);
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/s/5f11dww'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.startsWith('joinPublic')), isEmpty);
      expect(find.byKey(const Key('link-stop')), findsOneWidget);
      await links.close();
    });

    testWidgets('an imported stop code: its routes from the area file, once it is on the phone', (tester) async {
      // Since server#175 the server names an imported stop without its
      // routes (rider-app#129).
      final api = FakeApi()
        ..importedCodes[stopCode] = PublicTarget(
          kind: 'stop',
          id: toyamaRef('stop-eki-2'),
          operatorId: toyamaOp,
          routeIds: null,
        );
      // A first start without network for the areas: no area file yet.
      final source = FakeAreaSource()..offline = true;
      final links = StreamController<Uri>();
      final state = await pumpApp(
        tester,
        api: api,
        links: links.stream,
        now: DateTime.utc(2026, 11, 23, 1),
        areas: fakeAreas(source, chosen: null),
      );
      expect(state.areas.refIndex.stops[toyamaRef('stop-eki-2')], isNull);
      source.offline = false;
      links.add(Uri.parse('https://buspilot.org/s/$stopCode'));
      await tester.pumpAndSettle();
      // Both routes stop at this pole: the west loop ends, the east starts.
      expect(api.publicRefs, {toyamaRef('route-east'), toyamaRef('route-west')});
      expect(
        api.calls,
        containsAllInOrder([
          'resolve:$stopCode',
          'joinPublic:${toyamaRef('route-east')}',
          'joinPublic:${toyamaRef('route-west')}',
        ]),
      );
      final screen = tester.widget<RouteScreen>(find.byType(RouteScreen));
      expect(screen.routeId, toyamaRef('route-east'));
      expect(find.byKey(const Key('link-stop')), findsOneWidget);
      await links.close();
    });

    testWidgets('an imported stop the area files do not have: the ended notice', (tester) async {
      final api = FakeApi()
        ..importedCodes[stopCode] = PublicTarget(
          kind: 'stop',
          id: toyamaRef('stop-gone'),
          operatorId: toyamaOp,
          routeIds: null,
        );
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, links: links.stream, areas: fakeAreas(FakeAreaSource(), chosen: null));
      links.add(Uri.parse('https://buspilot.org/s/$stopCode'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.startsWith('joinPublic')), isEmpty);
      expect(find.byType(RouteScreen), findsNothing);
      expect(find.byKey(const Key('public-ended')), findsOneWidget);
      await links.close();
    });

    testWidgets('an imported stop code while the area file cannot be downloaded: try again', (tester) async {
      final api = FakeApi()
        ..importedCodes[stopCode] = PublicTarget(
          kind: 'stop',
          id: toyamaRef('stop-eki-2'),
          operatorId: toyamaOp,
          routeIds: null,
        );
      final source = FakeAreaSource()..offline = true;
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, links: links.stream, areas: fakeAreas(source, chosen: null));
      links.add(Uri.parse('https://buspilot.org/s/$stopCode'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.startsWith('joinPublic')), isEmpty);
      expect(find.byKey(const Key('public-ended')), findsNothing, reason: 'the code is fine');
      expect(find.byKey(const Key('public-retry')), findsOneWidget);
      await links.close();
    });

    testWidgets('an imported route code: that route, as before', (tester) async {
      final api = FakeApi()
        ..importedCodes[routeCode] = PublicTarget(
          kind: 'route',
          id: toyamaRef('route-west'),
          operatorId: toyamaOp,
          routeIds: [toyamaRef('route-west')],
        );
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, links: links.stream, areas: fakeAreas(FakeAreaSource(), chosen: null));
      links.add(Uri.parse('https://buspilot.org/r/$routeCode'));
      await tester.pumpAndSettle();
      expect(api.publicRefs, {toyamaRef('route-west')});
      expect(tester.widget<RouteScreen>(find.byType(RouteScreen)).routeId, toyamaRef('route-west'));
      expect(find.byKey(const Key('link-stop')), findsNothing);
      await links.close();
    });

    testWidgets('a code that no longer works: a calm notice and the operator to ask', (tester) async {
      final api = FakeApi()..routePublic = false;
      final engine = FakeEngine()..endedLinks['5f11dww'] = opId;
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, engine: engine, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/s/5f11dww'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('public-ended')), findsOneWidget);
      expect(find.text('This bus is not shown here any more'), findsOneWidget);
      expect(find.text('Contact Kitano Demo International School'), findsOneWidget);
      expect(find.text('School office'), findsOneWidget);
      expect(engine.calls, contains('ended:s/5f11dww'));
      expect(api.calls.where((c) => c.startsWith('joinPublic')), isEmpty);

      await tester.tap(find.text('Back to home'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('public-ended')), findsNothing);
      await links.close();
    });

    testWidgets('a readable link opens the stop its code names', (tester) async {
      final api = FakeApi();
      final engine = FakeEngine()..readable['s/hotel-sakura/lobby'] = '5f11dww';
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, engine: engine, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/s/hotel-sakura/lobby'));
      await tester.pumpAndSettle();
      expect(engine.calls, contains('readable:s/hotel-sakura/lobby'));
      expect(api.calls, containsAllInOrder(['resolve:5f11dww', 'joinPublic:$routeId']));
      expect(find.byKey(const Key('link-stop')), findsOneWidget);
      await links.close();
    });

    testWidgets('a readable link that leads nowhere: the calm notice, with the operator to ask', (tester) async {
      final api = FakeApi();
      final engine = FakeEngine()..readableOperators['hotel-sakura'] = opId;
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, engine: engine, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/r/hotel-sakura/gone'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('public-ended')), findsOneWidget);
      expect(find.text('School office'), findsOneWidget);
      expect(api.calls.where((c) => c.startsWith('resolve')), isEmpty);
      await links.close();
    });

    testWidgets('a readable link without network, or too many tries: try again', (tester) async {
      final api = FakeApi();
      final engine = FakeEngine()
        ..readable['s/hotel-sakura/lobby'] = '5f11dww'
        ..error = const EngineUnavailable('network: down');
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, engine: engine, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/s/hotel-sakura/lobby'));
      await tester.pumpAndSettle();
      expect(find.text('No connection. Try again when you are online.'), findsOneWidget);
      engine.error = const EngineUnavailable('HTTP 429', status: 429);
      await tester.tap(find.byKey(const Key('public-retry')));
      await tester.pumpAndSettle();
      expect(find.text('The bus times could not be opened. Please try again.'), findsOneWidget);
      expect(find.byKey(const Key('public-ended')), findsNothing, reason: 'the link may be fine');
      engine.error = null;
      await tester.tap(find.byKey(const Key('public-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('link-stop')), findsOneWidget);
      await links.close();
    });

    testWidgets('an unknown code without an operator: the notice alone', (tester) async {
      final api = FakeApi();
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, engine: FakeEngine(), links: links.stream);
      links.add(Uri.parse('https://buspilot.org/r/zzzzzzz'));
      await tester.pumpAndSettle();
      expect(find.text('This bus is not shown here any more'), findsOneWidget);
      expect(find.textContaining('Contact'), findsNothing);
      // A route code under /s/ is not found either.
      links.add(Uri.parse('https://buspilot.org/s/r5hn21b'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.startsWith('joinPublic')), isEmpty);
      await links.close();
    });

    testWidgets('a stop code under /r/: not found, with the operator the code names', (tester) async {
      final api = FakeApi();
      final links = StreamController<Uri>();
      // No engine: the operator comes from the resolved code itself.
      await pumpApp(tester, api: api, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/r/5f11dww'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('public-ended')), findsOneWidget);
      expect(find.text('School office'), findsOneWidget);
      expect(api.calls.where((c) => c.startsWith('joinPublic')), isEmpty);
      await links.close();
    });

    testWidgets('rate limited, and no useful answer', (tester) async {
      final api = FakeApi()..joinAnswers.addAll([PublicJoinStatus.rateLimited, PublicJoinStatus.notChecked]);
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/r/r5hn21b'));
      await tester.pumpAndSettle();
      expect(find.textContaining('scan again in an hour'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
      links.add(Uri.parse('https://buspilot.org/r/r5hn21b'));
      await tester.pumpAndSettle();
      expect(find.text('The bus times could not be opened. Please try again.'), findsOneWidget);
      expect(find.byKey(const Key('public-retry')), findsOneWidget);
      await links.close();
    });

    testWidgets('the same link twice at once opens one screen', (tester) async {
      final api = FakeApi();
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, links: links.stream);
      final link = Uri.parse('https://buspilot.org/r/r5hn21b');
      links
        ..add(link)
        ..add(link);
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.startsWith('resolve')), hasLength(1));
      await links.close();
    });

    testWidgets('too many routes: says what to do', (tester) async {
      final api = FakeApi()..joinAnswers.add(PublicJoinStatus.limitReached);
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/r/r5hn21b'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Remove one you no longer need in Settings'), findsOneWidget);
      await links.close();
    });

    testWidgets('offline: try again', (tester) async {
      final api = FakeApi();
      final links = StreamController<Uri>();
      await pumpApp(tester, api: api, links: links.stream);
      api.offline = true;
      links.add(Uri.parse('https://buspilot.org/r/r5hn21b'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('public-retry')), findsOneWidget);
      api.offline = false;
      await tester.tap(find.byKey(const Key('public-retry')));
      await tester.pumpAndSettle();
      expect(find.text('Morning route A'), findsOneWidget);
      await links.close();
    });

    testWidgets('a pasted public link on the join screen opens it', (tester) async {
      final api = FakeApi();
      await pumpApp(tester, api: api);
      await tester.tap(find.text('Join a bus service'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('invite-code')), 'https://buspilot.org/s/5f11dww');
      await tester.tap(find.byKey(const Key('join-button')));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.startsWith('redeem')), isEmpty);
      expect(find.byKey(const Key('link-stop')), findsOneWidget);
    });
  });

  testWidgets('settings: a route from a QR code can be removed, with its followed stops', (tester) async {
    final api = FakeApi()
      ..publicJoined = true
      ..subscriptions.add({'id': 'sub-3', 'operator_id': opId, 'pattern_id': patternId, 'stop_sequence': 3});
    await pumpApp(tester, api: api);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Routes you added'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byKey(const ValueKey('public-route-$routeId')), matching: find.text('Remove')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('leavePublic:$routeId'));
    expect(api.subscriptions, isEmpty);
    expect(find.text('Routes you added'), findsNothing);
  });

  test('removing a route that fails on the server keeps the followed stops', () async {
    final api = FakeApi()
      ..publicJoined = true
      ..subscriptions.add({'id': 'sub-3', 'operator_id': opId, 'pattern_id': patternId, 'stop_sequence': 3});
    final state = AppState(api: api, store: await freshStore(), clock: () => mondayMorning);
    await state.start();
    final route = state.catalog.route(routeId)!;
    api.offline = true;
    await expectLater(state.follows.leavePublicRoute(route), throwsA(isA<OfflineException>()));
    expect(api.subscriptions, hasLength(1));
  });

  testWidgets('iOS: an empty first start offers to scan the code again', (tester) async {
    await pumpApp(tester, api: FakeApi(), platform: 'ios');
    expect(find.byKey(const Key('scan-again')), findsOneWidget);
    expect(find.text('Scan the code again'), findsOneWidget);
  });

  testWidgets('Android: no scan-again card (the install referrer opens the stop)', (tester) async {
    await pumpApp(tester, api: FakeApi());
    expect(find.byKey(const Key('scan-again')), findsNothing);
  });
}
