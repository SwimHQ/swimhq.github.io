import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/time_form.dart';

Membership member(String role) => Membership(
  clubId: 'c',
  clubName: 'Club',
  clubStatus: 'approved',
  role: role,
  canCreateGroups: false,
  canMoveSwimmers: false,
);

final ana = Swimmer(
  id: 's1',
  firstName: 'Ana',
  lastName: 'Reyes',
  birthDate: DateTime(2013, 5, 1),
  gender: 'female',
);

final parentTime = SwimResult.fromUnofficialRow({
  'id': 'u1',
  'swimmer_id': 's1',
  'course': 'scm',
  'stroke': 'free',
  'distance': 50,
  'time_cs': 2510,
  'meet_name': 'Summer Splash',
  'swim_date': '2026-11-20',
  'created_at': '2026-11-21T02:00:00Z',
  'entered_by_name': 'Rosa Reyes',
});

void tallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

void main() {
  test('a parent-entered row is unofficial and keeps who typed it', () {
    expect(parentTime.official, isFalse);
    expect(parentTime.enteredByName, 'Rosa Reyes');
    expect(parentTime.event, const SwimEvent('free', 50));
    final coachTime = SwimResult.fromRow({
      'id': 'r1',
      'swimmer_id': 's1',
      'course': 'scm',
      'stroke': 'free',
      'distance': 50,
      'time_cs': 2600,
      'meet_name': 'X',
      'swim_date': '2026-11-20',
    });
    expect(coachTime.official, isTrue);
  });

  testWidgets('a parent adds an unofficial time', (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: TimeFormScreen(
          club: member('parent'),
          swimmers: [ana],
          unofficial: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Add an unofficial time'), findsOneWidget);
    expect(find.textContaining('saved as unofficial'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('a coach checks a parent\'s time and can make it official', (
    tester,
  ) async {
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: TimeFormScreen(
          club: member('assistant_coach'),
          swimmers: [ana],
          result: parentTime,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Parent-entered time'), findsOneWidget);
    expect(find.textContaining('Entered by Rosa Reyes'), findsOneWidget);
    expect(find.text('Make official'), findsOneWidget);
    expect(find.byTooltip('Delete time'), findsOneWidget);
  });

  testWidgets('a parent opening their own time can fix it', (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: TimeFormScreen(
          club: member('parent'),
          swimmers: [ana],
          result: parentTime,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Edit unofficial time'), findsOneWidget);
    expect(find.text('Make official'), findsNothing);
    expect(find.text('Save'), findsOneWidget);
  });
}
