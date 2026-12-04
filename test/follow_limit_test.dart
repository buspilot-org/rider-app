// The server's limits (100 follows per device and the like, server#130):
// a plain message instead of the generic error (rider-app#96).
import 'package:buspilot_rider/src/data/api.dart';
import 'package:buspilot_rider/src/l10n/app_localizations_en.dart';
import 'package:buspilot_rider/src/l10n/app_localizations_ja.dart';
import 'package:buspilot_rider/src/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes/fake_api.dart';
import 'fakes/harness.dart';

void main() {
  setUpAll(initTimeZones);

  group('LimitException.fromPostgres', () {
    test('a count limit: key and number from the hint', () {
      final e = LimitException.fromPostgres(
        code: '54000',
        message: 'limit exceeded: follows per device (at most 100)',
        hint: 'limit:follows_per_device:100',
      )!;
      expect(e.key, LimitException.followsPerDevice);
      expect(e.max, 100);
    });

    test('routes per follow', () {
      final e = LimitException.fromPostgres(code: '54000', hint: 'limit:routes_per_follow:50')!;
      expect(e.key, LimitException.routesPerFollow);
      expect(e.max, 50);
    });

    test('a 54000 without a hint the app reads is still a limit', () {
      final e = LimitException.fromPostgres(code: '54000', message: 'limit exceeded', hint: 'something else')!;
      expect(e.key, '');
      expect(e.max, isNull);
    });

    test('size constraints: trigger, push token, others', () {
      expect(
        LimitException.fromPostgres(
          code: '23514',
          message: 'new row for relation "subscription" violates check constraint "subscription_trigger_value_size"',
        )!.key,
        LimitException.triggerValue,
      );
      final token = LimitException.fromPostgres(
        code: '23514',
        message: 'new row for relation "device" violates check constraint "device_push_token_size"',
      )!;
      expect(token.key, LimitException.pushToken);
      expect(token.max, 1024);
      expect(
        LimitException.fromPostgres(code: '23514', message: 'violates check constraint "stop_name_size"')!.key,
        'stop_name_size',
      );
    });

    test('other errors are no limit', () {
      expect(
        LimitException.fromPostgres(code: '23514', message: 'violates check constraint "subscription_scope_check"'),
        isNull,
      );
      expect(LimitException.fromPostgres(code: '23505', message: 'duplicate key'), isNull);
      expect(LimitException.fromPostgres(code: '42501', message: 'permission denied'), isNull);
      expect(LimitException.fromPostgres(code: null, message: null, hint: null), isNull);
    });
  });

  group('the message', () {
    final en = AppLocalizationsEn();
    final ja = AppLocalizationsJa();

    test('100 follows', () {
      const e = LimitException(LimitException.followsPerDevice, max: 100);
      expect(limitMessage(en, e), 'This phone follows 100 stops and buses, the most it can. Stop following one to add another.');
      expect(limitMessage(ja, e), 'この端末でフォローできる停留所とバスは、合わせて100件までです。追加するには、どれかのフォローをやめてください。');
    });

    test('routes per follow and the trigger', () {
      expect(
        limitMessage(en, const LimitException(LimitException.routesPerFollow, max: 50)),
        'One follow can have at most 50 routes. Choose fewer routes.',
      );
      expect(limitMessage(en, const LimitException(LimitException.triggerValue)), en.limitTrigger);
    });

    test('an unknown key, or a known one without its number: the plain generic text', () {
      for (final e in const [
        LimitException('posts_per_day', max: 500),
        LimitException(''),
        LimitException(LimitException.followsPerDevice),
        LimitException(LimitException.pushToken, max: 1024),
      ]) {
        expect(limitMessage(en, e), en.limitGeneric);
        expect(limitMessage(ja, e), ja.limitGeneric);
      }
    });
  });

  group('following a stop', () {
    Future<void> openStopAndSave(WidgetTester tester) async {
      await tester.tap(find.text('Morning route A').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stop-4')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-alert')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }

    testWidgets('at 100 follows: says so and stays on the screen', (tester) async {
      final api = FakeApi(joined: true)..saveError = const LimitException(LimitException.followsPerDevice, max: 100);
      await pumpApp(tester, api: api);
      await openStopAndSave(tester);
      expect(find.text('This phone follows 100 stops and buses, the most it can. Stop following one to add another.'), findsOneWidget);
      expect(find.text('Something went wrong. Please try again.'), findsNothing);
      expect(find.byKey(const Key('save-alert')), findsOneWidget);
      expect(api.subscriptions, isEmpty);
    });

    testWidgets('an unknown limit: the plain generic text, not the server\'s', (tester) async {
      final api = FakeApi(joined: true)..saveError = const LimitException('something_new', max: 7);
      await pumpApp(tester, api: api);
      await openStopAndSave(tester);
      expect(
        find.text('This is more than Buspilot can save. Remove something you no longer need and try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('something_new'), findsNothing);
    });
  });
}
