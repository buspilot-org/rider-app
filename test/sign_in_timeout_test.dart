// The 15 seconds for a call to the server don't count the time a person
// needs for the captcha box (rider-app#219).
import 'dart:async';
import 'dart:convert';

import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/data/supabase_api.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A [SupabaseApi] whose server signs in at once and answers RPCs from
/// [answers]; the functions named in [silent] never answer, and each answer
/// takes [delay]. [called] records the last part of each address.
SupabaseApi _api(
  List<String> called, {
  Map<String, Object?> answers = const {},
  Set<String> silent = const {},
  Duration delay = Duration.zero,
  bool Function()? refuseToken,
}) {
  final client = SupabaseClient(
    'https://supabase.example',
    'anon',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((request) {
      final name = request.url.pathSegments.last;
      called.add(name);
      if (silent.contains(name)) return Completer<http.Response>().future;
      final body = name == 'signup'
          ? {
              'access_token': 'header.${base64Url.encode(utf8.encode('{"exp":4102444800}'))}.signature',
              'token_type': 'bearer',
              'expires_in': 3600,
              'refresh_token': 'refresh',
              'user': {
                'id': '00000000-0000-4000-8000-000000000001',
                'aud': 'authenticated',
                'app_metadata': <String, Object?>{},
                'user_metadata': <String, Object?>{},
                'created_at': '2026-12-25T00:00:00Z',
                'is_anonymous': true,
              },
            }
          : answers[name] ?? const <Object?>[];
      final refused = name == 'signup' && (refuseToken?.call() ?? false);
      return Future.delayed(
        delay,
        () => http.Response(
          jsonEncode(refused ? {'error_code': 'captcha_failed', 'msg': 'captcha refused'} : body),
          refused ? 400 : 200,
          request: request,
          headers: {'content-type': 'application/json'},
        ),
      );
    }),
  );
  return SupabaseApi(client);
}

const _route = '00000000-0000-4000-8000-0000000000a1';

void main() {
  /// Runs [call] with a captcha the person solves after two minutes.
  (Object? result, Object? error) slowPerson(
    FakeAsync async,
    SupabaseApi api,
    Future<Object?> Function() call, {
    Duration after = Duration.zero,
  }) {
    final token = Completer<String?>();
    api.captchaToken = () => token.future;
    Object? result, error;
    unawaited(call().then((r) => result = r, onError: (Object e) => error = e));
    async.elapse(const Duration(minutes: 2));
    expect([result, error], [null, null], reason: 'still waiting for the person');
    token.complete('token');
    async.elapse(after);
    async.flushMicrotasks();
    return (result, error);
  }

  test('the first start waits for a person who needs two minutes', () {
    fakeAsync((async) {
      final called = <String>[];
      final api = _api(called);
      final (result, error) = slowPerson(async, api, api.ensureSignedIn, after: const Duration(seconds: 1));
      expect(error, isNull);
      expect(result, '00000000-0000-4000-8000-000000000001');
      expect(called, ['signup']);
    });
  });

  test('a sign-in the server does not answer still ends after 15 seconds', () {
    fakeAsync((async) {
      final api = _api([], silent: {'signup'});
      final (_, error) = slowPerson(async, api, api.ensureSignedIn, after: const Duration(seconds: 16));
      expect(error, isA<OfflineException>());
    });
  });

  test('a retry on a slow link gets the answer of the first sign-in, no second user', () {
    fakeAsync((async) {
      final called = <String>[];
      final api = _api(called, delay: const Duration(seconds: 20));
      final (_, error) = slowPerson(async, api, api.ensureSignedIn, after: const Duration(seconds: 16));
      expect(error, isA<OfflineException>());
      Object? result;
      unawaited(api.ensureSignedIn().then((r) => result = r));
      async.elapse(const Duration(seconds: 5));
      expect(result, '00000000-0000-4000-8000-000000000001');
      expect(called, ['signup']);
      // And later calls use the session.
      unawaited(api.ensureSignedIn());
      async.elapse(const Duration(seconds: 1));
      expect(called, ['signup']);
    });
  });

  test('a refused token: the person has time for the second box too', () {
    fakeAsync((async) {
      final called = <String>[];
      var refusals = 1;
      final api = _api(called, refuseToken: () => refusals-- > 0);
      final boxes = <Completer<String?>>[];
      api.captchaToken = () => (boxes..add(Completer())).last.future;
      Object? result, error;
      unawaited(api.ensureSignedIn().then((r) => result = r, onError: (Object e) => error = e));
      async.elapse(const Duration(minutes: 1));
      boxes[0].complete('expired');
      async.elapse(const Duration(minutes: 2));
      expect([boxes.length, result, error], [2, null, null]);
      boxes[1].complete('fresh');
      async.elapse(const Duration(seconds: 1));
      expect([result, error], ['00000000-0000-4000-8000-000000000001', null]);
      expect(called, ['signup', 'signup']);
    });
  });

  test('no token: the sign-in fails as offline, and the next one asks again', () {
    fakeAsync((async) {
      final api = _api([]);
      var asked = 0;
      api.captchaToken = () async {
        asked++;
        return null;
      };
      for (var i = 1; i <= 2; i++) {
        Object? error;
        unawaited(api.ensureSignedIn().then((_) {}, onError: (Object e) => error = e));
        async.elapse(const Duration(seconds: 1));
        expect([asked, error], [i, isA<OfflineException>()]);
      }
    });
  });

  test('joining with a code waits for the person, not for the server', () {
    fakeAsync((async) {
      final api = _api([], answers: {
        'redeem_invite_code': [
          {'status': 'joined', 'operator_id': 'op'},
        ],
      });
      final (result, error) =
          slowPerson(async, api, () => api.redeemInviteCode('CODE'), after: const Duration(seconds: 1));
      expect(error, isNull);
      expect((result! as RedeemResult).status, RedeemStatus.joined);
    });
    fakeAsync((async) {
      final api = _api([], silent: {'redeem_invite_code'});
      final (_, error) =
          slowPerson(async, api, () => api.redeemInviteCode('CODE'), after: const Duration(seconds: 16));
      expect(error, isA<OfflineException>());
    });
  });

  test('adding a public route waits for the person, not for the server', () {
    fakeAsync((async) {
      final api = _api([], answers: {
        'join_public_route': [
          {'status': 'joined'},
        ],
      });
      final (result, error) =
          slowPerson(async, api, () => api.joinPublicRoute(_route), after: const Duration(seconds: 1));
      expect(error, isNull);
      expect(result, PublicJoinStatus.joined);
    });
    fakeAsync((async) {
      final api = _api([], silent: {'join_public_route'});
      final (_, error) =
          slowPerson(async, api, () => api.joinPublicRoute(_route), after: const Duration(seconds: 16));
      expect(error, isA<OfflineException>());
    });
  });
}
