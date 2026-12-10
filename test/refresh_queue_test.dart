import 'dart:async';

import 'package:buspilot_rider/src/state/refresh_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one at a time; requests meanwhile run once more at the most asked level', () async {
    final runs = <RefreshLevel>[];
    final gate = Completer<void>();
    final queue = RefreshQueue((level) async {
      runs.add(level);
      await gate.future;
    });
    final first = queue.request(RefreshLevel.live);
    expect(queue.inflight, isNotNull);
    final second = queue.request(RefreshLevel.trips);
    final third = queue.request(RefreshLevel.catalog);
    final fourth = queue.request(RefreshLevel.live);
    expect(identical(first, second) && identical(second, third) && identical(third, fourth), isTrue);
    gate.complete();
    await first;
    expect(runs, [RefreshLevel.live, RefreshLevel.catalog]);
    expect(queue.inflight, isNull);

    // again() from inside a run (an unknown trip) runs afterwards.
    runs.clear();
    late final RefreshQueue q2;
    q2 = RefreshQueue((level) async {
      runs.add(level);
      if (runs.length == 1) q2.again(RefreshLevel.trips);
    });
    await q2.request(RefreshLevel.live);
    expect(runs, [RefreshLevel.live, RefreshLevel.trips]);
  });

  test('a failing run ends the queue and the next request runs', () async {
    final queue = RefreshQueue((level) async => throw StateError('x'));
    await expectLater(queue.request(RefreshLevel.live), throwsStateError);
    expect(queue.inflight, isNull);
  });
}
