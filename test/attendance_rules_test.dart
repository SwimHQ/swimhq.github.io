import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/attendance_rules.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/screens/attendance_rules_screen.dart';

import 'support/pretend_supabase.dart';

// The head coach decides how attendance counts.

const _row = {
  'late_worth': 0.75,
  'early_up_worth': 0.5,
  'dnf_worth': 0,
  'marks_off': ['dnf'],
  'reasons': [
    {'key': 'medical', 'label': 'Sick', 'on': true},
    {'key': 'school', 'label': 'School', 'on': false},
    {'key': 'family', 'label': 'Family', 'on': true},
    {'key': 'own_1', 'label': 'Holiday', 'on': true},
  ],
  'edit_days': 3,
};

Future<void> _open(WidgetTester tester, {bool canEdit = true}) async {
  tester.view.physicalSize = const Size(320, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(),
      home: AttendanceRulesScreen(clubId: 'club', canEdit: canEdit),
    ),
  );
  await settle(tester);
}

Future<void> _pick(WidgetTester tester, String mark, String worth) async {
  await tester.tap(find.byKey(ValueKey('worth-$mark')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(worth).last);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.text('Save'));
  await settle(tester);
}

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  test('marks count for what the club set', () {
    final rules = AttendanceRules.fromRow(_row);
    final s = AttendanceSummary(['present', 'late', 'dnf'], false, rules);
    expect(s.points, 1.75);
    expect(halfCount(s.points), '1.75');
    expect(
      AttendanceSummary(['present', 'late', 'dnf'], true, rules).points,
      1,
    );
    // Late counting in full is still not on time.
    const full = AttendanceRules(worth: {'late': 1, 'early_up': 1, 'dnf': 1});
    expect(AttendanceSummary(['late'], false, full).percent, 100);
    expect(AttendanceSummary(['late'], true, full).percent, 0);
  });

  test('the words follow the rules', () {
    const usual = AttendanceRules.standard;
    expect(
      usual.partSentence,
      'Late, Early-Up and Did not finish count as half.',
    );
    expect(usual.partCounts, 'count as half');
    final own = AttendanceRules.fromRow(_row);
    expect(own.partSentence, 'Late counts as 75% and Early-Up as half.');
    expect(own.partCounts, 'count in part');
    expect(own.reasonKeys, ['medical', 'family', 'own_1']);
    expect(own.reasonLabel('medical'), 'Sick');
    expect(own.reasonLabel('school'), 'School'); // off, still has its name
  });

  test('the open club decides, until it is left', () async {
    tables['club_attendance_rules'] = [_row];
    final today = DateTime(2026, 12, 30);
    bool can(int daysAgo, {bool head = false}) => canMarkAttendance(
      today.subtract(Duration(days: daysAgo)),
      isHeadCoach: head,
      today: today,
    );
    expect(can(7), isTrue);
    expect(can(8), isFalse);
    AttendanceRules.enter('club');
    await AttendanceRules.ready();
    expect(excuseLabel('own_1'), 'Holiday');
    expect(can(3), isTrue);
    expect(can(4), isFalse);
    expect(can(4, head: true), isTrue);
    expect(lowAttendancePercent, 70); // before the goal's SQL is run
    expect(AttendanceRules.shown.reminderHour, 19);
    AttendanceRules.leave('club');
    tables['club_attendance_rules'] = [
      {..._row, 'goal': 85, 'reminder_hour': null},
    ];
    AttendanceRules.enter('club');
    await AttendanceRules.ready();
    expect(lowAttendancePercent, 85);
    expect(AttendanceRules.shown.reminderHour, isNull);
    AttendanceRules.leave('club');
    expect(lowAttendancePercent, 70);
    expect(AttendanceRules.shown.editDays, 7);
  });

  testWidgets('starts on the usual rules and saves changes', (tester) async {
    functions['set_attendance_rules'] = null;
    await _open(tester);
    expect(find.text('Half'), findsNWidgets(3));
    await _pick(tester, 'late', 'Three quarters');
    await _pick(tester, 'dnf', 'Not used');
    await tester.tap(find.text('Add a reason'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' Holiday ');
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).at(1)); // School
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('goal')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('80%').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reminder')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No reminder').last);
    await tester.pumpAndSettle();
    await _save(tester);
    expect(sent['set_attendance_rules'], {
      'p_club_id': 'club',
      'p_rules': {
        'late_worth': 0.75,
        'early_up_worth': 0.5,
        'dnf_worth': 0.5,
        'marks_off': ['dnf'],
        'reasons': [
          {'key': 'medical', 'label': 'Medical', 'on': true},
          {'key': 'school', 'label': 'School', 'on': false},
          {'key': 'family', 'label': 'Family', 'on': true},
          {'key': 'own_1', 'label': 'Holiday', 'on': true},
        ],
        'edit_days': 7,
      },
      'p_goal': 80,
      'p_reminder_hour': null,
    });
  });

  testWidgets('back to the usual rules keeps the names of own reasons', (
    tester,
  ) async {
    functions['set_attendance_rules'] = null;
    tables['club_attendance_rules'] = [_row];
    await _open(tester);
    expect(find.text('Holiday'), findsOneWidget);
    await tester.tap(find.text('Use the usual SwimHQ rules'));
    await tester.pump();
    await _save(tester);
    final rules = (sent['set_attendance_rules'] as Map)['p_rules'] as Map;
    expect(rules['late_worth'], 0.5);
    expect(rules['marks_off'], isEmpty);
    expect(rules['edit_days'], 7);
    expect((rules['reasons'] as List).last, {
      'key': 'own_1', 'label': 'Holiday', 'on': false, //
    });
  });

  testWidgets('other coaches only look', (tester) async {
    await _open(tester, canEdit: false);
    expect(
      find.text('Late, Early-Up and Did not finish count as half.'),
      findsOneWidget,
    );
    expect(find.text('The head coach can change these.'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
  });
}
