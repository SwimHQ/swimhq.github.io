import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/club_tab.dart';
import 'package:swimbase/widgets/group_coaches.dart';
import 'package:swimbase/widgets/my_profile_card.dart';

import 'support/pretend_supabase.dart';

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  testWidgets('a training group shows its coaches\' nicknames', (tester) async {
    tables['group_coaches'] = [
      {'user_id': 'u1'},
      {'user_id': 'u2'},
    ];
    tables['profiles'] = [
      {'id': 'u1', 'full_name': 'Ana Cruz', 'nickname': 'Annie'},
      {'id': 'u2', 'full_name': 'Ben Lim', 'nickname': null},
    ];
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: GroupCoachesTile(groupId: 'g1')),
      ),
    );
    await settle(tester);
    expect(
      find.text('Coaches in charge: Coach Annie and Coach Ben'),
      findsOneWidget,
    );
  });

  Future<void> openClub(WidgetTester tester, String role) async {
    tables['club_members'] = [
      {'id': 'm1', 'user_id': 'u1', 'role': 'assistant_coach'},
    ];
    tables['profiles'] = [
      {
        'id': 'u1',
        'full_name': 'Ana Cruz',
        'email': 'ana@example.com',
        'nickname': 'Annie',
      },
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClubTab(
            club: Membership(
              clubId: 'c1',
              clubName: 'Test Club',
              clubStatus: 'approved',
              role: role,
              canCreateGroups: false,
              canMoveSwimmers: false,
            ),
            onRoleChanged: () {},
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Ana Cruz "Annie"'), findsOneWidget);
  }

  testWidgets('the head coach changes a coach\'s nickname', (tester) async {
    await openClub(tester, 'head_coach');
    await tester.ensureVisible(find.text('Change nickname'));
    await tester.tap(find.text('Change nickname'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Nickname'),
      'coach Ann',
    );
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(sent['set_coach_nickname'], {
      'p_member_id': 'm1',
      'p_nickname': 'Ann',
    });
  });

  testWidgets('other coaches can\'t change it', (tester) async {
    await openClub(tester, 'assistant_coach');
    expect(find.text('Change nickname'), findsNothing);
  });

  final box = find.widgetWithText(TextField, 'Nickname (optional)');

  testWidgets('a coach sets a nickname in My details', (tester) async {
    ProfileEdit? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => saved = await showDialog<ProfileEdit>(
              context: context,
              builder: (_) => const EditProfileDialog(
                name: 'Ana Cruz',
                phone: '',
                askNickname: true,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(box, 'Coach Annie');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved?.nickname, 'Annie');
  });

  testWidgets('parents and swimmers don\'t get the nickname box', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: EditProfileDialog(name: 'Pat', phone: ''),
        ),
      ),
    );
    expect(box, findsNothing);
  });
}
