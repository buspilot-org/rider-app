// Applying `catalog_changes` answers to the catalog (rider-app#148): rows
// that come back replace the app's, deleted rows and rows that do not come
// back go.
import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/state/catalog_delta.dart';
import 'package:flutter_test/flutter_test.dart';

const _op = 'op-1';

Json _catalog() => {
  'operators': [
    {'id': _op, 'name': {'en': 'Old name'}},
  ],
  'memberships': [
    {'operator_id': _op, 'revoked_at': null},
  ],
  'routes': [
    {
      'id': 'r1',
      'operator_id': _op,
      'trip_pattern': [
        {
          'id': 'p1',
          'pattern_stop': [
            {'stop_sequence': 1, 'stop_id': 's1', 'stop': {'name': {'en': 'Old stop'}}},
          ],
          'trip': [
            {'id': 't1', 'start_time': 100, 'service_calendar_id': 'c1'},
          ],
        },
      ],
    },
    {'id': 'r2', 'operator_id': _op, 'trip_pattern': <dynamic>[]},
  ],
  'calendars': [
    {'id': 'c1', 'operator_id': _op},
  ],
  'posts': <dynamic>[],
};

/// Rows the server returns, by kind; records each read.
class _Rows {
  final Map<CatalogRows, List<Json>> rows = {};
  final reads = <(CatalogRows, List<String>)>[];

  Future<List<Json>> read(CatalogRows kind, List<String> ids) async {
    reads.add((kind, ids));
    final key = kind == CatalogRows.patternStops ? 'pattern_id' : (kind == CatalogRows.calendars ? 'operator_id' : 'id');
    return [
      for (final r in rows[kind] ?? const <Json>[])
        if (ids.contains(r[key])) r,
    ];
  }
}

void main() {
  test('an answer: version, reset, holidays, ids by table; anything else is none', () {
    final c = CatalogChanges.parse({
      'version': 7,
      'reset': false,
      'holidays': true,
      'changed': {
        'trip': ['a', 'b'],
      },
      'deleted': {
        'trip': ['c'],
      },
    })!;
    expect(c.version, 7);
    expect(c.holidays, isTrue);
    expect(c.touched('trip'), {'a', 'b', 'c'});
    expect(c.size, 3);
    expect(CatalogChanges.parse({'version': 9, 'reset': true})!.reset, isTrue);
    expect(CatalogChanges.parse(null), isNull);
  });

  test('a pattern moved to another route, a trip deleted, a calendar the app did not have', () async {
    final json = _catalog();
    final rows = _Rows()
      ..rows[CatalogRows.patterns] = [
        {
          'id': 'p1',
          'route_id': 'r2',
          'pattern_stop': const [],
          'trip': [
            {'id': 't2', 'start_time': 200, 'service_calendar_id': 'c2'},
          ],
        },
      ]
      ..rows[CatalogRows.calendars] = [
        {'id': 'c1', 'operator_id': _op},
        {'id': 'c2', 'operator_id': _op},
      ];
    final effect = await applyDelta(
      json,
      operatorId: _op,
      part: 'timetable',
      changes: const CatalogChanges(
        version: 2,
        changed: {
          'trip_pattern': ['p1'],
        },
        deleted: {
          'trip': ['t1'],
        },
      ),
      read: rows.read,
    );
    final catalog = Catalog(json);
    expect(catalog.route('r1')!.patterns, isEmpty);
    expect(catalog.route('r2')!.patterns.single.trips.single.id, 't2');
    expect(catalog.calendars.map((c) => c.id), ['c1', 'c2']);
    expect(effect.network, isTrue);
    expect(effect.calendars, isTrue);
    expect(effect.full, isFalse);
  });

  test('pattern stops are replaced; a stop name is patched where the stop is served', () async {
    final json = _catalog();
    final rows = _Rows()
      ..rows[CatalogRows.patternStops] = [
        {'pattern_id': 'p1', 'stop_sequence': 1, 'stop_id': 's1', 'stop': {'name': {'en': 'Old stop'}}},
        {'pattern_id': 'p1', 'stop_sequence': 2, 'stop_id': 's2', 'stop': {'name': {'en': 'Second'}}},
      ]
      ..rows[CatalogRows.stops] = [
        {'id': 's1', 'name': {'en': 'New stop'}},
      ];
    await applyDelta(
      json,
      operatorId: _op,
      part: 'timetable',
      changes: const CatalogChanges(version: 2, changed: {'pattern_stop': ['p1', 'p-unknown']}),
      read: rows.read,
    );
    expect(rows.reads.single.$2, ['p1'], reason: 'only patterns the app has');
    await applyDelta(
      json,
      operatorId: _op,
      part: 'places',
      changes: const CatalogChanges(version: 2, changed: {'stop': ['s1']}),
      read: rows.read,
    );
    final pattern = Catalog(json).route('r1')!.patterns.single;
    expect(pattern.stops, hasLength(2));
    expect(pattern.stops.first.stopName.resolve('en'), 'New stop');
  });

  test('the operator: changed links read it again; deleted or not returned: read everything', () async {
    final json = _catalog();
    final rows = _Rows()
      ..rows[CatalogRows.operators] = [
        {'id': _op, 'name': {'en': 'New name'}},
      ];
    final effect = await applyDelta(
      json,
      operatorId: _op,
      part: 'places',
      changes: const CatalogChanges(version: 2, changed: {'operator_link': ['l1']}),
      read: rows.read,
    );
    expect(effect.full, isFalse);
    expect(Catalog(json).operator(_op)!.name.resolve('en'), 'New name');

    rows.rows.clear();
    final gone = await applyDelta(
      json,
      operatorId: _op,
      part: 'places',
      changes: const CatalogChanges(version: 3, changed: {'operator': [_op]}),
      read: rows.read,
    );
    expect(gone.full, isTrue);
  });

  test('posts: only the device\'s own, newest first, at most 100', () {
    final json = _catalog();
    setPosts(json, [
      for (var i = 0; i < 120; i++)
        {'id': 'p$i', 'operator_id': _op, 'published_at': '2026-11-${(i % 28 + 1).toString().padLeft(2, '0')}T00:00:00Z'},
      // Another operator's route post, which RLS shows for a public route.
      {'id': 'other', 'operator_id': 'op-2', 'route_id': 'r9', 'published_at': '2026-12-01T00:00:00Z'},
    ]);
    final posts = Catalog(json).posts;
    expect(posts, hasLength(100));
    expect(posts.map((p) => p.id), isNot(contains('other')));
    expect(posts.first.publishedAt, DateTime.utc(2026, 11, 28));
  });
}
