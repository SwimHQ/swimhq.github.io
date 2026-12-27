import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart' show brandTheme;
import 'package:swimbase/screens/parent_consent_screen.dart';

const ana = ChildToAgree(
  swimmerId: 'a',
  name: 'Ana Reef',
  clubName: 'Wave Club',
);
const ben = ChildToAgree(
  swimmerId: 'b',
  name: 'Ben Reef',
  clubName: 'Lane Club',
);

void main() {
  Future<void> open(
    WidgetTester tester,
    List<ChildToAgree> children, {
    Future<void> Function(List<String> ids)? save,
    Future<void> Function()? signOut,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ParentConsentScreen(
                  children: children,
                  save: save,
                  signOut: signOut,
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  final agree = find.widgetWithText(FilledButton, 'Agree and continue');

  test('a row from the database', () {
    final c = ChildToAgree.fromRow({
      'swimmer_id': 'a',
      'first_name': 'Ana',
      'last_name': 'Reef',
      'club_name': 'Wave Club',
    });
    expect((c.swimmerId, c.name, c.clubName), ('a', 'Ana Reef', 'Wave Club'));
  });

  testWidgets('every child needs their own tick', (tester) async {
    List<String>? saved;
    await open(tester, [ana, ben], save: (ids) async => saved = ids);
    expect(find.textContaining("I am Ana Reef's parent"), findsOneWidget);
    expect(find.textContaining('I agree to Lane Club'), findsOneWidget);

    await tap(tester, find.byType(Checkbox).first);
    expect(tester.widget<FilledButton>(agree).onPressed, isNull);
    await tap(tester, find.byType(Checkbox).last);
    await tap(tester, agree);
    expect(saved, ['a', 'b']);
    expect(find.byType(ParentConsentScreen), findsNothing);
  });

  testWidgets('going back doesn\'t skip it, signing out does', (tester) async {
    var signedOut = false;
    await open(tester, [ana], signOut: () async => signedOut = true);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ParentConsentScreen), findsOneWidget);
    await tap(tester, find.text('Sign out'));
    expect(signedOut, isTrue);
    expect(find.byType(ParentConsentScreen), findsNothing);
  });

  testWidgets('stays open and says so when saving fails', (tester) async {
    await open(tester, [ana], save: (_) async => throw Exception('offline'));
    await tap(tester, find.byType(Checkbox));
    await tap(tester, agree);
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(tester.widget<FilledButton>(agree).onPressed, isNotNull);
  });

  testWidgets('labels and contrast pass on a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, [ana, ben]);
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });
}
