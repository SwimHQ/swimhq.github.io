import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/email_check.dart';
import 'package:swimbase/notifications/push.dart';
import 'package:swimbase/notifications/push_prompt.dart';

void main() {
  group('emailGate', () {
    test('confirmed people get everything', () {
      for (final type in ['coach', 'parent', 'swimmer', null]) {
        expect(emailGate(verified: true, accountType: type), EmailGate.open);
      }
    });

    test('parents who have not confirmed get the limited home', () {
      expect(
        emailGate(verified: false, accountType: 'parent'),
        EmailGate.limitedParent,
      );
    });

    test('coaches and swimmers who have not confirmed must confirm first', () {
      for (final type in ['coach', 'swimmer', null]) {
        expect(
          emailGate(verified: false, accountType: type),
          EmailGate.blocked,
        );
      }
    });
  });

  group('confirmEmailToken', () {
    test('reads the code from a confirm link', () {
      expect(
        confirmEmailToken(
          Uri.parse('https://swimhq.github.io/?token_hash=abc123&type=email'),
        ),
        'abc123',
      );
      expect(
        confirmEmailToken(
          Uri.parse('https://x.io/#token_hash=q&type=magiclink'),
        ),
        'q',
      );
    });

    test('leaves reset links and plain visits alone', () {
      expect(
        confirmEmailToken(
          Uri.parse('https://swimhq.github.io/?token_hash=abc&type=recovery'),
        ),
        isNull,
      );
      expect(confirmEmailToken(Uri.parse('https://swimhq.github.io/')), isNull);
      expect(
        confirmEmailToken(
          Uri.parse('https://swimhq.github.io/?invite=K7&as=parent'),
        ),
        isNull,
      );
    });
  });

  group('shouldAskForPush', () {
    final now = DateTime.utc(2026, 12, 20, 9);

    test('asks when this device has not been asked yet', () {
      expect(shouldAskForPush(PushStatus.notAsked, null, now: now), isTrue);
      expect(shouldAskForPush(PushStatus.iosHomeScreen, {}, now: now), isTrue);
    });

    test('does not ask when on, blocked or impossible', () {
      for (final s in [
        PushStatus.on,
        PushStatus.blocked,
        PushStatus.unsupported,
      ]) {
        expect(shouldAskForPush(s, null, now: now), isFalse);
      }
    });

    test('"Not now" keeps it away for a week', () {
      final snoozed = {
        pushPromptSnoozeKey: now.add(const Duration(days: 3)).toIso8601String(),
      };
      expect(shouldAskForPush(PushStatus.notAsked, snoozed, now: now), isFalse);
      final over = {
        pushPromptSnoozeKey: now
            .subtract(const Duration(days: 1))
            .toIso8601String(),
      };
      expect(shouldAskForPush(PushStatus.notAsked, over, now: now), isTrue);
    });
  });

  testWidgets('the question offers Not now and Turn on', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: PushPromptDialog(publicKey: 'key')),
    );
    expect(find.text('Turn on notifications?'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    expect(find.text('Turn on'), findsOneWidget);
  });

  testWidgets('iPhones are told to add SwimHQ to the Home Screen', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PushPromptDialog()));
    expect(find.text('Get notifications on your iPhone'), findsOneWidget);
    expect(find.textContaining('Add to Home Screen'), findsOneWidget);
  });
}
