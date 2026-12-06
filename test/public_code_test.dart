// Resolving a public code (rider-app#129): an imported stop's code comes
// back without routes since server#175; route and Office codes as before.
import 'dart:convert';

import 'package:buspilot_rider/src/data/supabase_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fakes/fake_areas.dart';

/// A [SupabaseApi] whose RPCs answer from [answers] (by function name),
/// recording the functions called in [called].
SupabaseApi _api(Map<String, Object?> answers, List<String> called) {
  final client = SupabaseClient(
    'https://supabase.example',
    'anon',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((request) async {
      final name = request.url.pathSegments.last;
      called.add(name);
      return http.Response(
        jsonEncode(answers[name] ?? const []),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
  return SupabaseApi(client);
}

void main() {
  test('an imported stop without route refs: no routes from the server', () async {
    final called = <String>[];
    final api = _api({
      'resolve_public_code_ref': [
        {'kind': 'stop', 'ref': toyamaRef('stop-eki-2'), 'feed_key': toyamaOp, 'route_refs': null},
      ],
    }, called);
    final target = (await api.resolvePublicCode('5f11dww'))!;
    expect([target.kind, target.id, target.operatorId], ['stop', toyamaRef('stop-eki-2'), toyamaOp]);
    expect(target.routeIds, isNull, reason: 'the app takes them from the area file');
    expect(called, ['resolve_public_code_ref']);
  });

  test('an imported stop with route refs (before server#175): those routes', () async {
    final called = <String>[];
    final api = _api({
      'resolve_public_code_ref': [
        {
          'kind': 'stop',
          'ref': toyamaRef('stop-eki-2'),
          'feed_key': toyamaOp,
          'route_refs': [toyamaRef('route-west')],
        },
      ],
    }, called);
    expect((await api.resolvePublicCode('5f11dww'))!.routeIds, [toyamaRef('route-west')]);
  });

  test('an imported route code: its own ref, as before', () async {
    final called = <String>[];
    final api = _api({
      'resolve_public_code_ref': [
        {
          'kind': 'route',
          'ref': toyamaRef('route-west'),
          'feed_key': toyamaOp,
          'route_refs': [toyamaRef('route-west')],
        },
      ],
    }, called);
    final target = (await api.resolvePublicCode('r5hn21b'))!;
    expect([target.kind, target.id, target.operatorId], ['route', toyamaRef('route-west'), toyamaOp]);
    expect(target.routeIds, [toyamaRef('route-west')]);
    expect(called, ['resolve_public_code_ref']);
  });

  test('an Office code: the plain answer, with its route ids', () async {
    final called = <String>[];
    final api = _api({
      'resolve_public_code_ref': [
        {'kind': 'stop', 'ref': null, 'feed_key': null, 'route_refs': null},
      ],
      'resolve_public_code': [
        {
          'kind': 'stop',
          'id': 's3',
          'operator_id': 'op-1',
          'route_ids': ['r-1', 'r-2'],
        },
      ],
    }, called);
    final target = (await api.resolvePublicCode('5f11dww'))!;
    expect([target.kind, target.id, target.operatorId], ['stop', 's3', 'op-1']);
    expect(target.routeIds, ['r-1', 'r-2']);
    expect(called, ['resolve_public_code_ref', 'resolve_public_code']);
  });
}
