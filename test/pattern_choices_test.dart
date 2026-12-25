// Patterns of one route with the same first and last stop (rider-app#231):
// joined when they serve the same stops, else told apart by a stop, on a
// narrow phone and with a screen reader too.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Tristate;

import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/pattern_choices.dart';
import 'package:buspilot_rider/src/ui/pattern_picker.dart';
import 'package:buspilot_rider/src/ui/route_screen.dart';
import 'package:buspilot_rider/src/ui/stop_timeline.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_areas.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';

/// A pattern as the area files give it: a letter per stop, named in both
/// languages ("A駅", "A St."); [poles] replaces the stop ids.
TripPattern _pattern(String id, String stops, {String? name, String? poles}) => TripPattern({
  'id': id,
  'name': name ?? '${stops[0]}駅 → ${stops[stops.length - 1]}駅',
  'pattern_stop': [
    for (var i = 0; i < stops.length; i++)
      {
        'stop_sequence': i + 1,
        'stop_id': (poles ?? stops)[i],
        'arrival_offset': i * 60,
        'stop': {
          'name': {'ja': '${stops[i]}駅', 'en': '${stops[i]} St.'},
        },
      },
  ],
});

List<String> _traits(PatternChoice c) => [
  for (final t in c.traits) '${t.kind.name} ${t.stop}${t.then == null ? '' : ' > ${t.then}'}',
];

/// The test area file, its west loop with three more patterns.
class _Source extends FakeAreaSource {
  _Source({this.onlySameStops = false, this.otherPole = false, this.slowStart = 38700, this.far = false, super.realtime});

  /// One more way, 10:31, of six stops.
  final bool far;

  /// Only the pattern that differs in driving times.
  final bool onlySameStops;

  /// The slow bus starts at the other pole of 富山駅前.
  final bool otherPole;

  /// Seconds after midnight; 10:45.
  final int slowStart;

  @override
  Future<Uint8List> fetchAreaFile(String url) async {
    final file = (jsonDecode(utf8.decode(await super.fetchAreaFile(url))) as Map).cast<String, dynamic>();
    void add(String id, List<int> stops, int start, {int step = 300}) {
      (file['patterns'] as List).add({
        'route': 0,
        'direction': 0,
        'stops': stops,
        'times': [for (var i = 0; i < stops.length; i++) ...[i * step, i * step]],
      });
      (file['trips'] as List).add({
        'id': id,
        'ref': toyamaRef(id),
        'gtfsId': id,
        'pattern': (file['patterns'] as List).length - 1,
        'calendar': 0,
        'start': start,
      });
    }

    // Slower than the others.
    add('slow', [if (otherPole) 1 else 0, 2, 3, 4, 1], slowStart, step: 360);
    if (!onlySameStops) {
      // 10:20, without 総曲輪; 10:40, the loop the other way round.
      add('short', [0, 2, 3, 1], 37200);
      add('back', [0, 4, 3, 2, 1], 38400);
    }
    if (far) add('far', [0, 5, 6, 3, 4, 1], 37860);
    return utf8.encode(jsonEncode(file));
  }
}

/// 2026-11-23 (Monday) 10:32 in Toyama: the 10:30 bus is on its way.
final _now = DateTime.utc(2026, 11, 23, 1, 32);

Future<void> _openWest(
  WidgetTester tester, {
  String language = 'ja',
  bool onlySameStops = false,
  bool otherPole = false,
  int slowStart = 38700,
  bool far = false,
  RouteScreen? screen,
  DateTime? now,
  FakeEngine? engine,
}) async {
  final api = FakeApi();
  final west = toyamaRef('route-west');
  await api.createSubscription(
    Subscription(id: 'f1', operatorId: toyamaOp, stopId: toyamaRef('stop-nishicho'), routeIds: [west]),
  );
  await pumpApp(
    tester,
    api: api,
    now: now ?? _now,
    engine: engine,
    language: language,
    areas: fakeAreas(_Source(onlySameStops: onlySameStops, otherPole: otherPole, slowStart: slowStart, far: far, realtime: engine != null)),
  );
  unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => screen ?? RouteScreen(routeId: west))),
  );
  await tester.pumpAndSettle();
}

