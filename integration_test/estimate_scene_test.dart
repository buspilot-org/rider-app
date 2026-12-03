// A scene for screenshots of the estimated bus (rider-app#80) with a real
// map: the demo route on fake data (no server, nothing is written), timetable
// only, with the Buspilot map style. The clock starts at START (07:37 by
// default, the 07:30 trip on its way by the timetable) and runs on. The
// screen stays open for HOLD seconds, so it can be looked at and tapped
// (follow mode, pan) in the simulator:
//
//   flutter test integration_test/estimate_scene_test.dart -d <simulator> \
//     --dart-define=SCENE=true --dart-define=START=07:37 --dart-define=LANG=ja
//
// Without SCENE=true it is skipped, so a run of all integration tests does
// not hold the screen for minutes.
import 'package:buspilot_rider/src/app.dart';
import 'package:buspilot_rider/src/config.dart';
import 'package:buspilot_rider/src/data/ewkb.dart';
import 'package:buspilot_rider/src/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/fakes/fake_api.dart';
import '../test/fakes/harness.dart';

const _start = String.fromEnvironment('START', defaultValue: '07:37');
const _lang = String.fromEnvironment('LANG', defaultValue: 'ja');
const _hold = int.fromEnvironment('HOLD', defaultValue: 180);
const _scene = bool.fromEnvironment('SCENE');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Taps and pans in the simulator reach the app while the scene is held.
  binding.shouldPropagateDevicePointerEvents = true;

  testWidgets('estimated bus on the route map', (tester) async {
    initTimeZones();
    final [h, m] = [for (final p in _start.split(':')) int.parse(p)];
    // 2026-11-23 in Kobe, running on from START.
    final base = DateTime.utc(2026, 11, 23, h - 9, m);
    final started = DateTime.now();
    final api = FakeApi(joined: true)
      ..routeVisibility = 'public'
      ..stopLocations = {
        's1': const LngLat(135.1955, 34.7069),
        's2': const LngLat(135.1912, 34.6983),
        's3': const LngLat(135.1955, 34.6946),
        's4': const LngLat(135.1867, 34.6894),
        's5': const LngLat(135.1800, 34.6950),
      };
    final state = AppState(
      api: api,
      store: await freshStore(language: _lang),
      clock: () => base.add(DateTime.now().difference(started)),
      phoneLanguage: () => _lang,
      mapStyleUrl: AppConfig.buspilotMapStyle,
      mapStyleUrlDark: AppConfig.buspilotMapStyleDark,
    );
    await tester.pumpWidget(RiderApp(state: state));
    await state.start();
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text(_lang == 'ja' ? '朝便A' : 'Morning route A'));
    for (var i = 0; i < _hold * 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }, skip: !_scene, timeout: const Timeout(Duration(minutes: 10)));
}
