// First and last stop (始発・終点) on the route map and in the stop list
// (rider-app#30, brand README "First and last stop" and "Stop list").
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/ui/bus_marker.dart';
import 'package:buspilot_rider/src/ui/route_map.dart';
import 'package:buspilot_rider/src/ui/stop_timeline.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

List<int> seqs(int n) => [for (var i = 1; i <= n; i++) i];

void main() {
  setUpAll(initTimeZones);

  group('map markers', () {
    test('start and destination on the first and last stop, drawn above the others', () {
      final m = mapStopMarkers(stopIds: ['a', 'b', 'c', 'd'], sequences: seqs(4), followed: {}, dark: false);
      expect([for (final x in m) x.icon], [
        'assets/markers/stop.png',
        'assets/markers/stop.png',
        'assets/markers/start.png',
        'assets/markers/destination.png',
      ]);
      expect(m[2].index, 0);
      expect(m[2].end, RouteEnd.start);
      expect(m[3].index, 3);
      expect(m[3].end, RouteEnd.destination);
    });

    test('dark map variants', () {
      final m = mapStopMarkers(stopIds: ['a', 'b', 'c'], sequences: seqs(3), followed: {}, dark: true);
      expect([for (final x in m) x.icon], [
        'assets/markers/stop-dark.png',
        'assets/markers/start-dark.png',
        'assets/markers/destination-dark.png',
      ]);
    });

    test('a loop gets one "start and end" marker', () {
      final m = mapStopMarkers(stopIds: ['a', 'b', 'c', 'a'], sequences: seqs(4), followed: {}, dark: false);
      expect([for (final x in m) x.icon], [
        'assets/markers/stop.png',
        'assets/markers/stop.png',
        'assets/markers/loop.png',
      ]);
      expect(m.last.end, RouteEnd.loop);
    });

    test('my stop on the first or last stop keeps the shape with the ring', () {
      final m = mapStopMarkers(stopIds: ['a', 'b', 'c'], sequences: seqs(3), followed: {3}, dark: false);
      expect(m.last.icon, 'assets/markers/destination-my-stop.png');
      expect(m.last.mine, isTrue);
      // On a loop, following either visit of the stop.
      final loop = mapStopMarkers(stopIds: ['a', 'b', 'a'], sequences: seqs(3), followed: {3}, dark: true);
      expect(loop.last.icon, 'assets/markers/loop-my-stop-dark.png');
    });

    test('my stop on an end also when the end stop is followed in between', () {
      final m = mapStopMarkers(stopIds: ['a', 'b', 'a', 'c'], sequences: seqs(4), followed: {3}, dark: false);
      expect(m.firstWhere((x) => x.end == RouteEnd.start).icon, 'assets/markers/start-my-stop.png');
      final loop = mapStopMarkers(stopIds: ['a', 'b', 'a', 'c', 'a'], sequences: seqs(5), followed: {3}, dark: false);
      expect(loop.last.icon, 'assets/markers/loop-my-stop.png');
    });

    test('a stop served twice: one marker, my stop if either visit is followed', () {
      final m = mapStopMarkers(
        stopIds: ['a', 'b', 'c', 'b', 'd'],
        sequences: seqs(5),
        followed: {4},
        dark: false,
      );
      final b = [for (final x in m) if (x.end == null) x];
      expect([for (final x in b) x.icon], ['assets/markers/stop.png', 'assets/markers/my-stop.png']);
      expect(b.last.index, 3);
    });

    test('a stop that is also the start gets only the start marker', () {
      final m = mapStopMarkers(stopIds: ['a', 'b', 'a', 'c'], sequences: seqs(4), followed: {}, dark: false);
      expect(m.where((x) => x.index == 2), isEmpty);
    });

    test('one stop: start only; no stops: nothing', () {
      expect([for (final x in mapStopMarkers(stopIds: ['a'], sequences: [1], followed: {}, dark: false)) x.end], [
        RouteEnd.start,
      ]);
      expect(mapStopMarkers(stopIds: [], sequences: [], followed: {}, dark: false), isEmpty);
    });

    group('passed stops muted (#101)', () {
      test('only stops whose every visit is passed', () {
        final ids = ['a', 'b', 'c', 'b', 'd'];
        final m = mapStopMarkers(stopIds: ids, sequences: seqs(5), followed: {}, dark: false, passed: {1, 2, 3});
        bool passedAt(String id) => m.firstWhere((x) => ids[x.index] == id).passed;
        expect(passedAt('a'), isTrue);
        expect(passedAt('c'), isTrue);
        // Served again at sequence 4: not passed yet.
        expect(passedAt('b'), isFalse);
        expect(passedAt('d'), isFalse);
      });

      test('a loop start stays until the bus is back', () {
        final m = mapStopMarkers(
          stopIds: ['a', 'b', 'a'],
          sequences: seqs(3),
          followed: {},
          dark: false,
          passed: {1, 2},
        );
        expect(m.firstWhere((x) => x.end == RouteEnd.loop).passed, isFalse);
        expect(m.firstWhere((x) => x.end == null).passed, isTrue);
        final done = mapStopMarkers(
          stopIds: ['a', 'b', 'a'],
          sequences: seqs(3),
          followed: {},
          dark: false,
          passed: {1, 2, 3},
        );
        expect(done.every((x) => x.passed), isTrue);
      });

      test('nothing passed by default; icons do not change', () {
        final plain = mapStopMarkers(stopIds: ['a', 'b', 'c'], sequences: seqs(3), followed: {2}, dark: true);
        final passed = mapStopMarkers(
          stopIds: ['a', 'b', 'c'],
          sequences: seqs(3),
          followed: {2},
          dark: true,
          passed: {1, 2},
        );
        expect(plain.any((x) => x.passed), isFalse);
        expect([for (final x in passed) x.icon], [for (final x in plain) x.icon]);
      });

      test('opacity: full ahead, muted when passed, my stop and the ends less muted', () {
        final m = mapStopMarkers(
          stopIds: ['a', 'b', 'c', 'd', 'e'],
          sequences: seqs(5),
          followed: {3},
          dark: false,
          passed: {1, 2, 3},
        );
        double at(int i) => stopMarkerOpacity(m.firstWhere((x) => x.index == i));
        // The start keeps its 「始発」 label readable.
        expect(at(0), passedMyStopOpacity);
        expect(at(1), passedStopOpacity);
        expect(at(2), passedMyStopOpacity);
        expect(at(3), 1);
        expect(at(4), 1);
        expect(passedMyStopOpacity, greaterThan(passedStopOpacity));
      });
    });

    test('labels go away from the route', () {
      final stop = LngLat(135.19, 34.69);
      // The route leaves to the south-east (mostly south): label above.
      expect(endLabelSide(stop, [LngLat(135.191, 34.68)]), LabelSide.above);
      // To the east: label on the left; to the west: on the right.
      expect(endLabelSide(stop, [LngLat(135.2, 34.6905)]), LabelSide.left);
      expect(endLabelSide(stop, [LngLat(135.18, 34.6895)]), LabelSide.right);
      // To the north: below; no neighbour: below.
      expect(endLabelSide(stop, [LngLat(135.19, 34.7)]), LabelSide.below);
      expect(endLabelSide(stop, []), LabelSide.below);
      // A loop: away from both neighbours (north-east and north-west).
      expect(endLabelSide(stop, [LngLat(135.2, 34.7), LngLat(135.18, 34.7)]), LabelSide.below);
    });

    test('loop routes', () {
      expect(isLoopRoute(['a', 'b', 'a']), isTrue);
      expect(isLoopRoute(['a', 'b', 'c']), isFalse);
      expect(isLoopRoute(['a']), isFalse);
    });
  });

  testWidgets('stop list: Start and Destination tags on the first and last row only', (tester) async {
    final handle = tester.ensureSemantics();
    // Before the 07:30 trip: the whole stop list (no compact list).
    await pumpApp(tester, api: FakeApi(joined: true), now: DateTime.utc(2026, 11, 22, 22, 0));
    await tester.tap(find.text('Morning route A'));
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Shin-Kobe Station, Start')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^School, Destination')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('stop list in Japanese: 始発 and 終点', (tester) async {
    await pumpApp(tester, api: FakeApi(joined: true), language: 'ja', now: DateTime.utc(2026, 11, 22, 22, 0));
    await tester.tap(find.text('朝便A'));
    await tester.pumpAndSettle();
    expect(find.text('始発'), findsOneWidget);
    expect(find.text('終点'), findsOneWidget);
  });
}
