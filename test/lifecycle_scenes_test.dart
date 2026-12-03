// Screenshot scenes for "live or timetable at a glance" (rider-app#79), the
// timetable route headline (#83) and the top of the route screen (#86-#88),
// in Japanese and English, with the
// brand font. Skipped in normal runs; to write the PNGs to docs/screenshots:
//
//   flutter test test/lifecycle_scenes_test.dart --dart-define=SCENES=true
import 'dart:io';
import 'dart:ui' as ui;

import 'package:buspilot_rider/src/app.dart';
import 'package:buspilot_rider/src/data/models.dart' show Json;
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

const _write = bool.fromEnvironment('SCENES');

/// 2026-11-23 (Monday) hh:mm in Kobe.
DateTime kobe(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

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

Json _sub(int seq) => {
  'id': 'sub-$seq',
  'operator_id': opId,
  'pattern_id': patternId,
  'stop_sequence': seq,
  'trigger': 'minutes',
  'trigger_value': 5,
  'notify_passed': false,
  'muted_until': null,
};

Future<void> _app(
  WidgetTester tester, {
  required String lang,
  required DateTime now,
  List<Json> instances = const [],
  List<int> follows = const [],
}) async {
  final api = FakeApi(joined: true, instances: instances);
  for (final s in follows) {
    api.subscriptions.add(_sub(s));
  }
  final state = AppState(
    api: api,
    store: await freshStore(language: lang),
    clock: () => now,
    phoneLanguage: () => lang,
    mapStyleUrl: '',
    mapStyleUrlDark: '',
  );
  await tester.pumpWidget(RepaintBoundary(key: const Key('scene'), child: RiderApp(state: state)));
  await tester.runAsync(state.start);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    initTimeZones();
    if (_write) await _loadFonts();
  });

  // The 07:30 trip on its way (live); the 08:10 trip has no trip instance
  // (timetable only).
  final live = [
    instance(
      id: 'ti-0730',
      tripId: trip0730,
      serviceDate: '2026-11-23',
      status: 'active',
      events: [
        event(1, 'departed', arrived: kobe(7, 30), departed: kobe(7, 31)),
        event(2, 'departed', arrived: kobe(7, 35), departed: kobe(7, 36)),
        event(4, 'upcoming', eta: kobe(7, 46)),
      ],
    ),
  ];

  for (final (lang, n) in [('ja', 0), ('en', 1)]) {
    final title = lang == 'ja' ? '朝便A' : 'Morning route A';

    testWidgets('scene: a live card and a timetable card ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: kobe(7, 40), instances: live, follows: [4, 1]);
      await _shoot(tester, '${90 + n}-live-and-timetable-$lang');
    });

    testWidgets('scene: the 時刻表 note ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: kobe(7, 40), instances: live, follows: [4, 1]);
      await tester.tap(find.byKey(const ValueKey('card-timetable')));
      await _shoot(tester, '${92 + n}-timetable-note-$lang');
    });

    testWidgets('scene: a timetable route, running ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: kobe(7, 41));
      await tester.tap(find.text(title));
      await _shoot(tester, '${94 + n}-timetable-running-$lang');
    });

    testWidgets('scene: a timetable route, the last trip is over ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: kobe(8, 40));
      await tester.tap(find.text(title));
      await _shoot(tester, '${96 + n}-timetable-over-$lang');
    });

    testWidgets('scene: the first stop, the live bus waiting ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(
        tester,
        lang: lang,
        now: kobe(8, 7),
        instances: [
          instance(
            id: 'ti-0810',
            tripId: trip0810,
            serviceDate: '2026-11-23',
            status: 'active',
            events: [event(1, 'arrived', arrived: kobe(8, 5))],
          ),
        ],
        follows: [1],
      );
      await _shoot(tester, '${98 + n}-first-stop-waiting-$lang');
    });

    testWidgets('scene: the last bus today by the timetable ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: kobe(10, 0), follows: [1, 6]);
      await _shoot(tester, '${100 + n}-last-bus-today-$lang');
    });

    // The top of the route screen (rider-app#86, #87, #88).
    testWidgets('scene: a live route, one line and one mark ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: kobe(7, 40), instances: live, follows: [4]);
      await tester.tap(find.text(title));
      await _shoot(tester, '${120 + n}-route-live-$lang');
    });

    testWidgets('scene: the trips sheet ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, lang: lang, now: kobe(7, 58));
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('other-trips')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trips-over')));
      await _shoot(tester, '${122 + n}-trips-sheet-$lang');
    });
  }
}
