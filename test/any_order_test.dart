// The last stops of a live trip in any order (server#120, rider-app#200):
// no order, next stop or arrival time while it is open; the engine's time
// comes and goes; a trip without the mark looks as before.

import 'dart:convert';

import 'package:buspilot_rider/src/data/any_order.dart';
import 'package:buspilot_rider/src/data/arrivals.dart';
import 'package:buspilot_rider/src/data/live_api.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:buspilot_rider/src/data/route_progress.dart';
import 'package:buspilot_rider/src/ui/stop_timeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

/// 2026-11-23 hh:mm in Kobe. Planned: 10:00 Shin-Kobe, 10:20 Sannomiya,
/// 10:45 School; the last two in any order.
DateTime kobe(int h, int m) => DateTime.utc(2026, 11, 23, h - 9, m);

final _left1 = event(1, 'departed', arrived: kobe(10, 0), departed: kobe(10, 2));
final _left3 = event(3, 'departed', arrived: kobe(10, 15), departed: kobe(10, 17));

Json _trip(List<Json> events, {String status = 'active', Set<int> anyOrder = const {2, 3}}) =>
    liveTrip(status: status, events: events, anyOrder: anyOrder);

TripInstance _t(List<Json> events, {String status = 'active', Set<int> anyOrder = const {2, 3}}) =>
    TripInstance(_trip(events, status: status, anyOrder: anyOrder));

List<Visit?> _visits(TripInstance t, DateTime now) => [
  for (final s in stopsAsServed(t)) liveVisitAt(t, s.sequence, now),
];

Json _follow(int seq) => {
  'id': 'live-sub-$seq',
  'operator_id': opId,
  'trip_instance_id': 'live-1',
  'stop_sequence': seq,
  'trigger': 'minutes',
  'trigger_value': 5,
  'notify_passed': false,
  'muted_until': null,
};

