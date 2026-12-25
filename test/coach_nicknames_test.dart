import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
