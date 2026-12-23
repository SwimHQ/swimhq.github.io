import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/club_schools.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/club_tab.dart';

const main_ = ClubSchool(id: 'a', name: 'Alpha School');
const extra = ClubSchool(id: 'b', name: 'Beta League', isMain: false);

Future<void> show(
  WidgetTester tester, {
  required List<ClubSchool> schools,
  required bool canEdit,
  void Function(String, ClubSchool)? on,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: ClubSchoolsList(
        schools: schools,
        canEdit: canEdit,
        onMakeMain: (s) => on?.call('main', s),
        onLeave: (s) => on?.call('leave', s),
      ),
    ),
  ),
);

void main() {
  test('reads a row, with a tidy short name', () {
    final s = ClubSchool.fromRow({
      'school_id': 'x',
      'name': 'Beta League',
      'short_name': ' bl ',
      'is_main': false,
    });
    expect((s.id, s.shortName, s.isMain), ('x', 'BL', false));
    // The old single-school answer has no is_main: that school is the main.
    expect(ClubSchool.fromRow({'school_id': 'x', 'name': 'A'}).isMain, isTrue);
  });

  test('view-only clubs are left out of the clubs a school runs', () {
    final clubs = [
      {'id': '1', 'view_only': false},
      {'id': '2', 'view_only': true},
      {'id': '3'},
    ];
    expect([for (final c in clubsRunBySchool(clubs)) c['id']], ['1', '3']);
  });

  test('an extra organization has no coach rights in the club', () {
    final m = Membership.fromRow({
      'role': Membership.viewerRole,
      'clubs': {'id': '1', 'name': 'Sharks', 'status': 'approved'},
    });
    expect(m.isViewer, isTrue);
    expect(m.isCoach || m.isHeadCoach || m.canMove, isFalse);
    expect(m.canManageGroups, isFalse);
  });

  testWidgets('the head coach can swap the main one or leave', (tester) async {
    final calls = <String>[];
    await show(
      tester,
      schools: const [main_, extra],
      canEdit: true,
      on: (what, s) => calls.add('$what ${s.id}'),
    );
    expect(find.text('Main organization: can manage this club'), findsOne);
    expect(find.text('View only: can\'t change anything'), findsOne);

    await tester.tap(find.byTooltip('Options for Alpha School'));
    await tester.pumpAndSettle();
    expect(find.text('Make main organization'), findsNothing);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Options for Beta League'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make main organization'));
    await tester.pumpAndSettle();
    expect(calls, ['leave a', 'main b']);
  });

  testWidgets('others see the list without a menu', (tester) async {
    await show(tester, schools: const [main_, extra], canEdit: false);
    expect(find.text('Beta League'), findsOne);
    expect(find.byIcon(Icons.more_vert), findsNothing);
  });
}
