import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// 2026-11-23 (Monday) hh:mm in Toyama.
DateTime toyama(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('find-query')), text);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initTimeZones);

  testWidgets('without an engine, home has no search', (tester) async {
    await pumpApp(tester, api: FakeApi());
    expect(find.text('Where do you want to go?'), findsNothing);
  });

  testWidgets('destination, then start: the next direct bus by the timetable, with attribution', (tester) async {
    final source = FakeAreaSource();
    await pumpApp(tester, api: FakeApi(), now: toyama(10, 6), areas: fakeAreas(source));
    // Next to the invite-code entry of an empty home.
    expect(find.text('Where do you want to go?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('find-field')));
    await tester.pumpAndSettle();
    expect(find.text('Buses you joined with an invite code are never shown in search.'), findsOneWidget);

    await _type(tester, 'sogawa');
    expect(find.text('Sogawa'), findsOneWidget);
    // Search results name who published the stops too.
    expect(find.textContaining('Timetable: 富山市 (CC0 1.0)', findRichText: true), findsOneWidget);
    // In English, the Japanese name under the romaji (the signs are Japanese).
    expect(find.text('総曲輪'), findsOneWidget);
    await tester.tap(find.text('Sogawa'));
    await tester.pumpAndSettle();

    expect(find.text('Where do you get on?'), findsOneWidget);
    // The name is quoted: a feed name like "Toyama Sta." never gets a second period.
    expect(find.text('Going to “Sogawa”: choose the stop where you get on'), findsOneWidget);
    await _type(tester, 'にしちょう');
    await tester.tap(find.text('Nishicho'));
    await tester.pumpAndSettle();

    // 10:35 from 西町, arrives 10:40 at 総曲輪.
    expect(find.text('10:35 dep.'), findsOneWidget);
    expect(find.text('10:40 arr. Sogawa'), findsOneWidget);
    expect(find.text('Timetable'), findsWidgets);
    expect(find.text('29 min by the timetable'), findsOneWidget);
    expect(find.text('Next stop: Grand Plaza'), findsWidgets);
    expect(find.textContaining('live', findRichText: true), findsNothing);
    // Later buses, and who published the timetable under which licence.
    expect(find.text('Later'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('From the GTFS data repository. Processed by Buspilot.'), 200);
    expect(find.textContaining('Timetable: 富山市 (CC0 1.0), as of Oct 4, 2026.', findRichText: true), findsOneWidget);
    expect(find.text('From the GTFS data repository. Processed by Buspilot.'), findsOneWidget);

    // The bus in full: board, stops in between, get off.
    await tester.ensureVisible(find.text('10:35 dep.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10:35 dep.'));
    await tester.pumpAndSettle();
    expect(find.text('Get on'), findsOneWidget);
    expect(find.text('Get off'), findsOneWidget);
    expect(find.text('Grand Plaza'), findsOneWidget);
    expect(find.textContaining('an estimate from the timetable; delays are not known'), findsOneWidget);

    // Nothing about the search reached the server: only public files.
    expect(source.fileRequests, ['/v1/public/areas/jp-16/v1.json']);
  });

  testWidgets('no more buses today: tomorrow\'s first ones; the way back', (tester) async {
    await pumpApp(tester, api: FakeApi(), now: toyama(22, 0), areas: fakeAreas(FakeAreaSource()));
    await tester.tap(find.byKey(const ValueKey('find-field')));
    await tester.pumpAndSettle();
    await _type(tester, 'sogawa');
    await tester.tap(find.text('Sogawa'));
    await tester.pumpAndSettle();
    await _type(tester, 'nishi');
    await tester.tap(find.text('Nishicho'));
    await tester.pumpAndSettle();
    // Tonight's 24:10 loop counts as today's service day.
    expect(find.text('00:15 dep.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ride-return')));
    await tester.pumpAndSettle();
    // 総曲輪 → 西町: the loop does not go back that way.
    expect(find.textContaining('No bus goes directly'), findsOneWidget);
  });

  testWidgets('a stop\'s timetable: next buses with the next stop; search on from there', (tester) async {
    await pumpApp(tester, api: FakeApi(), now: toyama(8, 30), areas: fakeAreas(FakeAreaSource()));
    await tester.tap(find.byKey(const ValueKey('find-field')));
    await tester.pumpAndSettle();
    await _type(tester, 'toyama');
    expect(find.text('Toyama City · Toyama · 2 poles'), findsOneWidget);
    await tester.tap(find.byTooltip('Timetable'));
    await tester.pumpAndSettle();
    // The weekday east bus at 09:00 from pole 2, then the west loop.
    expect(find.text('09:00'), findsOneWidget);
    expect(find.text('Next stop: Kencho-mae · 30 min by the timetable'), findsOneWidget);
    expect(find.text('Next stop: Nishicho'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('find-from-here')));
    await tester.pumpAndSettle();
    expect(find.text('Getting on at “Toyama Station”: choose where you want to go'), findsOneWidget);
    await _type(tester, '病院');
    await tester.tap(find.text('Sogo Byoin-mae'));
    await tester.pumpAndSettle();
    expect(find.text('09:00 dep.'), findsOneWidget);
    expect(find.text('09:10 arr. Sogo Byoin-mae'), findsOneWidget);
  });

  testWidgets('Japanese: kanji with the reading, 時刻表 everywhere', (tester) async {
    await pumpApp(tester, api: FakeApi(), language: 'ja', now: toyama(10, 6), areas: fakeAreas(FakeAreaSource()));
    expect(find.text('どこへ行きますか？'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('find-field')));
    await tester.pumpAndSettle();
    await _type(tester, 'びょういん');
    expect(find.text('総合病院前'), findsOneWidget);
    expect(find.text('そうごうびょういんまえ'), findsOneWidget);
    await _type(tester, '総曲輪');
    await tester.tap(find.widgetWithText(ListTile, '総曲輪'));
    await tester.pumpAndSettle();
    await _type(tester, '西町');
    await tester.tap(find.widgetWithText(ListTile, '西町'));
    await tester.pumpAndSettle();
    expect(find.text('10:35 発'), findsOneWidget);
    expect(find.text('時刻表では あと29分'), findsOneWidget);
    expect(find.text('次は「グランドプラザ前」'), findsWidgets);
    await tester.scrollUntilVisible(find.text('GTFSデータリポジトリより、Buspilot が加工して作成。'), 200);
    expect(find.textContaining('時刻表: 富山市（CC0 1.0）、2026年10月4日時点。', findRichText: true), findsOneWidget);
    expect(find.text('GTFSデータリポジトリより、Buspilot が加工して作成。'), findsOneWidget);
  });

  testWidgets('settings: the timetable data page lists publishers, licences and dates', (tester) async {
    await pumpApp(tester, api: FakeApi(), now: toyama(10, 6), areas: fakeAreas(FakeAreaSource()));
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('area-data')), 100);
    await tester.tap(find.byKey(const ValueKey('area-data')));
    await tester.pumpAndSettle();
    expect(find.text('Toyama'), findsOneWidget);
    expect(find.text('Timetables for Apr 1, 2026 to Mar 31, 2027'), findsOneWidget);
    expect(find.textContaining('Licence: CC0 1.0'), findsOneWidget);
    expect(find.textContaining('As of Oct 4, 2026'), findsOneWidget);
    expect(find.textContaining('Timetable only'), findsOneWidget);
  });
}
