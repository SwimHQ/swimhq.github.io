import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/family_screen.dart';
import 'package:swimbase/streak.dart';
import 'package:swimbase/widgets/fire_plate.dart';

import 'support/pretend_supabase.dart';

// Training streaks and the name plate that catches fire. Made-up names.

final _today = dateOnly();
DateTime _day(int ago) => DateTime(_today.year, _today.month, _today.day - ago);

AttendanceRecord _mark(int ago, String status, {bool extra = false}) =>
    AttendanceRecord(
      sessionId: '$ago$status$extra',
      date: _day(ago),
      start: 960,
      end: 1050,
      groupName: 'Dolphins',
      status: status,
      isExtra: extra,
    );

/// One mark a day, the newest first.
int _streak(List<String> statuses) =>
    _days([for (final (i, s) in statuses.indexed) _mark(i, s)]);

int _days(List<AttendanceRecord> marks) => attendanceStreak(marks).days;

/// From letters, the oldest day first: p present, a absent, l late.
Streak _from(String letters) => attendanceStreak([
  for (final (i, c) in letters.split('').indexed)
    _mark(letters.length - i, switch (c) {
      'p' => 'present',
      'l' => 'late',
      _ => 'absent',
    }),
]);

void _attended(int days, {int missed = 0}) =>
    functions['swimmer_attendance'] = [
      for (var i = 0; i < days + missed; i++)
        {
          'session_id': 's$i',
          'session_date': dbDate(_day(i + 1)),
          'start_time': '16:00:00',
          'end_time': '17:30:00',
          'group_name': 'Dolphins',
          'status': i < missed ? 'absent' : 'present',
        },
    ];

