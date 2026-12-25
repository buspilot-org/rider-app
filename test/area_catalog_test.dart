// Imported timetables by ref from the area files (rider-app#127): the
// catalog, pushes, live paths and shapes.
import 'dart:convert';

import 'package:buspilot_rider/src/area/area_catalog.dart';
import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/push/push_alert.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/fake_push.dart';
import 'fakes/harness.dart';

AreaData _area() => AreaData.fromJson(jsonDecode(jsonEncode(areaFile())) as Json, version: 'v1');

/// What fetchCatalog returns while the server still has the imported rows
/// (until server#175): an Office route, the imported operator's rows by
/// id, and a follow, a notice and a join of it with their refs.
Json _raw() => {
  'operators': [
    {'id': 'op-office', 'name': {'en': 'School'}, 'source': 'office'},
    {'id': toyamaOpRow, 'name': {'ja': '富山市'}, 'source': 'import'},
  ],
  'routes': [
    {'id': 'r-office', 'operator_id': 'op-office', 'name': {'en': 'A'}, 'trip_pattern': const []},
    {'id': 'route-west', 'operator_id': toyamaOpRow, 'name': {'ja': '西'}, 'trip_pattern': const []},
  ],
  'calendars': [
    {'id': 'cal-office', 'operator_id': 'op-office'},
    {'id': 'toyama-cal-0', 'operator_id': toyamaOpRow},
  ],
  'subscriptions': [
    {
      'id': 'sub-1',
      'operator_id': toyamaOpRow,
      'scope': 'routes',
      'stop_id': 'stop-nishicho',
      'trip_id': null,
      'subscription_route': [
        {'route_id': 'route-west', 'route_ref': toyamaRef('route-west')},
      ],
      'stop': {'name': {'ja': '古い名前'}},
      'feed_key': toyamaOp,
      'stop_ref': toyamaRef('stop-nishicho'),
      'trip_ref': null,
    },
    {'id': 'sub-office', 'operator_id': 'op-office', 'scope': 'stop', 'stop_id': 's1', 'subscription_route': const []},
  ],
  'follow_notices': [
    {
      'id': 'n1',
      'operator_id': toyamaOpRow,
      'stop_id': null,
      'trip_id': null,
      'route_ids': const [],
      'nearby_stop_id': 'stop-grand',
      'feed_key': toyamaOp,
      'stop_ref': toyamaRef('stop-gone'),
      'trip_ref': null,
      'route_refs': [toyamaRef('route-west')],
      'nearby_stop_ref': toyamaRef('stop-grand'),
    },
  ],
  'public_routes': [toyamaRef('route-east')],
};

