// The bus marker labels drawn in code (brand README, Open items): the
// yamabuki "あと5分" label (App board) and the "+5分" delayed badge (Icons
// board), with the bus kept in the centre of the image.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:buspilot_rider/src/config.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:buspilot_rider/src/ui/bus_marker.dart';
import 'package:buspilot_rider/src/ui/theme.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

Future<ui.Image> _decode(List<int> bytes) async {
  final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
  return (await codec.getNextFrame()).image;
}

/// The colour of the pixel at ([x], [y]).
Future<Color> _pixel(ui.Image image, int x, int y) async {
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final i = (y * image.width + x) * 4;
  return Color.fromARGB(data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The brand font instead of the test font, so the dumped images
  // (BUS_MARKER_PNG) show the real text.
  setUpAll(() async {
    final loader = FontLoader(brandFontFamily)..addFont(rootBundle.load('assets/fonts/MPLUSRounded1c-Bold.ttf'));
    await loader.load();
  });

  testWidgets('the estimated bus (#80): hollow, the label under it, the bus in the centre', (tester) async {
    await tester.runAsync(() async {
      final plain = await _decode(await paintEstimatedBusMarker(colors: BuspilotColors.light, casing: Colors.white));
      expect(plain.width, plain.height);
      final cx = plain.width ~/ 2, cy = plain.height ~/ 2;
      // Hollow: the middle shows the map through it (semi-transparent),
      // unlike the live tile.
      expect((await _pixel(plain, cx, cy)).a, lessThan(0.8));
      final png = await paintEstimatedBusMarker(
        colors: BuspilotColors.light,
        casing: Colors.white,
        label: '時刻表での位置（目安）',
      );
      final out = Platform.environment['BUS_MARKER_PNG'];
      if (out != null) File('$out-estimate.png').writeAsBytesSync(png);
      final labelled = await _decode(png);
      // Taller (the label below), symmetric, so the centre stays the bus.
      expect(labelled.height, greaterThan(plain.height));
      expect(await _pixel(labelled, labelled.width ~/ 2, labelled.height ~/ 2), await _pixel(plain, cx, cy));
    });
  });

  testWidgets('the plain marker without labels keeps its size', (tester) async {
    await tester.runAsync(() async {
      final png = await paintBusMarker(markerAsset: 'assets/markers/bus-marker.png', colors: BuspilotColors.light);
      final image = await _decode(png);
      expect(image.width, 138);
      expect(image.height, 138);
    });
  });

  testWidgets('labels: ETA in yamabuki on the left, delay badge top right, bus in the centre', (tester) async {
    await tester.runAsync(() async {
      for (final colors in [BuspilotColors.light, BuspilotColors.dark]) {
        final png = await paintBusMarker(
          markerAsset: 'assets/markers/bus-marker.png',
          colors: colors,
          eta: 'あと5分',
          delay: '+5分',
        );
        final out = Platform.environment['BUS_MARKER_PNG'];
        if (out != null) File('$out-${colors == BuspilotColors.dark ? 'dark' : 'light'}.png').writeAsBytesSync(png);
        final image = await _decode(png);
        // Wider than the marker, and symmetric so the anchor is the bus.
        expect(image.width, greaterThan(138));
        expect(image.width.isEven, isTrue);
        // The centre is the bus tile's white dot (the stop in the symbol)
        // or the asagi tile: never a label colour.
        final centre = await _pixel(image, image.width ~/ 2, image.height ~/ 2);
        expect(centre, isNot(colors.accent));
        expect(centre, isNot(colors.delayed));
        // Left of the tile, on the centre line: the yamabuki label.
        var label = false;
        for (var x = 0; x < image.width ~/ 2 - 3 * 23 && !label; x += 3) {
          label = await _pixel(image, x, image.height ~/ 2) == colors.accent;
        }
        expect(label, isTrue);
        // Right of the tile, near the top: the delayed badge.
        var badge = false;
        for (var x = image.width ~/ 2 + 3 * 23; x < image.width && !badge; x += 3) {
          for (var y = 0; y < image.height ~/ 2 && !badge; y += 3) {
            badge = await _pixel(image, x, y) == colors.delayed;
          }
        }
        expect(badge, isTrue);
      }
    });
  });

  testWidgets('no-signal and arriving markers can carry labels too', (tester) async {
    await tester.runAsync(() async {
      final png = await paintBusMarker(
        markerAsset: 'assets/markers/bus-arriving.png',
        colors: BuspilotColors.light,
        delay: '+12 min',
      );
      final image = await _decode(png);
      expect(image.height, greaterThanOrEqualTo(168));
    });
  });

  test('dark maps only with a dark style URL', () async {
    final store = await freshStore();
    final light = AppState(api: FakeApi(), store: store, mapStyleUrl: 'light.json', mapStyleUrlDark: '');
    expect(light.maps.isDark(Brightness.dark), isFalse);
    expect(light.maps.styleFor(Brightness.dark, 'ja'), 'light.json');
    final both = AppState(api: FakeApi(), store: store, mapStyleUrl: 'light.json', mapStyleUrlDark: 'dark.json');
    expect(both.maps.isDark(Brightness.dark), isTrue);
    expect(both.maps.styleFor(Brightness.dark, 'ja'), 'dark.json');
    expect(both.maps.styleFor(Brightness.light, 'ja'), 'light.json');
    final none = AppState(api: FakeApi(), store: store, mapStyleUrl: '', mapStyleUrlDark: 'dark.json');
    expect(none.maps.isDark(Brightness.dark), isFalse, reason: 'no maps in this build');
  });

  test('Buspilot map style by language and theme', () async {
    final state = AppState(
      api: FakeApi(),
      store: await freshStore(),
      mapStyleUrl: AppConfig.buspilotMapStyle,
      mapStyleUrlDark: AppConfig.buspilotMapStyleDark,
    );
    const base = 'https://buspilot.org/maps/styles';
    expect(state.maps.styleFor(Brightness.light, 'ja'), '$base/buspilot-ja.json');
    expect(state.maps.styleFor(Brightness.dark, 'ja'), '$base/buspilot-ja-dark.json');
    expect(state.maps.styleFor(Brightness.light, 'en'), '$base/buspilot-en.json');
    expect(state.maps.styleFor(Brightness.dark, 'en'), '$base/buspilot-en-dark.json');
    // A language without its own map labels gets the English map.
    expect(state.maps.styleFor(Brightness.light, 'de'), '$base/buspilot-en.json');
  });

  test('builds use the Buspilot styles unless overridden for development', () {
    // Assumes `flutter test` without --dart-define (no MAP_STYLE_OVERRIDE).
    expect(AppConfig.mapStyleUrl, AppConfig.buspilotMapStyle);
    expect(AppConfig.mapStyleUrlDark, AppConfig.buspilotMapStyleDark);
  });

  testWidgets('first and last stop: label below the marker, marker in the centre', (tester) async {
    await tester.runAsync(() async {
      final png = await paintTerminalMarker(
        markerAsset: 'assets/markers/start.png',
        label: '始発',
        colors: BuspilotColors.light,
        casing: const Color(0xFFFFFFFF),
      );
      final image = await _decode(png.png);
      // Tight around marker and label: the marker at the top, the label below
      // it, no empty half above; the offset moves the image down so the
      // marker's centre is on the stop.
      expect(image.height, greaterThan(26 * 3));
      expect(png.offset.dx, 0);
      expect(png.offset.dy, greaterThan(0));
      final mx = image.width ~/ 2;
      final my = (image.height / 2 - png.offset.dy * 3).round();
      expect((my - 13 * 3).abs(), lessThanOrEqualTo(3));
      // The marker fill (text colour) just left of its centre.
      expect(await _pixel(image, mx - 3 * 9, my), BuspilotColors.light.text);
      // The label's halo/text below the marker.
      var found = false;
      for (var y = my + 14 * 3; y < image.height && !found; y++) {
        for (var x = 0; x < image.width && !found; x++) {
          if ((await _pixel(image, x, y)).a > 0) found = true;
        }
      }
      expect(found, isTrue);
    });
  });

  testWidgets('a label on the left moves the image right of the stop', (tester) async {
    await tester.runAsync(() async {
      final png = await paintTerminalMarker(
        markerAsset: 'assets/markers/destination.png',
        label: 'Destination',
        colors: BuspilotColors.light,
        casing: const Color(0xFFFFFFFF),
        side: LabelSide.left,
      );
      final image = await _decode(png.png);
      expect(image.height, 26 * 3);
      expect(png.offset.dy, 0);
      // The marker is at the right edge: the image centre is left of the stop.
      expect(png.offset.dx, lessThan(0));
      expect(image.width / 3 / 2 + png.offset.dx, closeTo(13, 0.5));
    });
  });

  testWidgets('the chevron in a given colour', (tester) async {
    await tester.runAsync(() async {
      final image = await _decode(await paintChevron(const Color(0xFF00777B)));
      expect(image.width, 18);
      // On the stroke at the tip (4.25, 3 dp) and empty at the open side.
      expect(await _pixel(image, 12, 9), const Color(0xFF00777B));
      expect((await _pixel(image, 2, 9)).a, 0);
    });
  });
}
