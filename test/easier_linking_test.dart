import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/invite/invite_link.dart';
import 'package:swimbase/screens/invite_dialog.dart';
import 'package:swimbase/screens/link_requests.dart';
import 'package:swimbase/screens/sign_in_screen.dart';

void main() {
  final app = Uri.parse('https://swimhq.github.io/#/home');

  group('invite links', () {
    test('a link carries the code without the dash', () {
      expect(
        inviteUrl(app, 'KX7P-29QD', 'parent'),
        'https://swimhq.github.io/?invite=KX7P29QD&as=parent',
      );
    });

    test('the link is read back when the app opens', () {
      final invite = PendingInvite.fromUri(
        Uri.parse('https://swimhq.github.io/?invite=kx7p29qd&as=swimmer'),
      )!;
      expect(invite.code, 'KX7P29QD');
      expect(invite.role, 'swimmer');
      expect(invite.accountType, 'swimmer');
    });

    test('also after the # and with a coach invite', () {
      final invite = PendingInvite.fromUri(
        Uri.parse(
          'https://swimhq.github.io/#/?invite=KX7P-29QD&as=assistant_coach',
        ),
      )!;
      expect(invite.code, 'KX7P29QD');
      expect(invite.accountType, 'coach');
    });

    test('no invite, a broken code or an odd role', () {
      expect(PendingInvite.fromUri(app), isNull);
      expect(
        PendingInvite.fromUri(Uri.parse('https://x.io/?invite=ABC')),
        isNull,
      );
      expect(
        PendingInvite.fromUri(
          Uri.parse('https://x.io/?invite=ABCDEFGH&as=head_coach'),
        )!.role,
        isNull,
      );
    });

    test('kept in the account details through email confirmation', () {
      final invite = PendingInvite.fromMetadata({
        'invite_code': 'KX7P29QD',
        'invite_role': 'parent',
      })!;
      expect(invite.code, 'KX7P29QD');
      expect(PendingInvite.fromMetadata({'invite_code': null}), isNull);
      expect(PendingInvite.fromMetadata(null), isNull);
    });

    test('the message has the link first and the code as a fallback', () {
      final message = inviteMessage(
        appUri: app,
        code: 'KX7P-29QD',
        role: 'parent',
        forWhom: 'Lia Santos',
      );
      expect(message, contains('as a parent of Lia Santos'));
      expect(message, contains('?invite=KX7P29QD&as=parent'));
      expect(message, contains('type: KX7P-29QD'));
      expect(message, contains('works once'));
    });

    test('what an invite is for, in words', () {
      expect(
        inviteDescription(
          clubName: 'Laguna Lightning',
          role: 'parent',
          swimmerName: 'Lia Santos',
        ),
        'a parent of Lia Santos at Laguna Lightning',
      );
      expect(
        inviteDescription(clubName: 'LL', role: 'assistant_coach'),
        'a coach of LL',
      );
    });
  });

  group('find my child', () {
    test('request answers become messages', () {
      expect(linkRequestOutcome({'status': 'sent'}, 'Lia').$2, isTrue);
      expect(linkRequestOutcome({'status': 'already_sent'}, 'Lia').$2, isTrue);
      final wrong = linkRequestOutcome({
        'status': 'wrong_birthday',
        'tries_left': 1,
      }, 'Lia');
      expect(wrong.$2, isFalse);
      expect(wrong.$1, contains('1 try left'));
      expect(
        linkRequestOutcome({
          'status': 'wrong_birthday',
          'tries_left': 0,
        }, 'Lia').$1,
        contains('Try again tomorrow'),
      );
    });

    test('names are filtered by every word typed', () {
      final swimmers = [
        {'first_name': 'Lia', 'last_name': 'Santos'},
        {'first_name': 'Leo', 'last_name': 'Santos'},
        {'first_name': 'Ana', 'last_name': 'Reyes'},
      ];
      expect(filterSwimmerNames(swimmers, '').length, 3);
      expect(filterSwimmerNames(swimmers, 'santos').length, 2);
      expect(
        filterSwimmerNames(swimmers, 'santos li').single['first_name'],
        'Lia',
      );
    });

    test('labels', () {
      expect(linkRequestLabel('parent', 'Lia Santos'), 'Parent of Lia Santos');
      expect(
        linkRequestLabel('swimmer', 'Leo Santos'),
        'Swimmer login for Leo Santos',
      );
    });
  });

  testWidgets('an invite link opens on "create account" as a parent', (
    tester,
  ) async {
    PendingInvite.current = const PendingInvite('KX7P29QD', role: 'parent');
    addTearDown(() => PendingInvite.current = null);
    await tester.pumpWidget(const MaterialApp(home: SignInScreen()));
    expect(find.text("You've been invited to a swim club"), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
  });

  testWidgets('find my child starts with the club search', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: FindMyChildScreen(asSwimmer: false)),
    );
    expect(find.text("Find my child's club"), findsOneWidget);
    expect(find.text('Type the club or school name'), findsOneWidget);
  });
}