Future<void> _show(
  WidgetTester tester,
  String role, {
  double width = 390,
  double text = 1,
  bool dark = false,
  bool still = false,
}) async {
  tester.view.physicalSize = Size(width, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(dark ? Brightness.dark : Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(text),
          disableAnimations: still,
        ),
        child: child!,
      ),
      home: FamilyScreen(
        club: Membership.fromRow({
          'role': role,
          'clubs': {'id': 'club', 'name': 'Bluefin', 'status': 'approved'},
        }),
        previewSwimmers: [
          Swimmer(
            id: 'a',
            firstName: 'Finn',
            lastName: 'Aquino-Villanueva',
            birthDate: DateTime(2014, 5, 3),
            gender: 'male',
            currentGroupId: 'g',
          ),
        ],
        previewName: 'Someone',
      ),
    ),
  );
  // The flames never stop, so this can't wait until all is still.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('attendanceStreak', () {
    test('on time and meets add a day', () {
      expect(_streak([]), 0);
      expect(_streak(['present', 'competition', 'present']), 3);
    });
    test('Late and Early-Up neither add nor end', () {
      expect(_streak(['late', 'present', 'early_up', 'present']), 2);
      expect(_streak(['late', 'late']), 0);
    });
    test('Absent, Excused and Did not finish end it', () {
      for (final s in ['absent', 'excused', 'dnf']) {
        expect(_streak(['present', s, 'present', 'present']), 1, reason: s);
        expect(_streak([s, 'present', 'present']), 0, reason: s);
      }
    });
    test('two sessions on one day are one day', () {
      expect(_days([_mark(1, 'present'), _mark(1, 'present')]), 1);
      expect(_days([_mark(1, 'present'), _mark(1, 'late')]), 0);
      expect(
        _days([_mark(1, 'present'), _mark(1, 'absent'), _mark(2, 'present')]),
        0,
      );
    });
    test('an extra session adds, and skipping it changes nothing', () {
      expect(
        _days([
          _mark(1, 'excused', extra: true),
          _mark(2, 'absent', extra: true),
          _mark(3, 'present', extra: true),
          _mark(4, 'present'),
        ]),
        2,
      );
    });
    test('the order of the marks doesn\'t matter', () {
      expect(
        _days([
          _mark(3, 'absent'),
          _mark(1, 'present'),
          _mark(4, 'present'),
          _mark(2, 'present'),
        ]),
        2,
      );
    });
  });

  group('embers', () {
    test('a fire that ends glows for two missed days, then is cold', () {
      expect(_from('pppp').level, FireLevel.onFire);
      expect(_from('ppppa').level, FireLevel.embers);
      expect(_from('ppppaa').level, FireLevel.embers);
      expect(_from('ppppaaa').level, FireLevel.none);
      expect(_from('ppppa').best, 4);
    });
    test('the next training on time lights it again', () {
      final relit = _from('ppppap');
      expect(relit.level, FireLevel.onFire);
      expect(relit.days, 1);
      expect(nextFireText(relit), '9 more to be blazing');
      expect(_from('ppppal').level, FireLevel.embers);
      expect(_from('ppppapa').level, FireLevel.embers);
      expect(_from('ppppapapa').level, FireLevel.none);
      expect(_from('ppppaaap').level, FireLevel.none);
    });
    test('a streak that never burned leaves none', () {
      expect(_from('ppa').level, FireLevel.none);
      expect(_from('ppap').level, FireLevel.none);
    });
  });

  test('fire levels and what comes next', () {
    expect(FireLevel.of(0), FireLevel.none);
    expect(FireLevel.of(2), FireLevel.none);
    expect(FireLevel.of(3), FireLevel.onFire);
    expect(FireLevel.of(10), FireLevel.blazing);
    expect(FireLevel.of(200), FireLevel.blue);
    expect(nextFireText(_from('pp')), '1 more to catch fire');
    expect(nextFireText(_from('ppp')), '7 more to be blazing');
    expect(nextFireText(_from('p' * 12)), '8 more for a blue flame');
    expect(nextFireText(_from('p' * 20)), isNull);
    expect(streakText(1), '1 day in a row');
  });

  test('the database gives at most 366 days', () {
    for (final d in [DateTime(2028, 12, 31), DateTime(2027, 1, 1)]) {
      expect(d.difference(streakFrom(d)).inDays, lessThanOrEqualTo(366));
      expect(streakFrom(d).isAfter(DateTime(d.year)), isFalse);
    }
  });

  group('on Home', () {
    setUpAll(startPretendSupabase);
    setUp(() {
      clearPretendSupabase();
      tables['groups'] = [
        {'id': 'g', 'name': 'Dolphins', 'level': 3, 'colour': 'yellow'},
      ];
      for (final f in [
        'swimmer_schedule',
        'swimmer_events',
        'swimmer_meet_swims',
        'swimmer_attendance',
        'swimmer_playday',
        'child_dues_status',
        'swimmer_standard_cuts',
        'season_attendance_leaderboard',
        'season_improvement_leaderboard',
        'club_new_bests',
      ]) {
        functions[f] = <Object>[];
      }
    });

    for (final role in ['swimmer', 'parent']) {
      for (final (width, text, dark) in [
        (320.0, 1.5, false),
        (390.0, 1.0, true),
        (1200.0, 1.0, false),
      ]) {
        testWidgets('$role: plate fits $width wide, text x$text', (
          tester,
        ) async {
          _attended(12);
          await _show(tester, role, width: width, text: text, dark: dark);
          expect(tester.takeException(), isNull);
          expect(find.text('Blazing: 12 days in a row'), findsOneWidget);
          expect(find.text('8 more for a blue flame'), findsOneWidget);
          expect(find.textContaining('Dolphins'), findsWidgets);
        });
      }
    }

    testWidgets('Catching fire doesn\'t load the group again', (tester) async {
      _attended(3);
      await _show(tester, 'swimmer');
      expect(find.text('On fire: 3 days in a row'), findsOneWidget);
      // Once for the name and once for the cards.
      expect(reads.where((u) => u.path.endsWith('/groups')).length, 2);
    });

    for (final (role, words) in [
      ('swimmer', 'Your best streak: 12 days'),
      ('parent', 'Best streak: 12 days'),
    ]) {
      testWidgets('Embers after a missed day: $role', (tester) async {
        _attended(12, missed: 1);
        await _show(tester, role, width: 320, text: 1.5);
        expect(tester.takeException(), isNull);
        expect(find.text(words), findsOneWidget);
        expect(find.textContaining('relight it'), findsOneWidget);
      });
    }

    testWidgets('A swimmer without a streak is told how to start', (
      tester,
    ) async {
      await _show(tester, 'swimmer');
      expect(find.textContaining('your name catches fire'), findsOneWidget);
      await tester.tap(find.textContaining('your name catches fire'));
      await tester.pumpAndSettle();
      expect(find.text(streakRule), findsOneWidget);
    });

    testWidgets('A parent sees nothing until there is a streak', (
      tester,
    ) async {
      await _show(tester, 'parent');
      expect(find.byIcon(Icons.local_fire_department), findsNothing);
    });

    testWidgets('The flames hold still when asked', (tester) async {
      _attended(20);
      await _show(tester, 'swimmer', still: true);
      expect(find.text('Blue flame: 20 days in a row'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('Coaches see the days on the swimmer\'s page', (tester) async {
      _attended(12);
      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          home: const Scaffold(body: SwimmerStreak(swimmerId: 'a')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('12 days in a row'), findsOneWidget);
      expect(find.text('Training streak: blazing'), findsOneWidget);
    });
  });
}
