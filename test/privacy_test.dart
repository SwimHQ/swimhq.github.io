import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/invite/invite_link.dart';
import 'package:swimbase/legal.dart';
import 'package:swimbase/screens/school_screen.dart';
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
    expect(termsUrl.toString(), 'https://swimhq.github.io/terms.html');
    expect(
      clubDataTermsUrl.toString(),
      'https://swimhq.github.io/club-data-terms.html',
    );
    expect(ownLoginAge, 13);
  });

  testWidgets('sign in shows the privacy and delete links', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SignInScreen()));
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.text('Delete an account'), findsOneWidget);
    expect(find.text('Terms of use'), findsOneWidget);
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
    expect(find.text('Read the terms of use'), findsOneWidget);
    expect(find.textContaining('terms of use and privacy'), findsOneWidget);
    await tester.ensureVisible(box);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(box).value, isTrue);
  });

  testWidgets('registering a club needs the club data terms ticked', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => askNewClubOrSchool(context, school: false),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Read the club data terms'), findsOneWidget);
    FilledButton register() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Register'),
    );
    expect(register().onPressed, isNull);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(register().onPressed, isNotNull);
  });
}
