// The stop map (rider-app#74): what it draws, where it opens, and its search
// field. The map itself is a platform view, not rendered in tests.
import 'dart:async';

import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/area/area_nearby.dart';
import 'package:buspilot_rider/src/area/stop_map_data.dart';
import 'package:buspilot_rider/src/data/ewkb.dart' show LngLat;
import 'package:buspilot_rider/src/ui/find/stop_departures_screen.dart';
import 'package:buspilot_rider/src/ui/find/stop_map.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// A position that takes its time.
class _SlowPosition implements PositionSource {
  final fix = Completer<LngLat?>();
  @override
  bool get available => true;
  @override
  Future<bool> allowed() async => true;
  @override
  Future<LngLat?> current() => fix.future;
  @override
  double? get lastAccuracy => 10;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTimeZones);

  AreaData area([void Function(List<Map<String, dynamic>> stops)? change]) {
    final json = areaFile();
    final stops = (json['stops'] as List).cast<Map<String, dynamic>>().toList();
    change?.call(stops);
    return AreaData.fromJson({...json, 'stops': stops}, version: 'v1');
  }

  List<Map> features(Map<String, dynamic> collection) => (collection['features'] as List).cast<Map>();

  group('what is drawn', () {
    test('one marker for a stop with two poles, both poles close up; every id leads to its stop', () {
      final a = area();
      final data = StopMapData([a], 'ja');
      expect(features(data.places), hasLength(6));
      expect(features(data.poles), hasLength(7));
      final station = features(data.places).firstWhere((f) => f['properties']['name'] == '富山駅前');
      expect(station['properties']['poles'], 2);
      final [lon, lat] = (station['geometry']['coordinates'] as List).cast<double>();
      expect(lon, closeTo((137.212183 + 137.211775) / 2, 1e-9));
      expect(lat, closeTo((36.699941 + 36.699752) / 2, 1e-9));
      for (final f in [...features(data.places), ...features(data.poles)]) {
        final stop = data.stop(f['id'] as String)!;
        expect((f['properties']['name'] as String).split('\n').first, stop.name.ja);
      }
      expect(data.stop('123'), isNull);
    });

    test('names in the language of the app; the pole where the timetable names it', () {
      final a = area((stops) => stops[0] = {...stops[0], 'platform': '3番のりば'});
      expect(
        [
          for (final f in features(StopMapData([a], 'ja').poles).take(2)) f['properties']['name'],
        ],
        ['富山駅前\n3番のりば', '富山駅前'],
      );
      expect(features(StopMapData([a], 'en').places).first['properties']['name'], 'Toyama Station');
    });
  });

  group('where it opens', () {
    test('the prefecture, without the far stops of its highway buses', () {
      final a = area((stops) {
        final base = stops.last;
        for (var i = 0; i < 60; i++) {
          stops.add({
            ...base,
            'id': 'x$i',
            'ref': toyamaRef('x$i'),
            'lon': 137.0 + i * 0.01,
            'lat': 36.5 + (i % 10) * 0.05,
          });
        }
        stops.add({...base, 'id': 'tokyo', 'ref': toyamaRef('tokyo'), 'lon': 139.767, 'lat': 35.681});
      });
      final view = viewOfArea(a, width: 390, height: 420);
      expect(view.centre.lng, closeTo(137.29, 0.05));
      expect(view.centre.lat, closeTo(36.72, 0.05));
      expect(view.zoom, inInclusiveRange(8.5, 10));
      // A larger map shows it larger.
      expect(viewOfArea(a, width: 780, height: 840).zoom, closeTo(view.zoom + 1, 1e-6));
      // One stop only: not closer than a town.
      expect(viewOfArea(area((s) => s.removeRange(1, s.length)), width: 390, height: 420).zoom, 14);
    });

    test('the last view: kept as text, refused when broken or in a removed prefecture', () {
      const view = (centre: LngLat(137.2137, 36.7013), zoom: 13.5);
      final again = decodeView(encodeView(view))!;
      expect((again.centre.lng, again.centre.lat, again.zoom), (137.2137, 36.7013, 13.5));
      for (final bad in [null, '', '1,2', 'a,b,c', '137,36,NaN', '999,36,10']) {
        expect(decodeView(bad), isNull);
      }
      expect(viewInAreas(view, [area()]), isTrue);
      expect(viewInAreas((centre: const LngLat(135.19, 34.69), zoom: 12), [area()]), isFalse);
      expect(viewInAreas(view, const []), isFalse);
    });
  });

  group('on the screen', () {
    Future<void> open(WidgetTester tester, {String? view, PositionSource position = const NoPositionSource()}) async {
      // The platform view answers nothing.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        (call) async => switch (call.method) {
          'create' => 0,
          'resize' => {'width': call.arguments['width'], 'height': call.arguments['height']},
          _ => null,
        },
      );
      final store = await freshStore();
      if (view != null) await store.setStopMapView(view);
      await pumpApp(
        tester,
        api: FakeApi(),
        store: store,
        areas: fakeAreas(FakeAreaSource()),
        position: position,
        mapStyleUrl: 'https://tiles.example/style.json',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('find-nearby')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('find-nearby')));
      await tester.pumpAndSettle();
    }

    CameraPosition camera(WidgetTester tester) =>
        tester.widget<MapLibreMap>(find.byType(MapLibreMap)).initialCameraPosition!;

    testWidgets('opens on the prefecture, or where the rider last looked', (tester) async {
      await open(tester);
      expect(camera(tester).target.latitude, closeTo(36.695, 0.01));
      await tester.pumpWidget(const SizedBox());
      await open(tester, view: '137.2500,36.7200,15.0000');
      expect(camera(tester).target, const LatLng(36.72, 137.25));
      expect(camera(tester).zoom, 15);
      await tester.pumpWidget(const SizedBox());
      await open(tester, view: '135.1900,34.6900,15.0000');
      expect(camera(tester).target.latitude, closeTo(36.695, 0.01), reason: 'no timetables there any more');
    });

    testWidgets('the field finds a stop, the map gets the room, the card opens its buses', (tester) async {
      await open(tester);
      expect(find.text('Tap a stop on the map to see its next buses.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('stop-map-query')));
      await tester.pumpAndSettle();
      expect(find.text('Tap a stop on the map to see its next buses.'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('stop-map-query')), 'xyz');
      await tester.pumpAndSettle();
      expect(find.text('No stop matches “xyz”.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('stop-map-query')), 'nishi');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Nishicho'));
      await tester.pumpAndSettle();

      expect(find.text('Tap a stop on the map to see its next buses.'), findsOneWidget);
      final card = find.byKey(const ValueKey('stop-map-selected'));
      expect(find.descendant(of: card, matching: find.text('Nishicho')), findsOneWidget);
      final map = tester.getRect(find.byType(StopMap));
      expect(tester.getRect(card).bottom, closeTo(map.bottom - 40, 1));
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byType(StopDeparturesScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: card, matching: find.byIcon(Icons.close)));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
    });

    testWidgets('a small phone with large text: nothing runs over', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester);
      await tester.enterText(find.byKey(const ValueKey('stop-map-query')), 'o');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the position comes while the rider types: nothing typed is lost, the list comes after', (
      tester,
    ) async {
      final position = _SlowPosition();
      await open(tester, position: position);
      final field = find.byKey(const ValueKey('stop-map-query'));
      await tester.enterText(field, 'nishi');
      await tester.pumpAndSettle();
      position.fix.complete(const LngLat(137.2137, 36.7013));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, 'nishi');
      await tester.tap(find.widgetWithText(ListTile, 'Nishicho'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stop-map-selected')), findsOneWidget);
      expect(find.byIcon(Icons.signpost_outlined), findsWidgets);
    });

    testWidgets('the search key of the keyboard keeps what was found', (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const ValueKey('stop-map-query')), 'nishi');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Nishicho'), findsOneWidget);
    });

    for (final (size, scale) in [
      (const Size(667, 375), 1.0),
      (const Size(844, 390), 1.0),
      (const Size(320, 568), 2.0),
      (const Size(375, 667), 2.0),
      (const Size(390, 844), 3.0),
    ]) {
      for (final located in [false, true]) {
        testWidgets('the card fits: $size, text ×$scale, ${located ? 'with' : 'no'} position', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final position = _SlowPosition()..fix.complete(const LngLat(137.2137, 36.7013));
          await open(tester, position: located ? position : const NoPositionSource());
          await tester.enterText(find.byKey(const ValueKey('stop-map-query')), 'nishi');
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(ListTile, 'Nishicho'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(find.byIcon(Icons.close));
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('stop-map-query')).hitTestable(), findsOneWidget);
        });
      }
    }
  });
}
