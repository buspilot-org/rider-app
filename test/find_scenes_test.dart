// Screenshot scenes for "find a bus" (rider-app#68), in Japanese and
// English, rendered with the brand font from the test area file (modelled on
// Toyama's まいどはやバス). Skipped in normal runs; to write the PNGs to
// docs/screenshots:
//
//   flutter test test/find_scenes_test.dart --dart-define=SCENES=true
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:buspilot_rider/src/app.dart';
import 'package:buspilot_rider/src/area/area_nearby.dart';
import 'package:buspilot_rider/src/area/area_service.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/fake_engine.dart';
import 'fakes/fake_listed.dart';
import 'fakes/harness.dart';
import 'publisher_live_test.dart' show nishicho, run, topic, west;

const _write = bool.fromEnvironment('SCENES');

/// 2026-11-23 (Monday) hh:mm in Toyama.
DateTime toyama(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

Future<void> _loadFonts() async {
  final brand = FontLoader('M PLUS Rounded 1c');
  for (final w in ['Medium', 'Bold', 'ExtraBold']) {
    brand.addFont(rootBundle.load('assets/fonts/MPLUSRounded1c-$w.ttf'));
  }
  await brand.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/share/flutter';
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await loader.load();
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _shoot(WidgetTester tester, String name) async {
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('scene')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('docs/screenshots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _app(WidgetTester tester, {required String lang, DateTime? now, PositionSource? position, Areas? areas, FakeEngine? engine, FakeApi? api}) async {
  final state = AppState(
    api: api ?? FakeApi(),
    store: await freshStore(language: lang),
    clock: () => now ?? toyama(10, 6),
    phoneLanguage: () => lang,
    mapStyleUrl: '',
    mapStyleUrlDark: '',
    areas: areas ?? fakeAreas(FakeAreaSource()),
    position: position ?? const NoPositionSource(),
    engine: engine,
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('scene'),
      child: RiderApp(state: state),
    ),
  );
  await tester.runAsync(state.start);
  await tester.pumpAndSettle();
}

Future<void> _search(WidgetTester tester, String q) async {
  await tester.enterText(find.byKey(const ValueKey('find-query')), q);
  await tester.pumpAndSettle();
  // The keyboard is not part of the scene.
  FocusManager.instance.primaryFocus?.unfocus();
}

void main() {
  setUpAll(() async {
    initTimeZones();
    if (_write) await _loadFonts();
  });

  for (final (lang, n) in [('ja', 0), ('en', 1)]) {
    final ja = lang == 'ja';

    testWidgets('scene: home with the question ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang);
      await _shoot(tester, '${70 + n}-find-home-$lang');
    });

    testWidgets('scene: search by reading ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang);
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await _search(tester, ja ? 'とやま' : 'toyama');
      await _shoot(tester, '${72 + n}-find-search-$lang');
    });

    Future<void> toResults(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await _search(tester, ja ? '総曲輪' : 'sogawa');
      await tester.tap(find.widgetWithText(ListTile, ja ? '総曲輪' : 'Sogawa'));
      await tester.pumpAndSettle();
      await _search(tester, ja ? 'にしちょう' : 'nishi');
      await tester.tap(find.widgetWithText(ListTile, ja ? '西町' : 'Nishicho'));
      await tester.pumpAndSettle();
    }

    testWidgets('scene: the next direct bus ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang);
      await toResults(tester);
      await _shoot(tester, '${74 + n}-find-results-$lang');
    });

    testWidgets('scene: a bus of a listed operator, planned, late, and an alert ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      final engine = FakeEngine();
      await _app(tester, lang: lang, now: toyama(7, 20), areas: areasWithListed(FakeListedSource()), engine: engine);
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      for (final name in ja ? const ['三宮', '新神戸駅'] : const ['Sannomiya', 'Shin-Kobe Station']) {
        await _search(tester, name);
        await tester.tap(find.widgetWithText(ListTile, name));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(ja ? '07:30 発' : '07:30 dep.'));
      await _shoot(tester, '${130 + n}-found-bus-planned-$lang');
      engine.streams.last.add(LiveStreamData([listedView(lateS: 360)], topic: 'route:$routeId'));
      await _shoot(tester, '${132 + n}-found-bus-late-$lang');
      await tester.tap(find.byKey(const ValueKey('ride-follow')));
      await _shoot(tester, '${134 + n}-found-bus-alert-$lang');
    });

    testWidgets('scene: a notice of the bus company, on home, the route and at the stop ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      final engine = FakeEngine(), api = FakeApi();
      await api.createSubscription(Subscription(id: 'f', operatorId: toyamaOp, stopId: nishicho, routeIds: [west]));
      await _app(tester, lang: lang, now: toyama(10, 28), areas: fakeAreas(FakeAreaSource(realtime: true)), engine: engine, api: api);
      final notice = <String, Object?>{
        'id': 'n',
        'title': {'ja': '年末年始の運休について'},
        'body': {'ja': '12月29日から1月3日まで、全便運休となります。1月4日から通常どおり運行します。'},
        'url': {'ja': 'https://www.example.jp/news'},
        'endsAt': toyama(23, 0).toIso8601String(),
        'routeIds': [west],
      };
      engine.stops[nishicho] = [];
      engine.notices[nishicho] = [notice];
      engine.streams.last.add(topicEvent('route', {'v': 1, 'topic': topic, 'trips': [run(status: 'planned')], 'notices': [notice]})!);
      await _shoot(tester, '${140 + n}-notice-home-$lang');
      await tester.tap(find.byKey(const ValueKey('card-notice')));
      await _shoot(tester, '${142 + n}-notice-route-$lang');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('follow-summary')));
      await _shoot(tester, '${144 + n}-notice-stop-$lang');
    });

    testWidgets('scene: where the timetable comes from ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang);
      await toResults(tester);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('open-data-info')), 200);
      await tester.tap(find.byKey(const ValueKey('open-data-info')));
      await _shoot(tester, '${124 + n}-open-data-$lang');
    });

    testWidgets('scene: the bus in full ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang);
      await toResults(tester);
      await tester.tap(find.text(ja ? '10:35 発' : '10:35 dep.'));
      await _shoot(tester, '${76 + n}-find-detail-$lang');
    });

    testWidgets('scene: a stop\'s timetable ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: toyama(8, 30));
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await _search(tester, ja ? '富山駅' : 'toyama');
      await tester.tap(find.byIcon(Icons.schedule).first);
      await _shoot(tester, '${78 + n}-find-stop-$lang');
    });

    testWidgets('scene: timetable data ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang);
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('area-data')), 100);
      await tester.tap(find.byKey(const ValueKey('area-data')));
      await _shoot(tester, '${80 + n}-find-data-$lang');
    });

    testWidgets('scene: one change when no bus goes directly ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: toyama(10, 0));
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await _search(tester, ja ? 'にしちょう' : 'nishi');
      await tester.tap(find.widgetWithText(ListTile, ja ? '西町' : 'Nishicho'));
      await tester.pumpAndSettle();
      await _search(tester, ja ? '総曲輪' : 'sogawa');
      await tester.tap(find.widgetWithText(ListTile, ja ? '総曲輪' : 'Sogawa'));
      await _shoot(tester, '${82 + n}-find-change-$lang');
    });

    Future<void> toFollow(WidgetTester tester) async {
      await toResults(tester);
      await tester.tap(find.text(ja ? '10:35 発' : '10:35 dep.'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ride-follow')));
      await tester.pumpAndSettle();
    }

    testWidgets('scene: notify me for this bus ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang);
      await toFollow(tester);
      await _shoot(tester, '${84 + n}-find-follow-$lang');
    });

    testWidgets('scene: the followed bus on home, by the timetable ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang);
      await toFollow(tester);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('find-follow-save')), 200);
      await tester.tap(find.byKey(const ValueKey('find-follow-save')));
      await tester.pumpAndSettle();
      tester.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
      await tester.pumpAndSettle();
      // Past the snack bar.
      await tester.pump(const Duration(seconds: 5));
      await _shoot(tester, '${86 + n}-find-home-follow-$lang');
    });

    testWidgets('scene: stops near you ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: toyama(8, 30), position: _Here());
      await tester.tap(find.byKey(const ValueKey('find-nearby')));
      await tester.pumpAndSettle();
      // Location allowed: the stops show on opening (#180).
      await _shoot(tester, '${88 + n}-find-nearby-$lang');
    });

    testWidgets('scene: pick the prefectures ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, areas: fakeAreas(_ManyAreas(), chosen: null));
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('area-jp-16')));
      await _shoot(tester, '${126 + n}-find-prefectures-$lang');
    });
  }
}

