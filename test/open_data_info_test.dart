// Where an imported timetable comes from, behind the ⓘ (rider-app#134):
// one entry per operator, and the lines the ODPT guideline asks for.
import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/data/models.dart' show I18nText;
import 'package:buspilot_rider/src/l10n/app_localizations.dart';
import 'package:buspilot_rider/src/ui/find/open_data_info.dart';
import 'package:buspilot_rider/src/ui/theme.dart' show buildTheme;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// A second operator of [area], fetched from ODPT.
AreaOperator _odptOperator() => AreaOperator(
  id: '9000000000000-odptbus',
  name: const I18nText({'ja': 'オープンバス', 'en': 'Open Bus'}),
  timeZone: 'Asia/Tokyo',
  realtime: false,
  attribution: Attribution.fromJson({
    'publisherName': 'オープンバス株式会社',
    'licenceId': 'CC BY 4.0',
    'licenceUrl': 'https://creativecommons.org/licenses/by/4.0/',
    'asOf': '2026-11-01T00:00:00.000Z',
    'obtainedAt': '2026-12-01T06:30:00.000Z',
    'provider': odptProvider,
  }),
);

Future<void> _pumpSheet(WidgetTester tester, List<OpenDataEntry> entries, {String lang = 'en'}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      locale: Locale(lang),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: Scaffold(body: Center(child: OpenDataInfoButton(entries: entries))),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open-data-info')));
  await tester.pumpAndSettle();
}

/// Scrolls the sheet until [target] is built and visible.
Future<void> _scrollTo(WidgetTester tester, Finder target) => tester.scrollUntilVisible(
  target,
  100,
  scrollable: find.descendant(of: find.byKey(const ValueKey('open-data-sheet')), matching: find.byType(Scrollable)),
);

void main() {
  setUpAll(initTimeZones);

  group('attribution from the area file', () {
    test('per operator: the source and when Buspilot fetched it', () {
      final a = AreaData.fromJson(areaFile(odpt: true), version: 'v1').operators.single.attribution;
      expect(a.obtainedAt, DateTime.utc(2026, 10, 5, 3));
      expect(a.provider?.name.resolve('ja'), '公共交通オープンデータセンター');
      expect(a.provider?.url, 'https://www.odpt.org/');
      expect(a.provider?.licenceId, isNull);
      expect(a.provider?.isOdpt, isTrue);
      final g = AreaData.fromJson(areaFile(), version: 'v1').operators.single.attribution;
      expect(g.provider?.isOdpt, isFalse);
    });

    test('older files without them still read', () {
      final a = Attribution.fromJson({'publisherName': '富山市', 'licenceId': 'CC0 1.0'});
      expect(a.obtainedAt, isNull);
      expect(a.provider, isNull);
      expect(Attribution.fromJson({'provider': {'url': 'https://www.odpt.org/'}}).provider, isNull);
    });

    test('questions go to Buspilot by email', () {
      final uri = openDataContactUri('時刻表データについて');
      expect(uri.scheme, 'mailto');
      expect(uri.path, 'hello@buspilot.org');
      expect(Uri.decodeComponent(uri.query), 'subject=時刻表データについて');
    });

    test('only odpt.org counts as ODPT', () {
      bool odpt(String url) => DataSource(name: const I18nText({'en': 'x'}), url: url).isOdpt;
      expect(odpt('https://www.odpt.org/'), isTrue);
      expect(odpt('https://odpt.org'), isTrue);
      expect(odpt('https://notodpt.org/'), isFalse);
      expect(odpt('https://gtfs-data.jp/'), isFalse);
    });
  });

  testWidgets('one entry per operator; the ODPT one with its extra lines', (tester) async {
    final area = AreaData.fromJson(areaFile(), version: 'v1');
    final toyama = area.operators.single;
    final odpt = _odptOperator();
    // The same operator twice (two departures) is one entry.
    await _pumpSheet(tester, openDataEntries(area, [toyama, odpt, toyama]));

    expect(find.byKey(ValueKey('open-data-entry-${toyama.id}')), findsOneWidget);
    expect(find.text('Toyama City'), findsOneWidget);
    await _scrollTo(tester, find.byKey(ValueKey('open-data-entry-${odpt.id}')));
    expect(find.text('Open Bus'), findsOneWidget);

    final odptEntry = find.byKey(ValueKey('open-data-entry-${odpt.id}'));
    await _scrollTo(tester, find.descendant(of: odptEntry, matching: find.byKey(const ValueKey('open-data-odpt'))));
    Finder inOdpt(String text) => find.descendant(of: odptEntry, matching: find.text(text));
    expect(inOdpt('From the Public Transportation Open Data Center'), findsOneWidget);
    // 15:30 in Japan.
    expect(inOdpt('Fetched by Buspilot on Dec 1, 2026'), findsOneWidget);
    expect(
      find.descendant(of: odptEntry, matching: find.textContaining("may not be accurate or complete")),
      findsOneWidget,
    );
    // Only the ODPT entry has the ODPT lines.
    expect(find.byKey(const ValueKey('open-data-odpt')), findsOneWidget);

    // Questions go to Buspilot, never to the operators.
    await _scrollTo(tester, find.byKey(const ValueKey('open-data-contact')));
    expect(find.text('Questions about this data: hello@buspilot.org'), findsOneWidget);
    expect(find.byKey(const ValueKey('open-data-note')), findsOneWidget);
  });

  testWidgets('Japanese: the ODPT lines in plain words', (tester) async {
    final area = AreaData.fromJson(areaFile(odpt: true), version: 'v1');
    await _pumpSheet(tester, openDataEntries(area, area.operators), lang: 'ja');
    expect(find.text('時刻表データについて'), findsOneWidget);
    await _scrollTo(tester, find.byKey(const ValueKey('open-data-odpt')));
    expect(find.text('公共交通オープンデータセンターから入手'), findsOneWidget);
    expect(find.text('Buspilot が 2026年10月5日 に取得'), findsOneWidget);
    expect(find.textContaining('正確で完全とは限りません'), findsOneWidget);
    await _scrollTo(tester, find.byKey(const ValueKey('open-data-contact')));
    expect(find.text('このデータについてのお問い合わせ: hello@buspilot.org'), findsOneWidget);
  });

  testWidgets('a file from before per-operator sources: the area\'s source', (tester) async {
    final json = areaFile();
    final op = (json['operators'] as List).single as Map;
    (op['attribution'] as Map).remove('provider');
    final area = AreaData.fromJson(json, version: 'v1');
    await _pumpSheet(tester, openDataEntries(area, area.operators));
    await _scrollTo(tester, find.text('From the GTFS data repository'));
    expect(find.text('From the GTFS data repository'), findsOneWidget);
    expect(find.byKey(const ValueKey('open-data-odpt')), findsNothing);
  });
}
