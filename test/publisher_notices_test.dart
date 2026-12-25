// Notices of bus companies about their imported routes (server#91): on the
// route, on the page of a bus, at a stop, and a line on the followed ride.
import 'dart:async';

import 'package:buspilot_rider/src/area/area_search.dart';
import 'package:buspilot_rider/src/area/area_trips.dart' hide Departure;
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/publisher_notices.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/state/publisher_runs.dart';
import 'package:buspilot_rider/src/ui/find/ride_detail_screen.dart';
import 'package:buspilot_rider/src/ui/find/stop_departures_screen.dart';
import 'package:buspilot_rider/src/ui/publisher_notices.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:buspilot_rider/src/ui/stop_card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialPageRoute, Scaffold, SelectionArea;

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';
import 'publisher_live_test.dart' show nishicho, run, topic, toyama, west;

const _body = '12月29日から1月3日まで、全便運休となります。';

Json notice({
  String id = 'n1',
  Map<String, String> title = const {'ja': '年末年始の運休'},
  Map<String, String> body = const {'ja': _body},
  Map<String, String> url = const {},
  DateTime? endsAt,
  List<String>? tripIds,
  List<String>? routeIds,
}) => {
  'id': id,
  'title': title,
  'body': body,
  'url': url,
  'endsAt': (endsAt ?? toyama(20, 0)).toIso8601String(),
  'tripIds': ?tripIds,
  'routeIds': ?routeIds,
};

typedef _App = ({AppState state, FakeEngine engine, void Function(DateTime) at});

Future<_App> _pump(WidgetTester tester, {String language = 'ja', bool follow = true, DateTime? now, String? stopId, List<String>? routeIds, DateTime? pausedAt}) async {
  var clock = now ?? toyama(10, 28);
  final api = FakeApi();
  final engine = FakeEngine();
  if (follow) {
    await api.createSubscription(Subscription(id: 'follow-1', operatorId: toyamaOp, stopId: stopId ?? nishicho, routeIds: routeIds ?? [west]));
    if (pausedAt != null) api.subscriptions.single['live_paused_at'] = pausedAt.toUtc().toIso8601String();
  }
  final state = await pumpApp(
    tester,
    api: api,
    engine: engine,
    language: language,
    clockSource: () => clock,
    areas: fakeAreas(FakeAreaSource(realtime: true)),
  );
  return (state: state, engine: engine, at: (DateTime t) => clock = t);
}