/// Next to 富山駅前, for the nearby scene.
class _Here implements PositionSource {
  @override
  bool get available => true;

  @override
  Future<bool> allowed() async => true;

  @override
  double? get lastAccuracy => 20;

  @override
  Future<LngLat?> current() async => const LngLat(137.2120, 36.6998);
}

/// A catalogue with some prefectures, for the list.
class _ManyAreas extends FakeAreaSource {
  @override
  Future<CatalogueAnswer> fetchCatalogue({String? etag}) async {
    final json = catalogue();
    final base = (json['areas'] as List).first as Json;
    const areas = [
      ('jp-05', '秋田県', 'Akita', 110000),
      ('jp-10', '群馬県', 'Gunma', 240000),
      ('jp-16', '富山県', 'Toyama', 230000),
      ('jp-17', '石川県', 'Ishikawa', 180000),
      ('jp-21', '岐阜県', 'Gifu', 410000),
      ('jp-28', '兵庫県', 'Hyogo', 520000),
      ('jp-33', '岡山県', 'Okayama', 390000),
    ];
    json['areas'] = [
      for (final (id, ja, en, bytes) in areas)
        {
          ...base,
          'id': id,
          'name': {'ja': ja, 'en': en},
          'bytes': bytes,
          if (id != 'jp-16') 'operators': const <Json>[],
        },
    ];
    return (body: jsonEncode(json), etag: null);
  }
}
