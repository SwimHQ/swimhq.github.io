import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/day_summary.dart';
import 'package:swimbase/inactive.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/attendance_screen.dart';
import 'package:swimbase/screens/inactive_screen.dart';

import 'support/pretend_supabase.dart';

// Active and inactive swimmers. All names are made up.

Membership _club() => Membership.fromRow({
  'role': 'head_coach',
  'clubs': {'id': 'club', 'name': 'Sample', 'status': 'approved'},
});

Map<String, dynamic> _break(
  String id,
  String missedFrom,
  String inactiveOn, [
  String? activeOn,
]) => {
  'swimmer_id': id,
  'missed_from': missedFrom,
  'inactive_on': inactiveOn,
  'active_on': activeOn,
  'automatic': true,
};

Map<String, dynamic> _swimmer(String id, String first, String last) => {
  'id': id,
  'first_name': first,
  'last_name': last,
  'birth_date': '2012-01-01',
  'gender': 'male',
  'current_group_id': 'g',
  'status': 'active',
};

Future<void> _show(
  WidgetTester tester,
  Widget screen, {
  Size size = const Size(390, 1600),
  double text = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(MaterialApp(theme: brandTheme(), home: screen));
  await settle(tester);
}

void main() {
  test('which days are left out', () {
    final b = ClubBreaks([
      SwimmerBreak.fromRow(_break('a', '2026-12-01', '2026-12-12')),
      SwimmerBreak.fromRow(
        _break('b', '2026-12-01', '2026-12-12', '2026-12-20'),
      ),
    ]);
    bool out(String id, int day) => b.leavesOut(id, DateTime(2026, 12, day));
    // Inactive now: from the first missed day.
    expect([out('a', 1), out('a', 25)], [true, true]);
    expect(b.leavesOut('a', DateTime(2026, 11, 30)), isFalse);
    // Back again: the missed days count, the inactive days don't.
    expect(
      [
        for (final d in [1, 11, 12, 19, 20]) out('b', d),
      ],
      [false, false, true, true, false],
    );
    expect(b.inactiveIds, {'a'});
    expect(b.inactiveBy(DateTime(2026, 11, 30)), isEmpty);
    expect(b.inactiveBy(DateTime(2026, 12, 31)), {'a'});
  });

  test('inactive: not listed, the days they came still count', () {
    AttendanceCountRow row(String id, int present, int absent) =>
        AttendanceCountRow.fromRow({
          'swimmer_id': id,
          'first_name': id,
          'last_name': 'X',
          'swimmer_status': 'active',
          'group_id': 'g',
          'group_name': 'Dolphins',
          'group_level': 1,
          'present': present,
          'absent': absent,
        });
    final data = AttendanceDashboardData(
      [row('a', 9, 1), row('b', 2, 0)],
      unlisted: {'b'},
    );
    expect([for (final s in data.swimmers) s.id], ['a']);
    expect(data.club.count('present'), 11);
  });

  test('who trained: inactive apart, not in the totals', () {
    final day = DaySummary(
      [
        SessionOverview.fromRow({
          'session_id': 's',
          'group_id': 'g',
          'group_name': 'Dolphins',
          'group_level': 1,
          'session_date': '2026-12-20',
          'start_time': '16:00:00',
          'end_time': '17:00:00',
          'status': 'scheduled',
          'swimmers': 2,
          'marked': 2,
        }),
      ],
      [
        for (final (id, st) in [('a', 'present'), ('b', 'absent')])
          (sessionId: 's', swimmerId: id, status: st, excuseReason: null),
      ],
      {
        'a': Swimmer.fromRow(_swimmer('a', 'Finn', 'Aquino')),
        'b': Swimmer.fromRow(_swimmer('b', 'Coral', 'Delgado')),
      },
      inactive: {'b'},
    );
    expect(day.count(DayResult.missed), 0);
    expect([for (final s in day.groups.single.inactive) s.swimmer.id], ['b']);
    expect([for (final s in day.groups.single.swimmers) s.swimmer.id], ['a']);
  });

  group('screens', () {
    setUpAll(startPretendSupabase);
    setUp(() {
      clearPretendSupabase();
      tables['groups'] = [
        {'id': 'g', 'name': 'Dolphins', 'level': 1, 'colour': 'blue'},
      ];
      tables['swimmers'] = [
        _swimmer('a', 'Finn', 'Aquino'),
        _swimmer('b', 'Coral', 'Delgado'),
        _swimmer('c', 'Reef', 'Santos'),
      ];
      tables['swimmer_breaks'] = [_break('b', '2026-12-01', '2026-12-12')];
      functions['can_manage_dues'] = true;
      functions['set_inactive_rule'] = 1;
      functions['set_swimmer_active'] = null;
      functions['inactive_rule_preview'] = [
        {'swimmer_id': 'c', 'missed': 12},
      ];
    });

    testWidgets('Turning it on shows who becomes inactive first', (
      tester,
    ) async {
      await _show(tester, InactiveScreen(club: _club()));
      expect(find.text('Inactive now (1)'), findsOneWidget);
      expect(find.text('Delgado, Coral'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(find.textContaining('Santos, Reef'), findsOneWidget);
      expect(called, isNot(contains('set_inactive_rule')));
      await tester.tap(find.text('Turn on'));
      await settle(tester);
      expect(sent['set_inactive_rule'], {'p_club_id': 'club', 'p_days': 10});
    });

    testWidgets('Tick several swimmers, and make one active', (tester) async {
      await _show(tester, InactiveScreen(club: _club()));
      await tester.tap(find.text('Mark swimmers inactive'));
      await settle(tester);
      // The one who is inactive already isn't offered.
      expect(find.byType(CheckboxListTile), findsNWidgets(2));
      await tester.tap(find.text('Aquino, Finn'));
      await tester.tap(find.text('Santos, Reef'));
      await tester.pump();
      await tester.tap(find.text('Mark 2 inactive'));
      await settle(tester);
      await tester.tap(find.text('Mark inactive'));
      await settle(tester);
      expect(
        [
          for (final c in calls)
            if (c.name == 'set_swimmer_active') c.sent,
        ],
        [
          {'p_swimmer_id': 'a', 'p_active': false},
          {'p_swimmer_id': 'c', 'p_active': false},
        ],
      );
      await tester.tap(find.text('Make active'));
      await settle(tester);
      await tester.tap(find.text('Make active').last);
      await settle(tester);
      expect(sent['set_swimmer_active'], {
        'p_swimmer_id': 'b',
        'p_active': true,
      });
    });

    testWidgets('Who came this month can\'t be ticked', (tester) async {
      functions['swimmers_came_this_month'] = ['a'];
      await _show(tester, InactiveScreen(club: _club()));
      await tester.tap(find.text('Mark swimmers inactive'));
      await settle(tester);
      expect(find.text('Dolphins, came this month'), findsOneWidget);
      await tester.tap(find.text('Aquino, Finn'));
      await tester.tap(find.text('Santos, Reef'));
      await tester.pump();
      expect(find.text('Mark 1 inactive'), findsOneWidget);
    });

    testWidgets('Other coaches see the list but can\'t change it', (
      tester,
    ) async {
      functions['can_manage_dues'] = false;
      await _show(
        tester,
        InactiveScreen(club: _club()),
        size: const Size(320, 3000),
        text: 1.5,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Delgado, Coral'), findsOneWidget);
      expect(find.text('Make active'), findsNothing);
      expect(find.text('Mark swimmers inactive'), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    });

    testWidgets('Taking attendance: "All present" skips the inactive', (
      tester,
    ) async {
      functions['session_roster'] = [
        for (final (id, first, last) in [
          ('a', 'Finn', 'Aquino'),
          ('b', 'Coral', 'Delgado'),
        ])
          {
            'swimmer_id': id,
            'first_name': first,
            'last_name': last,
            'birth_date': '2012-01-01',
          },
      ];
      functions['session_joined_later'] = <Object>[];
      functions['save_attendance'] = 2;
      await _show(
        tester,
        AttendanceScreen(
          club: _club(),
          session: SessionOverview.fromRow({
            'session_id': 's',
            'group_id': 'g',
            'group_name': 'Dolphins',
            'group_level': 1,
            'session_date': dbDate(dateOnly()),
            'start_time': '16:00:00',
            'end_time': '17:00:00',
            'status': 'scheduled',
            'swimmers': 2,
            'marked': 0,
          }),
        ),
      );
      expect(find.text('Inactive'), findsOneWidget);
      await tester.tap(find.text('All present'));
      await tester.pump();
      await tester.tap(find.textContaining('Save').last);
      await settle(tester);
      final marks = sent['save_attendance']!['p_marks'] as List;
      expect([for (final m in marks) m['status']], ['present', 'absent']);
    });
  });
}
