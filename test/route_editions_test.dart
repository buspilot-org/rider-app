// A line whose timetable editions are routes of their own (rider-app#233):
// ids with the date of the edition, both editions in the publisher's file.
import 'dart:convert';
import 'dart:typed_data';

import 'package:buspilot_rider/src/area/area_catalog.dart';
import 'package:buspilot_rider/src/area/area_data.dart';
import 'package:buspilot_rider/src/area/area_editions.dart';
import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/public_link.dart';
import 'package:buspilot_rider/src/data/route_editions.dart';
import 'package:buspilot_rider/src/ui/alert_settings_screen.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/harness.dart';

typedef _R = ({String id, String name, List<int> stops, String from, String to, int weekdays});

_R _route(String id, String from, String to, {String name = 'C9-5', List<int> stops = const [1, 5, 6], int weekdays = 127}) =>
    (id: id, name: name, stops: stops, from: from, to: to, weekdays: weekdays);

final _dec = _route('L1_20261202', '2026-12-02', '2026-12-28');
final _jan = _route('L1_20261229', '2026-12-29', '2027-04-01');

/// The test area with [routes] only, one trip a day at 9:00 each.
Json _file(List<_R> routes) => {
  ...areaFile(),
  'routes': [
    for (final r in routes) {'id': r.id, 'ref': toyamaRef(r.id), 'op': 0, 'gtfsId': r.id, 'name': {'ja': r.name}, 'type': 3},
  ],
  'patterns': [
    for (final (i, r) in routes.indexed)
      {
        'route': i,
        'stops': r.stops,
        'times': [for (var s = 0; s < r.stops.length; s++) ...[s * 300, s * 300]],
      },
  ],
  'calendars': [
    for (final r in routes) {'op': 0, 'weekdays': r.weekdays, 'start': r.from, 'end': r.to},
  ],
  'trips': [
    for (final (i, r) in routes.indexed)
      {'id': 't-${r.id}', 'ref': toyamaRef('t-${r.id}'), 'gtfsId': 't-${r.id}', 'pattern': i, 'calendar': i, 'start': 32400},
  ],
};

class _Source extends FakeAreaSource {
  _Source(this.routes);
  final List<_R> routes;

  @override
  Future<Uint8List> fetchAreaFile(String url) async => utf8.encode(jsonEncode(_file(routes)));
}

AreaIndex _index(List<_R> routes) =>
    AreaIndex([AreaData.fromJson(jsonDecode(jsonEncode(_file(routes))) as Json, version: 'v1')]);

/// The editions of the line of route [id], without the feed key.
List<String> _editions(List<_R> routes, String id) => [
  for (final e in _index(routes).editionsOf(toyamaRef(id))) toyamaRow(e.routeId),
];

/// Noon in Japan on [day].
DateTime _noon(String day) => DateTime.parse('${day}T03:00:00Z');

Subscription _follow(List<String> routes) => Subscription(
  id: 'follow-1',
  operatorId: toyamaOp,
  stopId: toyamaRef('stop-kencho'),
  routeIds: [for (final r in routes) toyamaRef(r)],
);

