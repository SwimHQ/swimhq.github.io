import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/invite/invite_link.dart';
import 'package:swimbase/legal.dart';
import 'package:swimbase/screens/sign_in_screen.dart';

void main() {
  test('the pages live on the SwimHQ website', () {
    expect(
      privacyPolicyUrl.toString(),
      'https://swimhq.github.io/privacy.html',
    );
    expect(
      deleteAccountUrl.toString(),
      'https://swimhq.github.io/delete-account.html',
    );
    expect(ownLoginAge, 13);
  });

  testWidgets('sign in shows the privacy and delete links', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SignInScreen()));
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.text('Delete an account'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('creating an account asks to agree to the policy', (
    tester,
  ) async {
    PendingInvite.current = const PendingInvite('KX7P29QD', role: 'parent');
    addTearDown(() => PendingInvite.current = null);
    await tester.pumpWidget(const MaterialApp(home: SignInScreen()));
    final box = find.byType(CheckboxListTile);
    expect(box, findsOneWidget);
    expect(tester.widget<CheckboxListTile>(box).value, isFalse);
    expect(find.textContaining('13 or older'), findsOneWidget);
    expect(find.text('Read the privacy policy'), findsOneWidget);
    await tester.ensureVisible(box);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(box).value, isTrue);
  });
}
