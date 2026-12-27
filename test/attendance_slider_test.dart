import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/widgets/attendance_dashboard.dart';
import 'package:swimbase/widgets/dues_summary_card.dart';

import 'support/pretend_supabase.dart';

Map<String, dynamic> marks(String group, int level, Map<String, int> counts) =>
    {
      'swimmer_id': 'swimmer-$level',
      'first_name': 'Ana',
      'last_name': 'Test$level',
      'group_id': group,
      'group_name': group,
      'group_level': level,
      'current_group_id': group,
      'current_group_name': group,
      'current_group_level': level,
      ...counts,
    };

final club = Membership(
  clubId: 'club',
  clubName: 'Club',
  clubStatus: 'approved',
  role: 'head_coach',
  canCreateGroups: true,
  canMoveSwimmers: true,
);

Future<void> show(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: ListView(
            children: [
              DuesSummaryCard(
                club: club,
                besides: AttendanceDashboard(club: club),
                under: const Text('today'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await settle(tester);
}

/// Each slide is also built once unseen (to size the slider), so look only
/// inside the swiping part.
Finder slide(String text) =>
    find.descendant(of: find.byType(PageView), matching: find.text(text));

Rect card(WidgetTester tester, String title) => tester.getRect(
  find.ancestor(of: find.text(title), matching: find.byType(Card)).first,
);

void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    functions['club_attendance_summary'] = [
      marks('Seniors', 3, {'present': 8, 'late': 2, 'absent': 1}),
      marks('Juniors', 2, {'present': 1, 'absent': 3}),
      marks('Devs', 1, {'present': 4}),
    ];
    functions['dues_summary'] = [
      {
        'month': '2026-12-01',
        'due_date': '2026-12-10',
        'started': true,
        'owing': 10,
        'paid': 5,
        'free': 1,
        'expected': 1000,
        'collected': 500,
      },
    ];
  });

  testWidgets('One slide for the club, then one for each group', (
    tester,
  ) async {
    await show(tester, const Size(390, 1200));
    expect(slide('Whole club'), findsOneWidget);
    expect(find.text('1 / 4'), findsOneWidget);

    await tester.tap(find.byTooltip('Next group'));
    await tester.pumpAndSettle();
    expect(slide('Seniors'), findsOneWidget);
    expect(slide('82%'), findsOneWidget);
    expect(find.text('2 / 4'), findsOneWidget);

    // Swiping works too.
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(slide('Juniors'), findsOneWidget);
    expect(slide('25%'), findsOneWidget);

    // Another period keeps the same group on screen.
    await tester.tap(find.text('season'));
    await settle(tester);
    expect(slide('Juniors'), findsOneWidget);
    expect(find.text('3 / 4'), findsOneWidget);
  });

  testWidgets('Options: combine groups and count on time only', (tester) async {
    await show(tester, const Size(390, 1200));
    await tester.tap(find.text('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Seniors'));
    await tester.tap(find.widgetWithText(FilterChip, 'Juniors'));
    await tester.tap(find.text('On time only'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(slide('Seniors + Juniors'), findsOneWidget);
    expect(slide('60%'), findsOneWidget); // 9 of 15
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('A club with one group has nothing to swipe', (tester) async {
    functions['club_attendance_summary'] = [
      marks('Seniors', 3, {'present': 8}),
    ];
    await show(tester, const Size(390, 1200));
    expect(slide('Seniors'), findsOneWidget);
    expect(find.byTooltip('Next group'), findsNothing);
  });

  testWidgets('Wide screens: as tall as the payment summary', (tester) async {
    await show(tester, const Size(1200, 900));
    final attendance = card(tester, 'Attendance summary');
    final payment = card(tester, 'Payment summary');
    expect(attendance.top, payment.top);
    expect(attendance.height, payment.height);
    expect(tester.getRect(find.text('today')).top, greaterThan(payment.bottom));
  });

  for (final width in [320.0, 800.0]) {
    testWidgets('Big text fits at $width wide', (tester) async {
      await show(tester, Size(width, 2000), textScale: 1.5);
      expect(tester.takeException(), isNull);
      expect(slide('Whole club'), findsOneWidget);
    });
  }

  testWidgets('No attendance yet, or no answer: the card still shows', (
    tester,
  ) async {
    functions['club_attendance_summary'] = <Object>[];
    await show(tester, const Size(1200, 900));
    expect(find.textContaining('No attendance taken'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    functions['club_attendance_summary'] = Exception();
    await show(tester, const Size(1200, 900));
    expect(find.text('Attendance summary'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