Future<void> _open(
  WidgetTester tester,
  Json trip,
  DateTime now, {
  String lang = 'en',
  int? follow,
  bool screen = true,
}) async {
  final api = FakeApi(joined: true)..liveTrips = [trip];
  if (follow != null) api.subscriptions.add(_follow(follow));
  await pumpApp(tester, api: api, now: now, language: lang);
  if (!screen) return;
  final tile = find.byKey(const ValueKey('live-live-1'));
  await tester.scrollUntilVisible(tile, 200);
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

StopTimelineRow _row(WidgetTester tester, int seq) =>
    tester.widget<StopTimelineRow>(find.byKey(ValueKey('live-stop-$seq')));

Finder _in(int seq, String text) =>
    find.descendant(of: find.byKey(ValueKey('live-stop-$seq')), matching: find.text(text));

void main() {
  setUpAll(initTimeZones);

  group('which stops count', () {
    List<int> marked(Set<int> s) => [for (final p in _t(const [], anyOrder: s).anyOrderStops) p.sequence];

    test('two or more at the end, never the first', () {
      expect(marked({2, 3}), [2, 3]);
      expect(marked({1, 2, 3}), [2, 3]);
      expect(marked({3}), isEmpty);
      expect(marked({1, 2}), isEmpty);
      expect(marked(const {}), isEmpty);
    });

    test('the engine marks them too, and takes the mark back', () {
      Json view(bool mark) => {
        'status': 'active',
        'stops': [
          for (var s = 1; s <= 3; s++)
            {'sequence': s, 'state': 'upcoming', 'eta': null, if (mark && s > 1) 'anyOrder': true},
        ],
      };
      final plain = _trip(const [], anyOrder: const {});
      final on = overlayLiveTrip(plain, view(true), receivedAt: kobe(10, 0));
      expect(TripInstance(on).anyOrderStops, hasLength(2));
      final off = overlayLiveTrip(on, view(false), receivedAt: kobe(10, 1));
      expect(TripInstance(off).anyOrderStops, isEmpty);
      // Also before the planned stops are read again.
      final planned = overlayLiveTrip(_trip(const []), view(false), receivedAt: kobe(10, 1));
      expect(TripInstance(planned).anyOrderStops, isEmpty);
    });

    test('kept in the copy on the phone', () {
      final copy = jsonDecode(jsonEncode(_trip([_left1]))) as Json;
      expect(liveVisitAt(TripInstance(copy), 2, kobe(10, 5))!.awaitsOrder, isTrue);
    });
  });

  group('visits', () {
    test('order open: no next stop, no time, no end', () {
      final t = _t([_left1, event(2, 'upcoming'), event(3, 'upcoming')]);
      final now = kobe(10, 19);
      final v = _visits(t, now);
      expect(nextStopIndex(v), -1);
      expect(nextLiveStop(t, now), isNull);
      expect(nextStopUndecided(t, now), isTrue);
      for (final x in v.skip(1)) {
        expect(x!.time, isNull);
        expect(x.awaitsOrder, isTrue);
        expect(x.terminal, isFalse);
      }
      final p = busProgress(v, now)!;
      expect(p.from, 0);
      expect(p.share, lessThan(0.5));
    });

    test('the stops before them stay in order', () {
      final t = _t([event(1, 'upcoming', eta: kobe(10, 1))]);
      expect(nextStopIndex(_visits(t, kobe(9, 55))), 0);
      expect(nextLiveStop(t, kobe(9, 55))!.stop.sequence, 1);
      expect(nextStopUndecided(t, kobe(9, 55)), isFalse);
    });

    test('the engine names the next one, and takes it back', () {
      final on = _t([_left1, event(2, 'upcoming'), event(3, 'upcoming', eta: kobe(10, 15))]);
      expect(nextLiveStop(on, kobe(10, 5))!.stop.sequence, 3);
      expect(nextStopIndex(_visits(on, kobe(10, 5))), 2);
      expect(liveVisitAt(on, 2, kobe(10, 5))!.awaitsOrder, isTrue);
      final off = _t([_left1, event(2, 'upcoming'), event(3, 'upcoming')]);
      expect(nextLiveStop(off, kobe(10, 6)), isNull);
    });

    test('the last one served first: the other is next, and the end', () {
      final t = _t([_left1, event(2, 'upcoming', eta: kobe(10, 40)), _left3]);
      final now = kobe(10, 20);
      expect([for (final s in stopsAsServed(t)) s.sequence], [1, 3, 2]);
      final v = _visits(t, now);
      expect(nextStopIndex(v), 2);
      expect(busProgress(v, now)!.from, 1);
      expect(leftHow(v[1]!), LeftHow.departed);
      expect(v[2]!.terminal, isTrue);
      // Late only after the latest planned time (10:45), not its own 10:20.
      expect(v[2]!.kind, VisitKind.onTheWay);
      final late = _t([_left1, event(2, 'upcoming', eta: kobe(10, 52)), _left3]);
      final lateVisit = liveVisitAt(late, 2, now)!;
      expect(lateVisit.kind, VisitKind.delayed);
      expect(lateVisit.delay, const Duration(minutes: 7));
    });

    test('the last open one without a time: next, but no time claimed', () {
      final t = _t([_left1, event(2, 'upcoming'), _left3]);
      final v = nextLiveStop(t, kobe(10, 25))!;
      expect(v.stop.sequence, 2);
      expect(v.visit.noTime, isTrue);
      expect(v.visit.awaitsOrder, isFalse);
    });

    test('all served: ends at the one served last', () {
      final t = _t([
        _left1,
        event(2, 'departed', arrived: kobe(10, 40), departed: kobe(10, 41)),
        _left3,
      ], status: 'completed');
      final v = _visits(t, kobe(10, 50));
      expect([for (final x in v) leftHow(x!)], [LeftHow.departed, LeftHow.departed, LeftHow.arrived]);
      expect(v.last!.event!.sequence, 2);
    });

    test('finished with one left out: never said to be served', () {
      final t = _t([_left1, event(2, 'upcoming'), _left3], status: 'completed');
      final v = liveVisitAt(t, 2, kobe(11, 30))!;
      expect(v.leftOut, isTrue);
      expect(v.terminal, isFalse);
      expect(liveVisitAt(t, 3, kobe(11, 30))!.terminal, isTrue);
    });

    test('at one of them, the other still open and last', () {
      final t = _t([_left1, event(2, 'upcoming', eta: kobe(10, 30)), event(3, 'arrived', arrived: kobe(10, 15))]);
      final v = _visits(t, kobe(10, 16));
      expect(nextLiveStop(t, kobe(10, 16))!.stop.sequence, 3);
      expect(busProgress(v, kobe(10, 16))!.atStop, isTrue);
      expect(v[1]!.terminal, isFalse);
      expect(nextStopIndex(v), 2);
    });

    test('both served at the same time: a fixed order, one end', () {
      Json at(int seq) => event(seq, 'departed', arrived: kobe(10, 15), departed: kobe(10, 17));
      final t = _t([_left1, at(3), at(2)]);
      expect([for (final s in stopsAsServed(t)) s.sequence], [1, 2, 3]);
      expect([for (final v in _visits(t, kobe(10, 20))) v!.terminal], [false, false, true]);
    });

    test('no planned times, no events', () {
      final json = _trip(const []);
      for (final s in json['trip_instance_stop'] as List) {
        (s as Map)['planned_arrival'] = null;
      }
      final t = TripInstance(json);
      expect(liveVisitAt(t, 2, kobe(10, 5))!.awaitsOrder, isTrue);
      expect(nextLiveStop(t, kobe(10, 5))!.stop.sequence, 1);
    });

    test('without the mark as before', () {
      final t = _t([_left1, event(2, 'upcoming'), event(3, 'upcoming')], anyOrder: const {});
      final v = _visits(t, kobe(10, 5));
      expect(nextStopIndex(v), 1);
      expect(v[1]!.time, kobe(10, 20));
      expect(v[2]!.terminal, isTrue);
      expect(v.any((x) => x!.anyOrder), isFalse);
    });
  });

  group('trip page', () {
    testWidgets('order open: a group, planned times as the plan', (tester) async {
      await _open(tester, _trip([_left1, event(2, 'upcoming'), event(3, 'upcoming')]), kobe(10, 19));
      expect(find.text('Left Shin-Kobe Station'), findsOneWidget);
      expect(find.text('The order of the last stops is still open'), findsOneWidget);
      expect(find.byType(AnyOrderHeader), findsOneWidget);
      expect(_in(2, 'Planned 10:20'), findsOneWidget);
      expect(_in(3, 'Planned 10:45'), findsOneWidget);
      expect(find.text('Destination'), findsNothing);
      expect(find.textContaining('soon', findRichText: true), findsNothing);
      expect(_row(tester, 2).isNext, isFalse);
      expect(_row(tester, 3).isNext, isFalse);
    });

    testWidgets('the engine gives a time: that stop is next, the other still open', (tester) async {
      await _open(
        tester,
        _trip([_left1, event(2, 'upcoming'), event(3, 'upcoming', eta: kobe(10, 15))]),
        kobe(10, 5),
        follow: 2,
      );
      expect(find.text('Between Shin-Kobe Station and School'), findsOneWidget);
      expect(find.text('School in about 10 min'), findsOneWidget);
      expect(_row(tester, 3).isNext, isTrue);
      expect(_in(2, 'Planned 10:20'), findsOneWidget);
      expect(find.byType(AnyOrderHeader), findsOneWidget);
    });

    testWidgets('one left: a line as usual, in the order served', (tester) async {
      await _open(tester, _trip([_left1, event(2, 'upcoming', eta: kobe(10, 40)), _left3]), kobe(10, 20));
      expect(find.byType(AnyOrderHeader), findsNothing);
      expect(find.text('Between School and Sannomiya'), findsOneWidget);
      expect(_row(tester, 2).isNext, isTrue);
      expect(_row(tester, 2).isLast, isTrue);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('live-stop-3'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('live-stop-2'))).dy),
      );
    });

    testWidgets('finished with one left out: no line to it, no arrival', (tester) async {
      await _open(tester, _trip([_left1, event(2, 'upcoming'), _left3], status: 'completed'), kobe(11, 0));
      expect(find.byType(AnyOrderHeader), findsNothing);
      expect(_in(2, 'Planned 10:20'), findsOneWidget);
      expect(_in(3, 'Arrived'), findsOneWidget);
      expect(_row(tester, 3).isLast, isTrue);
    });

    testWidgets('the last open one driven past: passed, not arrived', (tester) async {
      final past = {...event(2, 'passed'), 'passed_at': kobe(10, 30).toIso8601String()};
      await _open(tester, _trip([_left1, past, _left3]), kobe(10, 31));
      expect(find.text('Passed Sannomiya'), findsOneWidget);
      expect(_in(2, 'Passed'), findsOneWidget);
      expect(find.textContaining('Arrived'), findsNothing);
    });

    testWidgets('finished with none served, or cancelled: no destination', (tester) async {
      await _open(tester, _trip([_left1], status: 'completed'), kobe(11, 0));
      expect(find.text('Destination'), findsNothing);
      expect(find.byType(AnyOrderHeader), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await _open(tester, _trip(const [], status: 'cancelled'), kobe(9, 0));
      expect(find.text('Destination'), findsNothing);
      expect(find.byType(AnyOrderHeader), findsNothing);
    });

    testWidgets('read out: the open order with each stop', (tester) async {
      await _open(tester, _trip([_left1]), kobe(10, 5));
      expect(find.bySemanticsLabel(RegExp('^Sannomiya, In any order, Planned 10:20')), findsOneWidget);
    });

    testWidgets('a loop: start and end only once the end is known', (tester) async {
      final open = _trip([_left1]);
      (open['trip_instance_stop'] as List).last['stop_id'] = 's1';
      await _open(tester, open, kobe(10, 5));
      expect(_row(tester, 1).loop, isFalse);
      await tester.pumpWidget(const SizedBox());
      final served2 = _trip([_left1, event(2, 'departed', arrived: kobe(10, 15), departed: kobe(10, 17))]);
      (served2['trip_instance_stop'] as List).last['stop_id'] = 's1';
      await _open(tester, served2, kobe(10, 20));
      expect(_row(tester, 1).loop, isTrue);
    });

    testWidgets('without the mark: no group, the destination', (tester) async {
      await _open(tester, _trip([_left1], anyOrder: const {}), kobe(10, 5));
      expect(find.byType(AnyOrderHeader), findsNothing);
      expect(find.text('Between Shin-Kobe Station and Sannomiya'), findsOneWidget);
      expect(find.text('Destination'), findsOneWidget);
    });

    testWidgets('in Japanese', (tester) async {
      await _open(tester, _trip([_left1]), kobe(10, 5), lang: 'ja');
      expect(find.text('新神戸駅を出発しました'), findsOneWidget);
      expect(find.text('最後の停留所を回る順番はまだ決まっていません'), findsOneWidget);
      expect(find.text('順番は決まっていません'), findsOneWidget);
      expect(_in(2, '予定 10:20'), findsOneWidget);
    });
  });

  group('home', () {
    testWidgets('card: calm words while open, also when the plan is due', (tester) async {
      await _open(tester, _trip([_left1, event(2, 'upcoming')]), kobe(10, 19), follow: 2, screen: false);
      final card = find.byKey(const ValueKey('live-1:2'));
      Finder inCard(String t) => find.descendant(of: card, matching: find.text(t));
      expect(inCard('The order of the last stops is still open'), findsOneWidget);
      expect(inCard('Planned 10:20'), findsOneWidget);
      expect(inCard('On the way'), findsOneWidget);
      expect(find.descendant(of: card, matching: find.byKey(const ValueKey('stop-status'))), findsNothing);
      expect(find.descendant(of: card, matching: find.byKey(const ValueKey('bus-dot'))), findsNothing);
    });

    testWidgets('card: the time once the engine gives it', (tester) async {
      await _open(
        tester,
        _trip([_left1, event(2, 'upcoming', eta: kobe(10, 15))]),
        kobe(10, 5),
        follow: 2,
        screen: false,
      );
      expect(find.text('Arrives at Sannomiya at 10:15'), findsOneWidget);
      expect(find.text('Planned 10:20'), findsNothing);
    });

    testWidgets('card before the start: the plan, not an arrival', (tester) async {
      await _open(tester, _trip(const [], status: 'planned'), kobe(9, 0), follow: 3, screen: false);
      expect(find.text('Planned 10:45'), findsOneWidget);
      expect(find.textContaining('Arrives at School'), findsNothing);
    });

    testWidgets('card: finished, the stop left out', (tester) async {
      await _open(tester, _trip([_left1, _left3], status: 'completed'), kobe(11, 0), follow: 2, screen: false);
      final card = find.byKey(const ValueKey('live-1:2'));
      expect(find.text('Finished · Planned 10:20'), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Finished')), findsNothing);
    });

    testWidgets('card: a trip that never started, long after', (tester) async {
      await _open(tester, _trip(const [], status: 'planned'), kobe(12, 0), follow: 2, screen: false);
      expect(find.text('Not started · Planned 10:20'), findsOneWidget);
    });

    testWidgets('team card, in Japanese', (tester) async {
      final trip = {
        ..._trip([_left1]),
        'trip_instance_audience': [
          {'audience_id': 'a1'},
        ],
      };
      final api = FakeApi(joined: true)..liveTrips = [trip];
      api.subscriptions.add({
        ..._follow(2),
        'id': 'team',
        'trip_instance_id': null,
        'stop_sequence': null,
        'audience_id': 'a1',
        'stop_id': 's3',
      });
      await pumpApp(tester, api: api, now: kobe(10, 5), language: 'ja');
      final card = find.byKey(const ValueKey('team:team'));
      expect(find.descendant(of: card, matching: find.text('最後の停留所を回る順番はまだ決まっていません')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('予定 10:20')), findsOneWidget);
    });

    testWidgets('trip in the list: no next stop while open', (tester) async {
      await _open(tester, _trip([_left1]), kobe(10, 5), screen: false);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('live-live-1')), 200);
      expect(find.textContaining('The order of the last stops is still open'), findsOneWidget);
      expect(find.textContaining('Next:'), findsNothing);
    });
  });
}
