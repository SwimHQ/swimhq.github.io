import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/bulk_add_swimmers.dart';

void main() {
  group('parseBirthday', () {
    final today = DateTime(2026, 11, 28);
    test('reads day/month/year in several styles', () {
      expect(parseBirthday('14/03/2013', today: today), DateTime(2013, 3, 14));
      expect(parseBirthday('4-3-2013', today: today), DateTime(2013, 3, 4));
      expect(parseBirthday('04.03.13', today: today), DateTime(2013, 3, 4));
      expect(parseBirthday(' 1 12 2010 ', today: today), DateTime(2010, 12, 1));
    });
    test('rejects impossible and future dates', () {
      expect(parseBirthday('31/02/2013', today: today), isNull);
      expect(parseBirthday('13/13/2013', today: today), isNull);
      expect(parseBirthday('01/12/2026', today: today), isNull);
      expect(parseBirthday('2013-03-14', today: today), isNull);
      expect(parseBirthday('', today: today), isNull);
    });
  });

  testWidgets('lists the names with what the results say', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => addSwimmersFromResults(
              context,
              club: Membership(
                clubId: 'c',
                clubName: 'Club',
                clubStatus: 'approved',
                role: 'head_coach',
                canCreateGroups: true,
                canMoveSwimmers: true,
              ),
              candidates: [
                NewSwimmerCandidate(
                  key: 'ana cruz',
                  firstName: 'Ana',
                  lastName: 'Cruz',
                  gender: 'female',
                  age: 12,
                  team: 'XSSJ',
                ),
                NewSwimmerCandidate(
                  key: 'ben lim',
                  firstName: 'Ben',
                  lastName: 'Lim',
                  gender: null,
                  age: 14,
                  team: 'XSSJ',
                ),
              ],
              groups: const [],
              meetDate: DateTime(2026, 11, 21),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Add swimmers from the results'), findsOneWidget);
    expect(find.text('XSSJ  ·  age 12 at the meet'), findsOneWidget);
    expect(find.text('Add 2 swimmers'), findsOneWidget);

    // Untick Ben (the last box is "a parent or guardian agreed").
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    expect(find.text('Add 1 swimmer'), findsOneWidget);

    // A birthday that doesn't fit the printed age gets a warning.
    await tester.enterText(
      find.widgetWithText(TextField, 'Birthday'),
      '01/01/2000',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('the results say 12'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Birthday'),
      '01/06/2014',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('the results say'), findsNothing);

    // Nobody is added before the coach says the parents agreed.
    await tester.tap(find.text('Add 1 swimmer'));
    await tester.pump();
    expect(find.textContaining('Tick the box at the end'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