void main() {
  setUpAll(initTimeZones);

  group('editions of a line in the area file', () {
    test('the same name and stops, days that follow each other', () {
      expect(_editions([_dec, _jan], _dec.id), [_dec.id, _jan.id]);
      expect(_editions([_jan, _dec], _jan.id), [_dec.id, _jan.id]);
      expect(_editions([_dec], _dec.id), isEmpty);
    });

    test('over the year-end, by the days buses really run', () {
      final year = _route('L1_20261229', '2026-12-29', '2027-01-03');
      final next = _route('L1_20270104', '2027-01-04', '2027-04-01');
      expect(_editions([next, _dec, year], year.id), [_dec.id, year.id, next.id]);
      // Weekdays until Friday the 25th, though its calendar ends on Sunday.
      final weekdays = _route('A', '2026-12-01', '2026-12-27', weekdays: 31);
      expect(_editions([weekdays, _route('B', '2026-12-26', '2027-03-31')], 'A'), ['A', 'B']);
    });

    test('not another name, other stops, the same days, or much later', () {
      for (final other in [
        _route('X', '2026-12-29', '2027-04-01', name: 'C9-4'),
        _route('X', '2026-12-29', '2027-04-01', stops: [1, 6]),
        _route('X', '2026-12-29', '2027-04-01', stops: [6, 5, 1]),
        _route('X', '2026-12-28', '2027-04-01'),
        _route('X', '2027-02-01', '2027-04-01'),
      ]) {
        expect(_editions([_dec, other], _dec.id), isEmpty, reason: '$other');
      }
    });

    test('parallel routes of one name by their ids; never a guess', () {
      final dec2 = _route('L2_20261202', '2026-12-02', '2026-12-28');
      final jan2 = _route('L2_20261229', '2026-12-29', '2027-04-01');
      expect(_editions([_dec, dec2, _jan, jan2], dec2.id), [dec2.id, jan2.id]);
      expect(_editions([_dec, dec2, _jan, jan2], _jan.id), [_dec.id, _jan.id]);
      final x = _route('X', '2026-12-29', '2027-04-01');
      final y = _route('Y', '2026-12-29', '2027-04-01');
      expect(_editions([_dec, x, y], _dec.id), isEmpty);
      expect(undatedId('a_120261229'), 'a_120261229');
    });
  });

  group('in the catalog', () {
    Catalog catalog(List<_R> routes, {List<String> joined = const []}) => Catalog(
      withAreaTimetables({'public_routes': [for (final r in joined) toyamaRef(r)]}, _index(routes)),
    );

    test('a route added from a link comes with its other editions, shown once', () {
      final c = catalog([_dec, _jan], joined: [_dec.id]);
      expect([for (final r in c.routes) toyamaRow(r.id)], [_dec.id, _jan.id]);
      List<String> shown(String day) => [for (final r in c.eachLineOnce(c.routes, _noon(day))) toyamaRow(r.id)];
      expect(shown('2026-12-28'), [_dec.id]);
      expect(shown('2026-12-29'), [_jan.id]);
      expect(shown('2026-12-01'), [_dec.id], reason: 'before the first');
      expect(shown('2027-05-01'), [_jan.id], reason: 'after the last');
      expect(c.editionToday(toyamaRef(_dec.id), _noon('2026-12-30')), toyamaRef(_jan.id));
    });

    test('between two editions the next one', () {
      final next = _route('L1_20270104', '2027-01-04', '2027-04-01');
      final c = catalog([_dec, next], joined: [_dec.id]);
      expect(c.editionToday(toyamaRef(_dec.id), _noon('2027-01-01')), toyamaRef(next.id));
      expect([for (final r in c.eachLineOnce(c.routes, _noon('2027-01-01'))) toyamaRow(r.id)], [next.id]);
    });

    test('routes that run at the same time stay two', () {
      final other = _route('X', '2026-12-02', '2027-04-01');
      final c = catalog([_dec, other], joined: [_dec.id, other.id]);
      expect(c.eachLineOnce(c.routes, _noon('2026-12-20')), hasLength(2));
    });

    test('a follow covers the editions that are not over', () {
      final c = catalog([_dec, _jan], joined: [_dec.id]);
      List<String> follow(String day) => [for (final r in c.routesToFollow([toyamaRef(_jan.id)], _noon(day))) toyamaRow(r)];
      expect(follow('2026-12-20').toSet(), {_dec.id, _jan.id});
      expect(follow('2026-12-29'), [_jan.id]);
    });
  });

  testWidgets('home shows the line once and opens the edition of today', (tester) async {
    final api = FakeApi();
    await api.createSubscription(_follow([_dec.id, _jan.id]));
    await pumpApp(tester, api: api, now: _noon('2026-12-29'), areas: fakeAreas(_Source([_dec, _jan])));
    // The line below the followed stop names it once too.
    expect(find.textContaining('C9-5, C9-5'), findsNothing);
    final tile = find.widgetWithText(ListTile, 'C9-5');
    await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    expect(tile, findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<RouteScreen>(find.byType(RouteScreen)).routeId, toyamaRef(_jan.id));
  });

  testWidgets('a follow of both editions is one route in its settings, and stays as it is', (tester) async {
    final api = FakeApi();
    await api.createSubscription(_follow([_dec.id, _jan.id]));
    final state = await pumpApp(tester, api: api, now: _noon('2026-12-20'), areas: fakeAreas(_Source([_dec, _jan])));
    final before = api.calls.length;
    tester.state<NavigatorState>(find.byType(Navigator).first).push(
      MaterialPageRoute<void>(builder: (_) => AlertSettingsScreen(subscription: state.catalog.subscriptions.single)),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('follow-more')));
    await tester.tap(find.byKey(const Key('follow-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('buses-route')), findsOneWidget);
    expect(find.byKey(const Key('buses-some')), findsNothing, reason: 'one line stops here');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    final sub = state.catalog.subscriptions.single;
    expect(sub.id, 'follow-1', reason: 'not replaced');
    expect(sub.routeIds.toSet(), {toyamaRef(_dec.id), toyamaRef(_jan.id)});
    expect(api.calls.skip(before).where((c) => c.startsWith('create')), isEmpty);
  });

  testWidgets('a link to the earlier edition opens the one of today, and Remove takes the line off', (tester) async {
    final api = FakeApi();
    api.importedCodes['r5hn21b'] = PublicTarget(
      kind: 'route',
      id: toyamaRef(_dec.id),
      operatorId: toyamaOp,
      routeIds: [toyamaRef(_dec.id)],
    );
    final state = await pumpApp(tester, api: api, now: _noon('2026-12-30'), areas: fakeAreas(_Source([_dec, _jan])));
    final opened = await tester.runAsync(
      () => state.links.open(const PublicLink(PublicLinkKind.route, 'r5hn21b')),
    );
    expect(opened!.routeId, toyamaRef(_jan.id));
    await state.follows.leavePublicRoute(state.catalog.route(toyamaRef(_jan.id))!);
    expect(api.publicRefs, isEmpty);
  });
}
