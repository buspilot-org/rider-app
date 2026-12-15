// Timers and streams of hidden screens (rider-app#143): the periodic
// refresh and the map's bus poll stop while the app is in the background
// or the screen is covered; a covered route or trip screen leaves the
// topic stream after a grace time.
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/state/live_streams.dart';
import 'package:buspilot_rider/src/ui/foreground_ticker.dart';
import 'package:buspilot_rider/src/ui/route_map.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_api.dart';
import 'fakes/fake_engine.dart';
import 'fakes/harness.dart';

void main() {
  setUpAll(initTimeZones);

  testWidgets('back on a screen after a while: the missed refresh after the frame, not during the build', (tester) async {
    var now = mondayMorning;
    final api = FakeApi(joined: true);
    await pumpApp(tester, api: api, clockSource: () => now);
    await tester.tap(find.text('Morning route A'));
    await tester.pumpAndSettle();
    // The route screen polls on top; home, covered, does not.
    api.calls.clear();
    for (var i = 0; i < 4; i++) {
      now = now.add(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 30));
    }
    final onRoute = api.calls.length;
    expect(onRoute, greaterThan(0));

    // Home missed its refresh while covered: it catches up after the frame
    // that uncovered it, not during its build (no markNeedsBuild error).
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('ForegroundTicker', () {
    late DateTime now;
    late int ticks;
    late ForegroundTicker ticker;

    void make(WidgetTester tester, {bool catchUpOnResume = true}) {
      now = DateTime.utc(2026, 12, 16, 3);
      ticks = 0;
      ticker = ForegroundTicker(interval: const Duration(seconds: 30), clock: () => now, catchUpOnResume: catchUpOnResume, onTick: () => ticks++)
        ..start();
      addTearDown(ticker.dispose);
    }

    Future<void> wait(WidgetTester tester, Duration d) async {
      now = now.add(d);
      await tester.pump(d);
    }

    Future<void> lifecycle(WidgetTester tester, List<AppLifecycleState> states) async {
      for (final s in states) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pump();
    }

    testWidgets('ticks every interval on screen', (tester) async {
      make(tester);
      await wait(tester, const Duration(seconds: 29));
      expect(ticks, 0);
      await wait(tester, const Duration(seconds: 1));
      expect(ticks, 1);
      await wait(tester, const Duration(seconds: 60));
      expect(ticks, 3);
    });

    testWidgets('covered: no timer at all; on top again: at once if a tick was missed', (tester) async {
      make(tester);
      ticker.current = false;
      expect(ticker.running, isFalse);
      await wait(tester, const Duration(minutes: 5));
      expect(ticks, 0);
      ticker.current = true;
      expect(ticks, 0, reason: 'not during the build that uncovered it');
      await tester.pump();
      expect(ticks, 1, reason: 'missed while covered');
      expect(ticker.running, isTrue);
      await wait(tester, const Duration(seconds: 30));
      expect(ticks, 2);
      // Covered only for a moment: no extra tick.
      await wait(tester, const Duration(seconds: 5));
      ticker.current = false;
      ticker.current = true;
      expect(ticks, 2);
      // The period goes on: the next tick 30 s after the last one.
      await wait(tester, const Duration(seconds: 25));
      expect(ticks, 3);
    });

    testWidgets('in the background: no timer; back: at once if missed', (tester) async {
      make(tester);
      await lifecycle(tester, [AppLifecycleState.inactive]);
      expect(ticker.running, isTrue, reason: 'inactive is still on screen (split screen)');
      await lifecycle(tester, [AppLifecycleState.hidden, AppLifecycleState.paused]);
      expect(ticker.running, isFalse);
      await wait(tester, const Duration(minutes: 10));
      expect(ticks, 0);
      await lifecycle(tester, [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
      expect(ticker.running, isTrue);
      await tester.pump();
      expect(ticks, 1);
    });

    testWidgets('catchUpOnResume false: back from the background waits for the next tick', (tester) async {
      make(tester, catchUpOnResume: false);
      await lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
      await wait(tester, const Duration(minutes: 10));
      await lifecycle(tester, [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
      expect(ticks, 0);
      await wait(tester, const Duration(seconds: 30));
      expect(ticks, 1);
    });

    test('the map asks for the bus every 30 s without the engine', () {
      expect(RouteMap.vehiclePoll, const Duration(seconds: 30));
    });
  });

  group('covered screens on the topic stream', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const route = LiveTarget.route('e0000000-0000-4000-8000-000000000001');
    const trip = LiveTarget.trip('e0000000-0000-4000-8000-000000000002');

    LiveStreams make(FakeEngine engine, DateTime Function() clock) {
      final streams = LiveStreams(engine: engine, clock: clock, onData: (_) {}, onGone: (_) {})..open();
      return streams;
    }

    test('a covered route screen leaves the stream after the grace time, and comes back at once', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final streams = make(engine, () => DateTime.utc(2026, 12, 16, 3));
        final watch = streams.watch(route);
        async.flushMicrotasks();
        expect(streams.topics, contains(route.topic));
        final lists = engine.topicLists.length;

        watch.covered(true);
        async.elapse(LiveStreams.coverGrace - const Duration(seconds: 1));
        expect(streams.topics, contains(route.topic));
        expect(engine.topicLists, hasLength(lists));

        async.elapse(const Duration(seconds: 1));
        expect(streams.topics, isNot(contains(route.topic)));

        watch.covered(false);
        expect(streams.topics, contains(route.topic));
        watch.cancel();
        expect(streams.topics, isNot(contains(route.topic)));
        streams.clear();
      });
    });

    test('covered for a moment: the stream stays as it is', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final streams = make(engine, () => DateTime.utc(2026, 12, 16, 3));
        final watch = streams.watch(route);
        streams.watch(trip);
        async.flushMicrotasks();
        final lists = engine.topicLists.length;
        watch.covered(true);
        async.elapse(const Duration(seconds: 20));
        watch.covered(false);
        async.elapse(LiveStreams.coverGrace * 2);
        expect(streams.topics, containsAll([route.topic, trip.topic]));
        expect(engine.topicLists, hasLength(lists));
        streams.clear();
      });
    });

    test('a watch closed while covered leaves no timer behind', () {
      fakeAsync((async) {
        final engine = FakeEngine();
        final streams = make(engine, () => DateTime.utc(2026, 12, 16, 3));
        final watch = streams.watch(route)..covered(true);
        watch.cancel();
        expect(async.pendingTimers.where((t) => t.duration == LiveStreams.coverGrace), isEmpty);
        streams.clear();
      });
    });
  });
}