/// The list of trips, opened from the page of tomorrow's 10:00 bus.
Future<void> _showTripsLater(WidgetTester tester) async {
  final west = toyamaRef('route-west');
  await _openWest(
    tester,
    now: DateTime.utc(2026, 11, 23, 2, 15),
    screen: RouteScreen(routeId: west, patternId: '$west~0', tripKey: '${toyamaRef('trip-west-0')}@2026-11-24'),
  );
  await tester.tap(find.byKey(const Key('other-trips')));
  await tester.pumpAndSettle();
}

Future<void> _pumpPicker(
  WidgetTester tester,
  List<PatternChoice> choices, {
  required ValueChanged<PatternChoice> onSelected,
  double width = 320,
  double textScale = 1,
}) async {
  tester.view.physicalSize = Size(width, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = FakeApi();
  await pumpApp(tester, api: api, language: 'en');
  unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute<void>(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: Scaffold(
                body: ListView(
                  children: [PatternPicker(choices: choices, selected: choices.first, onSelected: onSelected)],
                ),
              ),
            ),
          ),
        ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initTimeZones);

  group('choices', () {
    test('the same stops are one choice with all patterns', () {
      final c = patternChoices([_pattern('1', 'ABC'), _pattern('2', 'ABC'), _pattern('3', 'ABC')], 'ja');
      expect(c.single.patterns.map((p) => p.id), ['1', '2', '3']);
      expect(c.single.name, 'A駅 → C駅');
      expect(c.single.traits, isEmpty);
      expect(c.single.has('3'), isTrue);
    });

    test('the same stops at another pole are one choice too', () {
      expect(patternChoices([_pattern('1', 'ABC'), _pattern('2', 'ABC', poles: 'AbC')], 'ja'), hasLength(1));
    });

    test("an operator's own names keep patterns with the same stops apart", () {
      final c = patternChoices([_pattern('1', 'ABC', name: 'Weekday'), _pattern('2', 'ABC', name: 'Weekend')], 'en');
      expect(c.map((x) => x.name), ['Weekday', 'Weekend']);
      expect(c.expand((x) => x.traits), isEmpty);
    });

    test('other ends need nothing more', () {
      final c = patternChoices([_pattern('1', 'ABC'), _pattern('2', 'CBA')], 'en');
      expect(c.map((x) => x.name), ['A St. → C St.', 'C St. → A St.']);
      expect(c.expand((x) => x.traits), isEmpty);
    });

    test('a stop only one serves, and the lack of it', () {
      final c = patternChoices([_pattern('1', 'ABC'), _pattern('2', 'ABXC')], 'ja');
      expect(_traits(c[0]), ['notVia X駅']);
      expect(_traits(c[1]), ['via X駅']);
    });

    test('of a stretch of stops the one in the middle', () {
      final c = patternChoices([_pattern('1', 'AC'), _pattern('2', 'AXYZC')], 'ja');
      expect(_traits(c[1]), ['via Y駅']);
    });

    test('two stops where one is not enough', () {
      final c = patternChoices([
        _pattern('1', 'AC'),
        _pattern('2', 'AXC'),
        _pattern('3', 'AYC'),
        _pattern('4', 'AXYC'),
      ], 'ja');
      expect(_traits(c[3]).toSet(), {'via X駅', 'via Y駅'});
      expect({for (final x in c) _traits(x).join()}, hasLength(4));
    });

    test('a loop the other way round: which stop comes first', () {
      final c = patternChoices([_pattern('1', 'ABCA'), _pattern('2', 'ACBA')], 'ja');
      expect(_traits(c[0]), ['order B駅 > C駅']);
      expect(_traits(c[1]), ['order C駅 > B駅']);
    });

    test('how often a stop is served', () {
      final c = patternChoices([_pattern('1', 'ABCD'), _pattern('2', 'ABCBD')], 'ja');
      expect([for (final x in c) (x.traits.single.kind, x.traits.single.stop, x.traits.single.count)], [
        (PatternTraitKind.times, 'B駅', 1),
        (PatternTraitKind.times, 'B駅', 2),
      ]);
    });

    test('a number only where no stop tells them apart', () {
      final c = patternChoices([_pattern('1', 'ABCBDBE'), _pattern('2', 'ABCDBBE')], 'ja');
      expect(c.map((x) => x.number), [1, 2]);
    });
  });

  testWidgets('same stops: no choice to make, and the buses of all patterns', (tester) async {
    await _openWest(tester, onlySameStops: true);
    expect(find.byType(PatternPicker), findsNothing);
    await tester.tap(find.byKey(const Key('other-trips')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const Key('trips-sheet'));
    for (final time in ['10:30', '10:45', '11:00']) {
      expect(find.descendant(of: sheet, matching: find.text(time)), findsOneWidget, reason: time);
    }
    // The times of the picked bus are its own pattern's: 6 minutes a stop.
    await tester.tap(find.descendant(of: sheet, matching: find.text('10:45')));
    await tester.pumpAndSettle();
    expect(find.textContaining('10:51'), findsWidgets);
    expect(find.textContaining('10:50'), findsNothing);
  });

  testWidgets('opened for the bus of an alert: that bus, not the one now running', (tester) async {
    final west = toyamaRef('route-west');
    await _openWest(
      tester,
      onlySameStops: true,
      screen: RouteScreen(routeId: west, patternId: '$west~1', highlightSequence: 2, tripId: toyamaRef('slow')),
    );
    expect(find.textContaining('10:45の便'), findsOneWidget);
  });

  testWidgets('opened for a stop: a bus at that pole, though another leaves before', (tester) async {
    final west = toyamaRef('route-west');
    for (final (pattern, trip) in [('$west~0', '10:30の便'), ('$west~1', '10:45の便')]) {
      await _openWest(
        tester,
        onlySameStops: true,
        otherPole: true,
        screen: RouteScreen(routeId: west, patternId: pattern, highlightSequence: 1, showStopFirst: true),
      );
      expect(find.textContaining(trip), findsOneWidget, reason: pattern);
    }
  });

  testWidgets('no service today: the next bus of any joined pattern', (tester) async {
    // 2026-12-30, in the New Year break; the slow bus is the first of the day.
    await _openWest(tester, onlySameStops: true, slowStart: 9 * 3600, now: DateTime.utc(2026, 12, 30, 1));
    expect(find.textContaining('09:00'), findsOneWidget);
  });

  testWidgets('another way: said in words, picked from the list', (tester) async {
    await _openWest(tester);
    expect(find.byType(SegmentedButton<int>), findsNothing);
    await tester.tap(find.byKey(const Key('pattern-shown')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const Key('patterns-sheet'));
    expect(find.descendant(of: sheet, matching: find.text('富山駅前 → 富山駅前')), findsNWidgets(3));
    expect(find.descendant(of: sheet, matching: find.text('総曲輪には停まりません')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('総曲輪 → 西町 の順')), findsOneWidget);
    await tester.tap(find.text('総曲輪には停まりません'));
    await tester.pumpAndSettle();
    // Its own bus, the one of 10:20, and its stops.
    expect(sheet, findsNothing);
    expect(find.textContaining('10:20'), findsWidgets);
    expect(find.text('総曲輪'), findsNothing);
  });

  // Where to, where from, the bus: the loop the other way round; and the
  // usual loop at 11:00, while the 10:30 bus is on its way.
  for (final (rides, dep, trip) in [
    ([('nishicho', 'Nishicho'), ('sogawa', 'Sogawa')], '10:45 dep.', '10:40 trip'),
    ([('sogawa', 'Sogawa'), ('nishicho', 'Nishicho')], '11:05', '11:00 trip'),
  ]) {
    testWidgets('from the page of a bus: the route opens on that bus, the $trip (rider-app#237)', (tester) async {
      final api = FakeApi();
      await api.createSubscription(
        Subscription(id: 'f1', operatorId: toyamaOp, stopId: toyamaRef('stop-nishicho'), routeIds: [toyamaRef('route-west')]),
      );
      await pumpApp(tester, api: api, now: _now, areas: fakeAreas(_Source()));
      await tester.tap(find.byKey(const ValueKey('find-field')));
      await tester.pumpAndSettle();
      for (final (query, name) in rides) {
        await tester.enterText(find.byKey(const ValueKey('find-query')), query);
        await tester.pumpAndSettle();
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text(dep));
      await tester.pumpAndSettle();
      await tester.tap(find.text(dep));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('route-link-${toyamaRef('route-west')}')));
      await tester.pumpAndSettle();
      expect(tester.widget<RouteScreen>(find.byType(RouteScreen)).highlightSequence, 2);
      expect(find.textContaining(trip), findsOneWidget);
    });
  }

  // Tomorrow (the 24th) seen from 11:15 and from 21:00, when today's buses
  // of this way are over.
  for (final (language, line, other) in [
    ('en', 'Not started · tomorrow 10:00 trip', 'tomorrow 10:00'),
    ('ja', '運行前 · 明日 10:00の便', '明日 10:00'),
  ]) {
    for (final hour in [11, 21]) {
      testWidgets('opened for a bus of tomorrow at $hour:15, $language: that bus, with its day (rider-app#238)', (tester) async {
        final west = toyamaRef('route-west');
        await _openWest(
          tester,
          language: language,
          now: DateTime.utc(2026, 11, 23, hour - 9, 15),
          screen: RouteScreen(
            routeId: west,
            patternId: '$west~0',
            highlightSequence: 2,
            tripKey: '${toyamaRef('trip-west-0')}@2026-11-24',
          ),
        );
        expect(find.text(line), findsOneWidget);
        // Nothing is gone yet, and no bus of today beside it.
        final rows = tester.widgetList<StopTimelineRow>(find.byType(StopTimelineRow)).toList();
        expect(rows, isNotEmpty);
        for (final r in rows) {
          expect(r.stop.visit?.kind, VisitKind.scheduled);
          expect(r.stop.visit?.serviceDay, DateTime.utc(2026, 11, 24));
          expect(r.travelled, lessThan(0));
        }
        // Only this one bus of tomorrow is added to the list of today's.
        await tester.tap(find.byKey(const Key('other-trips')));
        await tester.pumpAndSettle();
        expect(find.textContaining(language == 'en' ? 'tomorrow' : '明日').evaluate().length, 2);
        expect(find.textContaining(other), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('from the page of a bus of tomorrow: the route opens on it (rider-app#238)', (tester) async {
    final api = FakeApi();
    await api.createSubscription(
      Subscription(id: 'f1', operatorId: toyamaOp, stopId: toyamaRef('stop-nishicho'), routeIds: [toyamaRef('route-west')]),
    );
    await pumpApp(tester, api: api, now: DateTime.utc(2026, 11, 23, 12), areas: fakeAreas(_Source()));
    await tester.tap(find.byKey(const ValueKey('find-field')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('find-query')), 'nishi');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Timetable'));
    await tester.pumpAndSettle();
    // The 10:30 bus of tomorrow, at 西町 at 10:35.
    final bell = find.byKey(ValueKey('dep-follow-${toyamaRef('trip-west-1')}@2026-11-24-1'));
    await tester.scrollUntilVisible(bell, 200);
    await tester.ensureVisible(bell);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.ancestor(of: bell, matching: find.byType(ListTile))));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('route-link-${toyamaRef('route-west')}')));
    await tester.pumpAndSettle();
    expect(find.text('Not started · tomorrow 10:30 trip'), findsOneWidget);
  });

  testWidgets('a bus of tomorrow in the list of trips, large text on a small phone: day and time whole (rider-app#238)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 1280);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _showTripsLater(tester);
    final name = find.text('明日 10:00');
    await tester.scrollUntilVisible(name, 100, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    final text = tester.renderObject<RenderParagraph>(find.descendant(of: name, matching: find.byType(RichText)));
    expect(text.didExceedMaxLines, isFalse);
    // Not one line that is cut at the side.
    expect(text.softWrap || text.getMaxIntrinsicWidth(double.infinity) <= text.size.width, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the short list keeps the stop the page was opened for (rider-app#237)', (tester) async {
    final west = toyamaRef('route-west');
    for (final (sequence, hidden) in [(null, findsOneWidget), (5, findsNothing)]) {
      await _openWest(
        tester,
        language: 'en',
        far: true,
        screen: RouteScreen(
          key: ValueKey(sequence),
          routeId: west,
          patternId: '$west~4',
          highlightSequence: sequence,
          tripId: toyamaRef('far'),
        ),
      );
      expect(find.text('… 2 more stops …'), hidden);
    }
  });

  testWidgets("a bus company's notice stays above the choice, whichever way is picked (server#91)", (tester) async {
    final west = toyamaRef('route-west');
    final engine = FakeEngine();
    engine.routes[west] = [];
    engine.notices[west] = [
      {
        'id': 'n1',
        'title': <String, String>{},
        'body': {'ja': '工事のため迂回します。'},
        'url': <String, String>{},
        'endsAt': '2026-11-24T00:00:00Z',
      },
    ];
    await _openWest(tester, engine: engine);
    final notice = find.text('工事のため迂回します。');
    final shown = find.byKey(const Key('pattern-shown'));
    expect(notice, findsOneWidget);
    expect(tester.getBottomLeft(notice).dy, lessThan(tester.getTopLeft(shown).dy));
    await tester.tap(shown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('総曲輪には停まりません'));
    await tester.pumpAndSettle();
    expect(find.textContaining('10:20'), findsWidgets);
    expect(notice, findsOneWidget);
  });

  testWidgets('in English with English stop names', (tester) async {
    await _openWest(tester, language: 'en');
    expect(find.text('Toyama Station → Toyama Station'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pattern-shown')));
    await tester.pumpAndSettle();
    expect(find.text('Does not stop at Sogawa'), findsOneWidget);
  });

  group('the picker', () {
    testWidgets('two short names stay buttons', (tester) async {
      final choices = patternChoices([_pattern('1', 'AB', name: 'Out'), _pattern('2', 'BA', name: 'Back')], 'en');
      PatternChoice? picked;
      await _pumpPicker(tester, choices, onSelected: (c) => picked = c);
      expect(find.byType(SegmentedButton<int>), findsOneWidget);
      await tester.tap(find.text('Back'));
      expect(picked, same(choices[1]));
      // Not with large text on a narrow phone.
      await _pumpPicker(tester, choices, onSelected: (_) {}, textScale: 3);
      expect(find.byKey(const Key('pattern-shown')), findsOneWidget);
    });

    testWidgets('many choices on a narrow phone with large text', (tester) async {
      final choices = patternChoices([
        for (var i = 0; i < 24; i++) _pattern('$i', 'A${String.fromCharCode(66 + i)}Z'),
      ], 'en');
      PatternChoice? picked;
      await _pumpPicker(tester, choices, onSelected: (c) => picked = c, textScale: 2);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('pattern-shown')));
      await tester.pumpAndSettle();
      final last = find.text('Via Y St.');
      await tester.scrollUntilVisible(
        last,
        300,
        scrollable: find.descendant(of: find.byKey(const Key('patterns-sheet')), matching: find.byType(Scrollable)),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(picked!.has('23'), isTrue);
    });

    testWidgets('a screen reader hears each choice once, with its difference and whether it is shown', (tester) async {
      final handle = tester.ensureSemantics();
      final choices = patternChoices([_pattern('1', 'ABC'), _pattern('2', 'ABXC')], 'en');
      await _pumpPicker(tester, choices, onSelected: (_) {});
      final shown = tester.getSemantics(find.text('A St. → C St.')).getSemanticsData();
      expect(shown.label, 'A St. → C St.\nDoes not stop at X St.\nOther ways this route runs (1)');
      expect(shown.flagsCollection.isButton, isTrue);
      await tester.tap(find.byKey(const Key('pattern-shown')));
      await tester.pumpAndSettle();
      final a = tester.getSemantics(find.text('Does not stop at X St.').last).getSemanticsData();
      final b = tester.getSemantics(find.text('Via X St.')).getSemanticsData();
      expect(a.label, 'A St. → C St.\nDoes not stop at X St.');
      expect(b.label, 'A St. → C St.\nVia X St.');
      expect(a.flagsCollection.isSelected, Tristate.isTrue);
      expect(b.flagsCollection.isSelected, isNot(Tristate.isTrue));
      handle.dispose();
    });
  });
}
