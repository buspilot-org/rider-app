// "Stops near you" (rider-app#68): the position is read on a tap, or on
// opening once location is allowed, and stays on the phone; the map then
// shows the rider (rider-app#180).
import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/area/area_nearby.dart';
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

/// 2026-11-23 (Monday) hh:mm in Toyama.
DateTime toyama(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

/// Next to pole 1 of 富山駅前.
const _nearStation = LngLat(137.2120, 36.6998);

class FakePosition implements PositionSource {
  FakePosition(this.answer, {this.isAllowed = false});

  final LngLat? answer;

  /// Location allowed before this screen.
  final bool isAllowed;
  int asked = 0;

  @override
  bool get available => true;

  @override
  Future<bool> allowed() async => isAllowed;

  @override
  Future<LngLat?> current() async {
    asked++;
    return answer;
  }
}

void main() {
  setUpAll(initTimeZones);

  group('nearest stops', () {
    final area = AreaData.fromJson(areaFile(), version: 'v1');

    test('distance and walking time', () {
      // About 111 m per 0.001° of latitude.
      expect(distanceMetres(const LngLat(137, 36), const LngLat(137, 36.001)), closeTo(111, 1));
      // 300 m straight: 390 m of street, 6 min at 75 m a minute.
      expect(walkMinutes(300), 6);
      expect(walkMinutes(0), 1);
    });

    test('one entry per stop name, nearest pole, nearest first, within 2 km', () {
      final near = nearestStops([area], _nearStation);
      expect(near.first.stop.name.ja, '富山駅前');
      expect(near.first.stop.poles, 2);
      expect(near.first.metres, lessThan(30));
      expect(near.where((n) => n.stop.name.ja == '富山駅前'), hasLength(1));
      expect([for (final n in near) n.metres], orderedEquals([...near.map((n) => n.metres)]..sort()));
      // Kanazawa is far from every stop of the file.
      expect(nearestStops([area], const LngLat(136.65, 36.56)), isEmpty);
      expect(nearestStops([area], _nearStation, limit: 2), hasLength(2));
    });

    test('the map shows the rider and their nearest stops (#180)', () {
      final near = nearestStops([area], _nearStation);
      final view = nearbyView(_nearStation, near);
      bool inside(LngLat p) =>
          p.lng >= view.sw.lng && p.lng <= view.ne.lng && p.lat >= view.sw.lat && p.lat <= view.ne.lat;
      expect(inside(_nearStation), isTrue);
      for (final n in near.where((n) => n.metres <= 1000).take(3)) {
        final poles = [for (final i in n.stop.stopIndexes) LngLat(area.stops[i].lon, area.stops[i].lat)];
        expect(poles.any(inside), isTrue, reason: n.stop.name.ja);
      }
      // Street level: neither a single street nor the whole town.
      final across = distanceMetres(view.sw, LngLat(view.ne.lng, view.sw.lat));
      expect(across, greaterThanOrEqualTo(399));
      expect(across, lessThan(2100));
    });

    test('no stop close by: just the rider, at least 400 m across (#180)', () {
      const far = LngLat(136.65, 36.56);
      final view = nearbyView(far, nearestStops([area], far));
      expect((view.sw.lat + view.ne.lat) / 2, closeTo(far.lat, 1e-9));
      expect((view.sw.lng + view.ne.lng) / 2, closeTo(far.lng, 1e-9));
      expect(distanceMetres(view.sw, LngLat(view.sw.lng, view.ne.lat)), closeTo(400, 1));
      expect(distanceMetres(view.sw, LngLat(view.ne.lng, view.sw.lat)), closeTo(400, 2));
    });

    test('same-name stops far apart are separate entries', () {
      final json = areaFile();
      final stops = (json['stops'] as List).cast<Map<String, dynamic>>();
      // A second 西町 1.1 km north of the first.
      stops.add({...stops[2], 'id': 'stop-nishicho-north', 'ref': toyamaRef('stop-nishicho-north'), 'lat': 36.6990});
      final a = AreaData.fromJson(json, version: 'v1');
      final near = nearestStops([a], _nearStation);
      final nishi = [for (final n in near) if (n.stop.name.ja == '西町') n];
      expect(nishi, hasLength(2));
      expect(nishi.first.stop.stopIndexes, hasLength(1));
      expect(nishi.first.stop.first.id, toyamaRef('stop-nishicho-north'));
    });
  });

  testWidgets('home → stops near you: a tap uses the position; a stop opens its buses', (tester) async {
    final position = FakePosition(_nearStation);
    await pumpApp(
      tester,
      api: FakeApi(),
      now: toyama(8, 30),
      areas: fakeAreas(FakeAreaSource()),
      position: position,
    );
    await tester.tap(find.byKey(const ValueKey('find-nearby')));
    await tester.pumpAndSettle();
    expect(find.text('Stops near you'), findsOneWidget);
    // Not allowed yet: nothing is asked by opening the screen.
    expect(position.asked, 0);

    // The tap goes straight to the system's question (#180).
    await tester.tap(find.byKey(const ValueKey('nearby-use-position')));
    await tester.pumpAndSettle();
    expect(position.asked, 1);
    expect(find.widgetWithText(ListTile, 'Toyama Station'), findsOneWidget);
    expect(find.text('20 m · about 1 min on foot · Toyama City'), findsOneWidget);
    // Where the stops shown come from: behind the ⓘ.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('open-data-info')), 200);
    expect(find.byKey(const ValueKey('open-data-info')), findsOneWidget);

    await tester.scrollUntilVisible(find.widgetWithText(ListTile, 'Toyama Station'), -200);
    await tester.tap(find.widgetWithText(ListTile, 'Toyama Station'));
    await tester.pumpAndSettle();
    expect(find.text('Next buses'), findsOneWidget);
    expect(find.text('09:00'), findsOneWidget);
  });

  testWidgets('position refused or unknown: said plainly, search still there', (tester) async {
    await pumpApp(
      tester,
      api: FakeApi(),
      language: 'ja',
      now: toyama(8, 30),
      areas: fakeAreas(FakeAreaSource()),
      position: FakePosition(null),
    );
    await tester.tap(find.byKey(const ValueKey('find-nearby')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nearby-use-position')));
    await tester.pumpAndSettle();
    expect(find.text('現在地が分かりません。地図で停留所を選ぶか、名前で探してください。現在地を使うには、端末の設定で Buspilot に位置情報を許可してください。'), findsOneWidget);
    expect(find.byKey(const ValueKey('nearby-search')), findsOneWidget);
  });

  testWidgets('location allowed before: the nearest stops show on opening, no tap (#180)', (tester) async {
    final position = FakePosition(_nearStation, isAllowed: true);
    await pumpApp(
      tester,
      api: FakeApi(),
      now: toyama(8, 30),
      areas: fakeAreas(FakeAreaSource()),
      position: position,
    );
    await tester.tap(find.byKey(const ValueKey('find-nearby')));
    await tester.pumpAndSettle();
    expect(position.asked, 1);
    expect(find.widgetWithText(ListTile, 'Toyama Station'), findsOneWidget);
    expect(find.byKey(const ValueKey('nearby-use-position')), findsNothing);
  });

  testWidgets('a build with neither map nor position has no nearby entry', (tester) async {
    await pumpApp(tester, api: FakeApi(), now: toyama(8, 30), areas: fakeAreas(FakeAreaSource()));
    expect(find.text('Where do you want to go?'), findsOneWidget);
    expect(find.byKey(const ValueKey('find-nearby')), findsNothing);
  });
}
