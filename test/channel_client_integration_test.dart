// Runs only against a real Centrifugo (server deploy/centrifugo/config.json),
// with tokens made outside the test:
//
//   CENTRIFUGO_TEST_WS=ws://127.0.0.1:8000/connection/websocket
//   CENTRIFUGO_TEST_API=http://127.0.0.1:9000/api
//   CENTRIFUGO_TEST_API_KEY=…  CENTRIFUGO_TEST_CONNECTION=<jwt sub=u1>
//   CENTRIFUGO_TEST_SUB=<jwt sub=u1 channel=route:test_1>
//
// Skipped otherwise (CI has no Centrifugo).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:buspilot_rider/src/data/channel_client.dart';
import 'package:buspilot_rider/src/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  final env = Platform.environment;
  final ws = env['CENTRIFUGO_TEST_WS'];
  const channel = 'route:test_1';

  Future<void> api(Map<String, Object?> command) async {
    final res = await http.post(
      Uri.parse('${env['CENTRIFUGO_TEST_API']}/batch'),
      headers: {'X-API-Key': env['CENTRIFUGO_TEST_API_KEY']!, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'commands': [command],
      }),
    );
    expect(res.statusCode, 200, reason: res.body);
    expect(res.body, isNot(contains('"error"')));
  }

  test(
    'cached first publication, fossil deltas and a server unsubscribe',
    () async {
      final view = {
        'v': 1,
        'part': 'live',
        'trips': [
          for (var i = 0; i < 20; i++) {'id': 't$i', 'status': 'planned', 'headsign': '駅前 $i'},
        ],
      };
      // Published before anyone subscribes: the subscriber gets it from the cache.
      await api({
        'publish': {'channel': channel, 'data': view, 'delta': true},
      });

      final states = <bool>[];
      final data = StreamController<Json>();
      final unsubscribed = Completer<void>();
      var tokenAsked = 0;
      final conn = CentrifugeConnection(
        url: ws!,
        token: env['CENTRIFUGO_TEST_CONNECTION']!,
        getToken: () async => env['CENTRIFUGO_TEST_CONNECTION'],
        onState: states.add,
        onClosed: () {},
      );
      conn.connect();
      conn.subscribe(
        channel,
        token: env['CENTRIFUGO_TEST_SUB']!,
        getToken: () async {
          tokenAsked++;
          return null;
        },
        onData: data.add,
        onUnsubscribed: unsubscribed.complete,
      );
      final got = StreamIterator(data.stream);
      expect(await got.moveNext().timeout(const Duration(seconds: 5)), isTrue);
      expect(got.current, view);

      // A changed view arrives whole (the client applies the delta).
      final next = {
        ...view,
        'trips': [
          ...(view['trips']! as List).skip(1),
          {'id': 't20', 'status': 'active', 'headsign': '駅前 20'},
        ],
      };
      await api({
        'publish': {'channel': channel, 'data': next, 'delta': true},
      });
      expect(await got.moveNext().timeout(const Duration(seconds: 5)), isTrue);
      expect(got.current, next);
      expect(states, contains(true));

      // Revoked: the server unsubscribes the user.
      await api({
        'unsubscribe': {'channel': channel, 'user': 'u1'},
      });
      await unsubscribed.future.timeout(const Duration(seconds: 5));
      expect(tokenAsked, 0);
      conn.close();
    },
    skip: ws == null ? 'needs CENTRIFUGO_TEST_WS' : false,
  );
}
