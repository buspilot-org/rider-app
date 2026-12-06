// Screenshot scenes for public stop and route links (rider-app#36), in
// Japanese and English, rendered with the brand font. Skipped in normal
// runs; to write the PNGs to docs/screenshots:
//
//   flutter test test/public_link_scenes_test.dart --dart-define=SCENES=true
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:buspilot_rider/src/app.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';

const _write = bool.fromEnvironment('SCENES');

/// 2026-11-23 hh:mm in Kobe.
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
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await loader.load();
  }
}

/// A phone-sized screen (360 × 780 dp at 3×).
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

Future<AppState> _app(
  WidgetTester tester,
  FakeApi api, {
  required String lang,
  String platform = 'android',
  FakeEngine? engine,
  Stream<Uri>? links,
}) async {
  final state = AppState(
    api: api,
    store: await freshStore(language: lang),
    clock: () => mondayMorning,
    phoneLanguage: () => lang,
    platform: platform,
    engine: engine,
    mapStyleUrl: '',
        mapStyleUrlDark: '',
  );
  await tester.pumpWidget(
    RepaintBoundary(key: const Key('scene'), child: RiderApp(state: state, links: links)),
  );
  await tester.runAsync(state.start);
  await tester.pumpAndSettle();
  return state;
}

FakeApi _withBus() => FakeApi(
  instances: [
    instance(
      id: 'ti-0730',
      tripId: trip0730,
      serviceDate: '2026-11-23',
      status: 'active',
      events: [
        event(1, 'departed', arrived: kobe(7, 30), departed: kobe(7, 31)),
        event(2, 'departed', arrived: kobe(7, 37), departed: kobe(7, 38)),
        event(3, 'upcoming', eta: kobe(7, 46)),
      ],
    ),
  ],
);

void main() {
  setUpAll(() async {
    initTimeZones();
    if (_write) await _loadFonts();
  });

  for (final (lang, n) in [('ja', 0), ('en', 1)]) {
    testWidgets('scene: opened from a stop code ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      final links = StreamController<Uri>();
      await _app(tester, _withBus(), lang: lang, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/s/5f11dww?src=sheet-1'));
      await _shoot(tester, '${42 + n}-stop-link-$lang');
      await links.close();
    });

    testWidgets('scene: a code that no longer works ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      final links = StreamController<Uri>();
      final engine = FakeEngine()..endedLinks['5f11dww'] = opId;
      await _app(tester, FakeApi()..routePublic = false, lang: lang, engine: engine, links: links.stream);
      links.add(Uri.parse('https://buspilot.org/s/5f11dww'));
      await _shoot(tester, '${44 + n}-link-ended-$lang');
      await links.close();
    });

    testWidgets('scene: iOS first start, scan the code again ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, FakeApi(), lang: lang, platform: 'ios');
      await _shoot(tester, '${46 + n}-scan-again-ios-$lang');
    });

    for (final mode in ['light', 'dark']) {
      testWidgets('scene: screen colours in settings, $mode ($lang)', skip: !_write, (tester) async {
        _phone(tester);
        final state = await _app(tester, FakeApi(joined: true), lang: lang);
        await tester.runAsync(() => state.preferences.setThemeMode(mode == 'dark' ? ThemeMode.dark : ThemeMode.light));
        await tester.tap(find.byIcon(Icons.settings_outlined));
        await _shoot(tester, '${60 + n}-theme-$mode-$lang');
      });
    }

    testWidgets('scene: settings, routes from QR codes ($lang)', skip: !_write, (tester) async {
      _phone(tester);
      await _app(tester, FakeApi()..publicJoined = true, lang: lang);
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await _shoot(tester, '${48 + n}-settings-qr-routes-$lang');
    });
  }
}