/// A stream message of the west route, as the engine writes it.
Future<void> _tell(WidgetTester tester, _App app, {List<Json>? notices, bool partial = false}) async {
  app.engine.streams.last.add(
    topicEvent('route', {
      'v': 1,
      'topic': topic,
      'trips': [run(status: 'planned')],
      if (partial) 'partial': true,
      'notices': ?notices,
    })!,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _open(WidgetTester tester, Widget screen) async {
  unawaited(
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

StopGroup _stop(_App app) => StopGroup.named(app.state.areas.areas.single, '西町');

final _hint = find.byKey(const ValueKey('card-notice'));

void main() {
  setUpAll(initTimeZones);

  group('a notice from the engine', () {
    test('needs a text and an end; what is not one is left out', () {
      expect(
        parseNotices([
          notice(),
          notice(id: 'only-title', body: const {}),
          notice(id: 'empty', title: const {'ja': ' '}, body: const {}),
          {...notice(id: 'no-end'), 'endsAt': null},
          {...notice(), 'id': 3},
          'text',
          null,
          notice(body: const {'ja': '同じID'}),
        ]).map((n) => n.id),
        ['n1', 'only-title'],
      );
      expect(parseNotices(null), isEmpty);
      expect(parseNotices({'a': 1}), isEmpty);
    });

    test('links to https pages only', () {
      Uri? link(String url) => parseNotices([notice(url: {'ja': url})]).single.link('ja');
      expect(link('https://www.example.jp/a')?.host, 'www.example.jp');
      for (final bad in ['http://www.example.jp/', 'javascript:alert(1)', 'tel:110', 'https://a@b.jp/', 'https:///x', '::']) {
        expect(link(bad), isNull, reason: bad);
      }
    });

    test('at several poles it is one, with the routes of all', () {
      final joined = joinNotices([
        ...parseNotices([notice(routeIds: const ['a']), notice(id: 'n2')]),
        ...parseNotices([notice(body: const {'ja': '新しい'}, routeIds: const ['b'])]),
      ]);
      expect(joined.first.body.resolve('ja'), '新しい');
      // The one that ends first comes first, then by id, whoever answered first.
      final sorted = joinNotices(parseNotices([notice(id: 'a', endsAt: toyama(22, 0)), notice(id: 'c'), notice(id: 'b')]));
      expect([for (final n in sorted) n.id], ['b', 'c', 'a']);
      expect(joined.map((n) => n.id), ['n1', 'n2']);
      expect(joined.first.routeIds, {'a', 'b'});
    });

    test('counts until its end, for an hour without a connection', () {
      final runs = PublisherRuns();
      final now = toyama(10, 0);
      List<String> ids(DateTime at, {bool streaming = false}) =>
          [for (final n in runs.notices('r', at, streaming: streaming)) n.id];
      runs.replace('r', const [], now, notices: parseNotices([notice(endsAt: toyama(10, 50)), notice(id: 'n2')]));
      expect(ids(toyama(10, 49)), ['n1', 'n2']);
      expect(ids(toyama(10, 50)), ['n2']);
      expect(ids(toyama(11, 1)), isEmpty);
      runs.replace('r', const [], now, notices: parseNotices([notice()]));
      expect(ids(toyama(12, 0), streaming: true), ['n1']);
      // A partial message without notices says nothing about them; a whole one does.
      runs.merge('r', const [], const [], toyama(12, 0));
      expect(ids(toyama(12, 1)), ['n1']);
      runs.replace('r', const [], toyama(12, 2));
      expect(ids(toyama(12, 2)), isEmpty);
    });

    test('an answer asked for before the route was gone, or everything deleted, brings nothing back', () {
      final runs = PublisherRuns();
      final notices = parseNotices([notice()]);
      int count() => runs.notices('r', toyama(12, 4), streaming: false).length;
      runs.forget('r', toyama(12, 1));
      runs.replace('r', const [], toyama(12, 2), asked: toyama(12, 0), notices: notices);
      expect(count(), 0);
      runs.replace('r', const [], toyama(12, 3), asked: toyama(12, 2), notices: notices);
      expect(count(), 1);
      // The clock was set back: a time to come does not count.
      runs.forget('r', toyama(13, 0));
      runs.replace('r', const [], toyama(12, 4), asked: toyama(12, 3), notices: notices);
      expect(count(), 1);
      runs.clear(toyama(12, 4));
      runs.replace('r', const [], toyama(12, 4), asked: toyama(12, 3), notices: notices);
      expect(count(), 0);
    });
  });

  group('home', () {
    testWidgets('one line on the followed ride, which leads to the text', (tester) async {
      final app = await _pump(tester);
      expect(_hint, findsNothing);
      await _tell(tester, app, notices: [notice()]);
      expect(_hint, findsOneWidget);
      expect(find.text(_body), findsNothing);
      await tester.ensureVisible(_hint);
      await tester.tap(_hint);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RouteScreen), findsOneWidget);
      expect(find.text(_body), findsOneWidget);
      // A bus moves: the notice stays. Taken back: it goes.
      await _tell(tester, app, partial: true);
      expect(find.text(_body), findsOneWidget);
      await _tell(tester, app);
      expect(find.text(_body), findsNothing);
      await _close(tester);
    });

    testWidgets('not for a notice about other buses than the one shown', (tester) async {
      final app = await _pump(tester);
      await _tell(tester, app, notices: [notice(tripIds: [toyamaRef('trip-west-2')])]);
      expect(_hint, findsNothing);
      await _tell(tester, app, notices: [notice(tripIds: [toyamaRef('trip-west-1')])]);
      expect(_hint, findsOneWidget);
      await _close(tester);
    });

    testWidgets('leads to the route it is about; gone with the route', (tester) async {
      final east = toyamaRef('route-east');
      final app = await _pump(tester, stopId: toyamaRef('stop-eki-2'), routeIds: [west, east]);
      app.engine.streams.last.add(topicEvent('route', {'v': 1, 'topic': 'route:$east', 'trips': const <Object>[], 'notices': [notice()]})!);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.ensureVisible(_hint);
      await tester.tap(_hint);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<RouteScreen>(find.byType(RouteScreen)).routeId, east);
      expect(find.text(_body), findsOneWidget);
      app.engine.streams.last.add(LiveStreamGone('route:$east', 'not_found'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(_body), findsNothing);
      await _close(tester);
    });

    testWidgets('a button of its own for screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      final app = await _pump(tester);
      await _tell(tester, app, notices: [notice()]);
      expect(tester.getSemantics(_hint), isSemantics(label: 'バス会社からのお知らせ', isButton: true, hasTapAction: true));
      handle.dispose();
      await _close(tester);
    });

    for (final (width, scale) in [(400.0, 1.0), (320.0, 1.5)]) {
      testWidgets('beside the note that live times are paused, both to read and to tap ($width px, text x$scale)', (tester) async {
        final app = await _pump(tester, pausedAt: toyama(6, 0));
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await _tell(tester, app, notices: [notice()]);
        final paused = find.byKey(const ValueKey('follow-paused'));
        await tester.scrollUntilVisible(paused, 100, scrollable: find.byType(Scrollable).first);
        await tester.pump();
        expect(tester.widget<Text>(paused).data, startsWith('バスの現在地と到着のお知らせは、いまお休みしています。'));
        final card = tester.getRect(find.byType(StopCard)), hint = tester.getRect(_hint), note = tester.getRect(paused);
        expect(hint.overlaps(note), isFalse);
        for (final r in [hint, note]) {
          expect(card.expandToInclude(r), card, reason: 'inside the card');
        }
        // The notice alone goes; the pause stays.
        await _tell(tester, app, notices: []);
        expect(_hint, findsNothing);
        expect(paused, findsOneWidget);
        await _tell(tester, app, notices: [notice()]);
        await tester.ensureVisible(_hint);
        await tester.pump();
        await tester.tap(_hint);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(_body), findsOneWidget);
        await _close(tester);
      });
    }

    testWidgets('without a stream the poll brings it, and a 404 takes it', (tester) async {
      final app = await _pump(tester);
      app.engine.routes[west] = [];
      app.engine.notices[west] = [notice()];
      await tester.runAsync(app.state.refreshLive);
      await tester.pump();
      expect(_hint, findsOneWidget);
      app.engine.routes.clear();
      app.at(toyama(10, 29));
      await tester.runAsync(app.state.refreshLive);
      await tester.pump();
      expect(_hint, findsNothing);
      await _close(tester);
    });
  });

  group('route view', () {
    testWidgets('in English: the Japanese text, and a heading that says so', (tester) async {
      final app = await _pump(tester, language: 'en');
      await _open(tester, RouteScreen(routeId: west));
      await _tell(tester, app, notices: [
        notice(url: const {'ja': 'https://www.example.jp/news'}, tripIds: [toyamaRef('trip-west-2')]),
      ]);
      expect(find.text('Notice from the bus company (in Japanese)'), findsOneWidget);
      expect(find.text('About some of the buses on this route'), findsOneWidget);
      expect(find.text('年末年始の運休'), findsOneWidget);
      expect(find.text(_body), findsOneWidget);
      expect(find.text('Read more on www.example.jp'), findsOneWidget);

      await _tell(tester, app, notices: [notice(title: const {'en': 'No buses', 'ja': '運休'}, body: const {'en': 'Until 3 January', 'ja': _body})]);
      expect(find.text('Notice from the bus company'), findsOneWidget);
      expect(find.text('Until 3 January'), findsOneWidget);
      expect(find.text(_body), findsNothing);

      // The title in both languages, the text in one.
      await _tell(tester, app, notices: [notice(title: const {'en': 'No buses', 'ja': '運休'})]);
      expect(find.text('Notice from the bus company (in Japanese)'), findsOneWidget);
      expect(find.ancestor(of: find.text(_body), matching: find.byType(SelectionArea)), findsOneWidget);
      await _close(tester);
    });

    testWidgets('in Japanese; a title the text starts with is not said twice', (tester) async {
      final app = await _pump(tester);
      await _open(tester, RouteScreen(routeId: west));
      await _tell(tester, app, notices: [notice(title: const {'ja': '12月29日から'})]);
      expect(find.text('バス会社からのお知らせ'), findsOneWidget);
      expect(find.text('12月29日から'), findsNothing);
      expect(find.text('この路線の一部の便についてのお知らせです'), findsNothing);
      await _close(tester);
    });

    testWidgets('a long text starts folded; markup in it is only text', (tester) async {
      final app = await _pump(tester);
      await _open(tester, RouteScreen(routeId: west));
      final long = '<b>運休</b> ${'あ' * 900}';
      await _tell(tester, app, notices: [notice(body: {'ja': long})]);
      expect(tester.widget<Text>(find.text(long)).maxLines, 4);
      final more = find.byKey(const ValueKey('publisher-notice-more'));
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pump();
      expect(tester.widget<Text>(find.text(long)).maxLines, isNull);
      expect(find.text('短く表示'), findsOneWidget);
      // What fits is not folded.
      await _tell(tester, app, notices: [notice()]);
      expect(more, findsNothing);
      await _close(tester);
    });

    testWidgets('an opened text stays open when scrolled away and back; large text folds sooner', (tester) async {
      final app = await _pump(tester);
      final more = find.byKey(const ValueKey('publisher-notice-more'));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final notices = parseNotices([notice(body: {'ja': 'あ' * 150})]);
      await _open(tester, Scaffold(body: ListView(children: [PublisherNotices(notices: notices), const SizedBox(height: 5000)])));
      expect(more, findsNothing);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pump();
      expect(more, findsOneWidget);
      await tester.tap(more);
      await tester.pump();
      final list = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      list.jumpTo(4000);
      await tester.pump();
      expect(more, findsNothing);
      list.jumpTo(0);
      await tester.pump();
      expect(find.text('短く表示'), findsOneWidget);
      expect(app.state, isNotNull);
      await _close(tester);
    });

    testWidgets('large text on a small phone: nothing overflows', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _pump(tester, language: 'en');
      await _tell(tester, app, notices: [notice(url: const {'ja': 'https://a-rather-long-name.of-a-bus-company.example.jp/'})]);
      await tester.scrollUntilVisible(_hint, 100, scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
      await _open(
        tester,
        Scaffold(
          body: SingleChildScrollView(child: PublisherNotices(notices: app.state.routeNotices(west), from: (_) => '富山市')),
        ),
      );
      expect(find.text(_body), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _close(tester);
    });
  });

  group('the page of one bus', () {
    testWidgets('what is about it, and nothing about others or over before it leaves', (tester) async {
      final app = await _pump(tester, follow: false, now: toyama(10, 10));
      final bus = departuresFrom(_stop(app), toyama(10, 10)).first.run;
      await _open(tester, RideDetailScreen(ride: Ride(bus, 1, 3)));
      await _tell(tester, app, notices: [
        notice(),
        notice(id: 'this', body: const {'ja': 'この便'}, tripIds: [bus.trip.id]),
        notice(id: 'other', body: const {'ja': 'ほかの便'}, tripIds: [toyamaRef('trip-west-2')]),
        notice(id: 'early', body: const {'ja': '朝だけ'}, endsAt: toyama(10, 15)),
      ]);
      expect(find.text(_body), findsOneWidget);
      expect(find.text('この便'), findsOneWidget);
      expect(find.text('ほかの便'), findsNothing);
      expect(find.text('朝だけ'), findsNothing);
      expect(find.text('この路線の一部の便についてのお知らせです'), findsNothing);
      await _close(tester);
    });
  });

  group('stop view', () {
    testWidgets('its notices, until they end', (tester) async {
      final app = await _pump(tester, follow: false);
      app.engine.stops[nishicho] = [];
      app.engine.notices[nishicho] = [notice(endsAt: toyama(10, 40), routeIds: [west])];
      await _open(tester, StopDeparturesScreen(stop: _stop(app)));
      expect(find.text(_body), findsOneWidget);
      app.engine.error = const EngineUnavailable('down');
      app.at(toyama(10, 39));
      await tester.pump(const Duration(seconds: 31));
      expect(find.text(_body), findsOneWidget, reason: 'no signal: still right');
      app.at(toyama(10, 41));
      await tester.pump(const Duration(seconds: 31));
      expect(find.text(_body), findsNothing);
      await _close(tester);
    });

    testWidgets('also when no bus is due around now', (tester) async {
      final app = await _pump(tester, follow: false, now: toyama(3, 30));
      app.engine.stops[nishicho] = [];
      app.engine.notices[nishicho] = [notice(routeIds: [west])];
      await _open(tester, StopDeparturesScreen(stop: _stop(app)));
      int asked() => app.engine.calls.where((c) => c == 'stop:$nishicho').length;
      expect(asked(), 1);
      expect(find.text(_body), findsOneWidget);
      await tester.pump(const Duration(seconds: 9));
      expect(asked(), 2);
      for (var s = 30; s <= 600; s += 30) {
        app.at(toyama(3, 30, s));
        await tester.pump(const Duration(seconds: 30));
      }
      expect(asked(), lessThanOrEqualTo(7), reason: 'every two minutes');
      expect(asked(), greaterThanOrEqualTo(6));
      await _close(tester);
    });

    testWidgets('of all its poles, each text once; withdrawn or not to be seen any more, it goes', (tester) async {
      final app = await _pump(tester, follow: false, now: toyama(11, 5));
      final one = toyamaRef('stop-eki-1'), two = toyamaRef('stop-eki-2');
      final stop = StopGroup.named(app.state.areas.areas.single, '富山駅前');
      app.engine.stops.addAll({one: [], two: []});
      app.engine.notices[one] = [notice(routeIds: [west])];
      app.engine.notices[two] = [notice(routeIds: [west]), notice(id: 'n2', body: const {'ja': 'のりば閉鎖'})];
      await _open(tester, StopDeparturesScreen(stop: stop));
      expect(find.text(_body), findsOneWidget);
      expect(find.text('のりば閉鎖'), findsOneWidget);
      Future<void> later(int minute) async {
        for (var s = 0; s < 150; s += 30) {
          app.at(toyama(11, minute, s));
          await tester.pump(const Duration(seconds: 30));
        }
        await tester.pump();
      }

      app.engine.notices[two] = [notice(routeIds: [west])];
      await later(6);
      expect(find.text('のりば閉鎖'), findsNothing);
      expect(find.text(_body), findsOneWidget);
      app.engine.stops.clear();
      await later(9);
      expect(find.text(_body), findsNothing);
      await _close(tester);
    });

    testWidgets('the newest text counts, and notices keep their places', (tester) async {
      final app = await _pump(tester, follow: false, now: toyama(11, 5));
      final one = toyamaRef('stop-eki-1'), two = toyamaRef('stop-eki-2');
      final stop = StopGroup.named(app.state.areas.areas.single, '富山駅前');
      final last = notice(id: 'a', body: const {'ja': '最後に終わる'}, endsAt: toyama(22, 0));
      app.engine.stops.addAll({one: [], two: []});
      app.engine.notices[one] = [notice(body: const {'ja': '古い'}), last];
      app.engine.notices[two] = [notice(body: const {'ja': '古い'})];
      await _open(tester, StopDeparturesScreen(stop: stop));
      expect(find.text('古い'), findsOneWidget);
      app.engine.notices[one] = [last, notice(body: const {'ja': '新しい'})];
      app.engine.down.add(two);
      app.at(toyama(11, 6));
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('古い'), findsNothing);
      expect(tester.getTopLeft(find.text('新しい')).dy, lessThan(tester.getTopLeft(find.text('最後に終わる')).dy));
      await _close(tester);
    });

    testWidgets('of a pole without a bus soon, although another has live buses', (tester) async {
      final app = await _pump(tester, follow: false, now: toyama(11, 5));
      final one = toyamaRef('stop-eki-1'), two = toyamaRef('stop-eki-2');
      app.engine.stops.addAll({one: [{'id': 'a bus'}], two: []});
      await _open(tester, StopDeparturesScreen(stop: StopGroup.named(app.state.areas.areas.single, '富山駅前')));
      app.engine.notices[two] = [notice()];
      app.at(toyama(11, 5, 30));
      await tester.pump(const Duration(seconds: 31));
      await tester.pump();
      expect(find.text(_body), findsOneWidget);
      await _close(tester);
    });

    testWidgets('kept for an hour without an answer, no longer', (tester) async {
      final app = await _pump(tester, follow: false);
      app.engine.stops[nishicho] = [];
      app.engine.notices[nishicho] = [notice()];
      await _open(tester, StopDeparturesScreen(stop: _stop(app)));
      app.engine.error = const EngineUnavailable('down');
      app.at(toyama(11, 27));
      await tester.pump(const Duration(seconds: 31));
      expect(find.text(_body), findsOneWidget);
      app.at(toyama(11, 29));
      await tester.pump(const Duration(seconds: 31));
      expect(find.text(_body), findsNothing);
      await _close(tester);
    });
  });
}