void main() {
  setUpAll(initTimeZones);

  group('the catalog from the area files', () {
    test('imported rows by ref: the database rows go, the routes come from the file', () {
      final json = withAreaTimetables(_raw(), AreaIndex([_area()]));
      expect([for (final o in json['operators'] as List) (o as Map)['id']], ['op-office', toyamaOp]);
      // The followed stop's route and the joined one, by ref, once each.
      expect([for (final r in json['routes'] as List) (r as Map)['id']], [
        'r-office',
        toyamaRef('route-east'),
        toyamaRef('route-west'),
      ]);
      final catalog = Catalog(json);
      final west = catalog.route(toyamaRef('route-west'))!;
      expect(west.operatorId, toyamaOp);
      final pattern = west.patterns.single;
      expect(pattern.direction, 0);
      // Named as the importer named them, for the direction picker.
      expect(pattern.name, '富山駅前 → 富山駅前');
      expect(catalog.route(toyamaRef('route-east'))!.patterns.single.name, '富山駅前 → 総合病院前');
      expect([for (final s in pattern.stops) s.stopId], [
        for (final id in ['stop-eki-1', 'stop-nishicho', 'stop-grand', 'stop-sogawa', 'stop-eki-2']) toyamaRef(id),
      ]);
      expect(pattern.stops[2].arrivalOffset, 420);
      expect(pattern.stops[2].departureOffset, 480);
      expect(pattern.trips.first.id, toyamaRef('trip-west-0'));
      expect(pattern.trips.first.headsign.resolve('en'), 'Toyama Station');
    });

    test('a follow, a notice and a join by their refs; Office ones as they are', () {
      final json = withAreaTimetables(_raw(), AreaIndex([_area()]));
      final subs = (json['subscriptions'] as List).cast<Json>();
      final sub = Subscription.fromJson(subs.first);
      expect(sub.operatorId, toyamaOp);
      expect(sub.stopId, toyamaRef('stop-nishicho'));
      expect(sub.routeIds, [toyamaRef('route-west')]);
      // The stop's name from the area file.
      expect(I18nText.fromJson((subs.first['stop'] as Map)['name']).resolve('ja'), '西町');
      expect(subs.last['operator_id'], 'op-office');
      expect(subs.last['stop_id'], 's1');

      final notice = (json['follow_notices'] as List).single as Map;
      expect(notice['operator_id'], toyamaOp);
      expect(notice['stop_id'], toyamaRef('stop-gone'));
      expect(notice['route_ids'], [toyamaRef('route-west')]);
      expect(notice['nearby_stop_id'], toyamaRef('stop-grand'));
      // The route at the nearby stop comes too, so it can be followed.
      expect(Catalog(json).route(toyamaRef('route-west')), isNotNull);

      expect(json['public_routes'], [toyamaRef('route-east')]);
    });

    test('calendars from the file, with their removed and added dates', () {
      final catalog = Catalog(withAreaTimetables(_raw(), AreaIndex([_area()])));
      final ids = {for (final c in catalog.json['calendars'] as List) (c as Map)['id'] as String};
      expect(ids, isNot(contains('toyama-cal-0')), reason: 'the database calendar is dropped');
      final daily = ServiceCalendar(
        (catalog.json['calendars'] as List).cast<Json>().firstWhere((c) => c['weekdays'] == 127),
      );
      expect(daily.operatorId, toyamaOp);
      expect(catalog.runsOn(daily, DateTime.utc(2026, 12, 28)), isTrue);
      expect(catalog.runsOn(daily, DateTime.utc(2026, 12, 31)), isFalse, reason: 'removed for New Year');
      final weekdays = ServiceCalendar(
        (catalog.json['calendars'] as List).cast<Json>().firstWhere((c) => c['weekdays'] == 31),
      );
      // 2026-11-28 is a Saturday, added.
      expect(catalog.runsOn(weekdays, DateTime.utc(2026, 11, 28)), isTrue);
      expect(catalog.runsOn(weekdays, DateTime.utc(2026, 12, 5)), isFalse);
    });

    test('without the area file yet: the follow by ref, no route of it', () {
      final json = withAreaTimetables(_raw(), AreaIndex(const []));
      // The database row of an operator no file covers stays; its route is
      // not followed by its ref (route-west ≠ the ref), so nothing shows twice.
      expect((json['routes'] as List).first, containsPair('id', 'r-office'));
      expect(Subscription.fromJson((json['subscriptions'] as List).first as Json).stopId, toyamaRef('stop-nishicho'));
    });

    test('a followed trip brings its route', () {
      final raw = _raw()
        ..['public_routes'] = const []
        ..['follow_notices'] = const []
        ..['subscriptions'] = [
          {
            'id': 'sub-trip',
            'operator_id': toyamaOpRow,
            'scope': 'trip',
            'stop_id': 'stop-kencho',
            'trip_id': 'trip-east-0',
            'subscription_route': const [],
            'feed_key': toyamaOp,
            'stop_ref': toyamaRef('stop-kencho'),
            'trip_ref': toyamaRef('trip-east-0'),
          },
        ];
      final json = withAreaTimetables(raw, AreaIndex([_area()]));
      expect([for (final r in json['routes'] as List) (r as Map)['id']], ['r-office', toyamaRef('route-east')]);
      expect(Subscription.fromJson((json['subscriptions'] as List).single as Json).tripId, toyamaRef('trip-east-0'));
    });

    test('a feed without a key yet: matched by row ids, its rows replaced once', () {
      // No feed key, no refs: the file has the row ids only.
      final file = jsonDecode(jsonEncode(areaFile())) as Json;
      for (final k in ['routes', 'stops', 'trips']) {
        for (final r in file[k] as List) {
          (r as Map).remove('ref');
        }
      }
      ((file['operators'] as List).first as Map).remove('feedKey');
      final area = AreaData.fromJson(file, version: 'v1');
      final raw = _raw()
        ..['public_routes'] = const []
        ..['follow_notices'] = const []
        ..['subscriptions'] = [
          {
            'id': 'sub-trip',
            'operator_id': toyamaOpRow,
            'scope': 'trip',
            'stop_id': 'stop-nishicho',
            'trip_id': 'trip-west-1',
            'subscription_route': const [],
            'feed_key': null,
            'stop_ref': null,
            'trip_ref': null,
          },
        ];
      final json = withAreaTimetables(raw, AreaIndex([area]));
      expect([for (final r in json['routes'] as List) (r as Map)['id']], ['r-office', 'route-west']);
      expect([for (final o in json['operators'] as List) (o as Map)['id']], ['op-office', toyamaOpRow]);
      final sub = Subscription.fromJson((json['subscriptions'] as List).single as Json);
      expect([sub.operatorId, sub.stopId, sub.tripId], [toyamaOpRow, 'stop-nishicho', 'trip-west-1']);
    });

    test('an operator no area file covers keeps its database rows', () {
      final json = withAreaTimetables(_raw(), AreaIndex(const []));
      expect([for (final o in json['operators'] as List) (o as Map)['id']], ['op-office', toyamaOpRow]);
    });

    test('isImportedId: refs and feed keys, not row ids', () {
      expect(isImportedId(toyamaRef('stop-nishicho')), isTrue);
      expect(isImportedId(toyamaOp), isTrue);
      expect(isImportedId('6f1c2a3e-0000-4000-8000-000000000001'), isFalse);
      expect(isImportedId('s1'), isFalse);
    });
  });

  group('shapes', () {
    const near = [LngLat(137.21, 36.69), LngLat(137.22, 36.70)];
    const far = [LngLat(137.30, 36.80), LngLat(137.31, 36.81)];

    test('of the pattern direction, the one closest to the stops', () {
      final shapes = [
        const RouteShape(directions: [1], line: near),
        const RouteShape(directions: [0], line: far),
        const RouteShape(directions: [0], line: near),
      ];
      expect(closestShape(shapes, 0, const [LngLat(137.211, 36.691)]), same(near));
      expect(closestShape(shapes, 1, const [LngLat(137.30, 36.80)]), same(near), reason: 'the only one of direction 1');
      // Direction unknown: all shapes are candidates.
      expect(closestShape(shapes, null, const [LngLat(137.30, 36.80)]), same(far));
      expect(closestShape(const [], 0, const []), isEmpty);
    });

    test('the engine endpoint: the ref encoded once more, 404 as none', () async {
      final ref = '$toyamaOp:A%2FB';
      final requested = <String>[];
      final engine = HttpEngineLive(
        baseUrl: 'https://engine.test',
        token: ({bool force = false}) async => 'token',
        client: MockClient((req) async {
          requested.add(req.url.path);
          final public = req.url.path.startsWith('/v1/public/');
          expect(req.headers.containsKey('Authorization'), !public, reason: 'the token only to the signed-in address');
          if (req.url.path.endsWith('unknown')) return http.Response('{}', 404);
          return http.Response(
            jsonEncode({
              'routeId': 'r',
              'ref': ref,
              'shapes': [
                {
                  'ref': '$toyamaOp:s1',
                  'directions': [0],
                  'coordinates': [
                    [137.2, 36.6],
                    [137.3, 36.7],
                  ],
                },
              ],
            }),
            200,
          );
        }),
      );
      final shapes = await engine.routeShapes(ref);
      expect(requested.single, '/v1/live/shapes/routes/1700000000000-toyamacity%3AA%252FB');
      expect(shapes.single.directions, [0]);
      expect(shapes.single.line.last.lat, 36.7);
      expect(await engine.routeShapes('unknown'), isEmpty);
    });

    test('live paths carry a ref as one segment', () {
      expect(LiveTarget.route('$toyamaOp:R 1/2').path, '/v1/live/routes/1700000000000-toyamacity%3AR%201%2F2');
      expect(LiveTarget.route('6f1c2a3e-0000-4000-8000-000000000001').path,
          '/v1/live/routes/6f1c2a3e-0000-4000-8000-000000000001');
    });
  });

  test('an imported stop alert names the route, stop and trip by ref', () {
    final alert = PushAlert.fromData({
      'v': '1',
      'type': 'stop_alert',
      'kind': 'approaching',
      'route_id': 'route-west',
      'pattern_id': 'p-uuid',
      'stop_id': 'stop-nishicho',
      'stop_sequence': '2',
      'trip_instance_id': '',
      'feed_key': toyamaOp,
      'route_ref': toyamaRef('route-west'),
      'stop_ref': toyamaRef('stop-nishicho'),
      'trip_ref': toyamaRef('trip-west-1'),
    })!;
    expect(alert.routeId, toyamaRef('route-west'));
    expect(alert.stopId, toyamaRef('stop-nishicho'));
    expect(alert.tripId, toyamaRef('trip-west-1'));
    expect(alert.patternId, isNull, reason: 'the app has no database patterns of imported routes');
    expect(alert.stopSequence, 2);
    // Office alerts: "" refs, the ids as before.
    final office = PushAlert.fromData({
      'v': '1',
      'type': 'stop_alert',
      'kind': 'arrived',
      'route_id': 'r1',
      'pattern_id': 'p1',
      'stop_id': 's1',
      'stop_sequence': '3',
      'route_ref': '',
      'stop_ref': '',
    })!;
    expect([office.routeId, office.patternId, office.stopId], ['r1', 'p1', 's1']);
    // No route known: by the stop ref.
    final stopOnly = PushAlert.fromData({
      'v': '1',
      'type': 'stop_alert',
      'kind': 'approaching',
      'route_ref': '',
      'stop_ref': toyamaRef('stop-nishicho'),
    })!;
    expect([stopOnly.routeId, stopOnly.stopId], [null, toyamaRef('stop-nishicho')]);
  });

  testWidgets('a tapped imported alert opens the route of its trip at the stop', (tester) async {
    final api = FakeApi();
    // A follow of 西町 on the west route, made by ref (follow_stop_ref).
    await api.createSubscription(
      Subscription(
        id: 'follow-west',
        operatorId: toyamaOp,
        stopId: toyamaRef('stop-nishicho'),
        routeIds: [toyamaRef('route-west')],
      ),
    );
    final push = FakePush();
    await pumpApp(
      tester,
      api: api,
      push: push,
      now: DateTime.utc(2026, 11, 23, 1),
      areas: fakeAreas(FakeAreaSource()),
    );
    push.opened.add(
      PushAlert.fromData({
        'v': '1',
        'type': 'stop_alert',
        'kind': 'approaching',
        'route_id': 'route-west',
        'pattern_id': 'p-uuid',
        'stop_id': 'stop-nishicho',
        'stop_sequence': '2',
        'route_ref': toyamaRef('route-west'),
        'stop_ref': toyamaRef('stop-nishicho'),
        'trip_ref': toyamaRef('trip-west-1'),
      })!,
    );
    await tester.pumpAndSettle();
    final screen = tester.widget<RouteScreen>(find.byType(RouteScreen));
    expect(screen.routeId, toyamaRef('route-west'));
    expect(screen.patternId, '${toyamaRef('route-west')}~0');
    expect(screen.highlightSequence, 2);
    expect(screen.tripId, toyamaRef('trip-west-1'), reason: 'the page opens on the bus of the alert');
  });
}
