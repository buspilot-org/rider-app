// The flat fare of an operator (rider-app#198): shown on the ride and at the
// stop, never guessed and never added up.
import 'dart:convert';
import 'dart:typed_data';

import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// 2026-11-23 (Monday) hh:mm in Toyama.
DateTime toyama(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

final _anyFare = find.textContaining(RegExp('運賃|無料|円|Fare|¥'));

/// Searches [from] → [to] (typed in romaji).
Future<void> _search(WidgetTester tester, {required String to, required String from}) async {
  await tester.tap(find.byKey(const ValueKey('find-field')));
  await tester.pumpAndSettle();
  for (final name in [to, from]) {
    await tester.enterText(find.byKey(const ValueKey('find-query')), name);
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(initTimeZones);

  test('fare: whole yen from 0, else unknown', () {
    int? fare(Object? v) => AreaOperator.fromJson({'id': 'x', 'fare': v}).fare;
    expect(fare(200), 200);
    expect(fare(0), 0);
    expect(fare(null), isNull);
    expect(fare(-1), isNull);
    expect(fare('200'), isNull);
    expect(AreaOperator.fromJson({'id': 'x'}).fare, isNull);
  });

  for (final (lang, fare, noField, text) in [
    ('ja', 200, false, '運賃 200円（大人）'),
    ('en', 200, false, 'Fare: ¥200 (adult)'),
    ('ja', 1200, false, '運賃 1,200円（大人）'),
    ('ja', 0, false, '運賃 無料'),
    ('en', 0, false, 'Fare: free'),
    ('ja', null, false, null),
    ('en', null, false, null),
    ('ja', null, true, null),
    ('en', null, true, null),
  ]) {
    final what = noField ? 'missing' : '$fare';
    testWidgets('fare $what in $lang: on the next bus, its details and at the stop', (tester) async {
      await pumpApp(
        tester,
        api: FakeApi(),
        now: toyama(10, 6),
        language: lang,
        areas: fakeAreas(FakeAreaSource(fare: fare, noFareField: noField)),
      );
      final ja = lang == 'ja';
      void expectFare() => text == null ? expect(_anyFare, findsNothing) : expect(find.text(text), findsOneWidget);

      await _search(tester, to: ja ? '総曲輪' : 'Sogawa', from: ja ? '西町' : 'Nishicho');
      expectFare();
      await tester.tap(find.text(ja ? '10:35 発' : '10:35 dep.'));
      await tester.pumpAndSettle();
      expectFare();
      expect(find.byKey(const ValueKey('ride-fare')), text == null ? findsNothing : findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('find-query')), ja ? '西町' : 'Nishicho');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(ja ? '時刻表' : 'Timetable').first);
      await tester.pumpAndSettle();
      expectFare();
    });
  }

  Future<void> openStop(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(const ValueKey('find-field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('find-query')), name);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('時刻表').first);
    await tester.pumpAndSettle();
  }

  // Both feeds are of 富山市, as a publisher's are: the name says nothing
  // about which bus costs what.
  for (final (east, own) in [(200, false), (0, true), (null, true)]) {
    testWidgets('a stop of two feeds, 200 yen and $east: ${own ? 'each bus its own' : 'said once'}', (tester) async {
      await pumpApp(
        tester,
        api: FakeApi(),
        now: toyama(8, 30),
        language: 'ja',
        areas: fakeAreas(_TwoFeeds(east: east)),
      );
      await openStop(tester, '富山駅前');
      expect(find.byKey(const ValueKey('stop-fare')), own ? findsNothing : findsOneWidget);
      Finder tile(String time) => find.ancestor(of: find.text(time), matching: find.byType(ListTile));
      Finder fareIn(String time, Object text) =>
          find.descendant(of: tile(time), matching: find.textContaining(text as Pattern));
      // The west loop at 10:00, the east bus at 09:00.
      expect(tile('09:00'), findsOneWidget);
      expect(fareIn('10:00', '運賃 200円（大人）'), own ? findsOneWidget : findsNothing);
      expect(fareIn('09:00', '運賃 無料'), own && east == 0 ? findsOneWidget : findsNothing);
      expect(fareIn('09:00', '200円'), findsNothing);
    });
  }

  for (final (east, second) in [(200, '運賃 200円（大人）'), (0, '運賃 無料'), (null, null)]) {
    testWidgets('with a change, 200 yen and $east: each bus its own fare, no total', (tester) async {
      await pumpApp(
        tester,
        api: FakeApi(),
        now: toyama(10, 0),
        language: 'ja',
        areas: fakeAreas(_TwoFeeds(east: east)),
      );
      await _search(tester, to: '総合病院前', from: '西町');
      Finder leg(int n) => find.byWidgetPredicate((w) => '${w.key}'.contains('transfer-leg$n')).first;
      expect(find.descendant(of: leg(1), matching: find.text('運賃 200円（大人）')), findsOneWidget);
      expect(
        find.descendant(of: leg(2), matching: second == null ? _anyFare : find.text(second)),
        second == null ? findsNothing : findsOneWidget,
      );
      expect(find.textContaining('400'), findsNothing);
    });
  }

  testWidgets('a small phone with large text: nothing overflows', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(
      tester,
      api: FakeApi(),
      now: toyama(8, 30),
      language: 'ja',
      areas: fakeAreas(_TwoFeeds(east: 0)),
    );
    await tester.scrollUntilVisible(find.byKey(const ValueKey('find-field')), 100);
    await openStop(tester, '富山駅前');
    for (var i = 0; i < 20 && find.textContaining('運賃').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -100));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('運賃'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

/// The east route belongs to another feed of the same publisher.
class _TwoFeeds extends FakeAreaSource {
  _TwoFeeds({required this.east}) : super(fare: 200, eastStarts: const [37800]);

  final int? east;

  @override
  Future<Uint8List> fetchAreaFile(String url) async {
    final json = jsonDecode(utf8.decode(await super.fetchAreaFile(url))) as Map<String, dynamic>;
    List<Map<String, dynamic>> list(String key) => (json[key] as List).cast();
    list('operators').add({...list('operators').first, 'id': 'op-other', 'feedKey': '1700000000001-other', 'fare': east});
    list('routes')[1]['op'] = 1;
    // A pole of its own at 富山駅前.
    final stops = list('stops');
    stops.add({...stops[1], 'id': 'stop-other', 'ref': '1700000000001-other:1', 'op': 1, 'group': 9});
    list('patterns')[1]['stops'] = [stops.length - 1, 5, 6];
    return utf8.encode(jsonEncode(json));
  }
}
