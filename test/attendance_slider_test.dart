import 'dart:io';

import 'package:flutter/services.dart';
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

/// The button for a group (or the whole club).
Finder button(String text) =>
    find.descendant(of: find.byType(ToggleButtons), matching: find.text(text));

/// Which button is picked, counting from 0.
int picked(WidgetTester tester) => tester
    .widget<ToggleButtons>(find.byType(ToggleButtons))
    .isSelected
    .indexOf(true);

Rect card(WidgetTester tester, String title) => tester.getRect(
  find.ancestor(of: find.text(title), matching: find.byType(Card)).first,
);

void main() {
  setUpAll(() async {
    await startPretendSupabase();
    // The app's real font: the test font is about twice as wide.
    final inter = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/Inter-$weight.ttf').readAsBytesSync();
      inter.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await inter.load();
  });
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

  testWidgets('Whole club first, then a button for each group', (tester) async {
    await show(tester, const Size(390, 1200));
    expect(slide('Whole club'), findsOneWidget);
    expect(picked(tester), 0);

    await tester.tap(button('Seniors'));
    await tester.pumpAndSettle();
    expect(slide('Seniors'), findsOneWidget);
    expect(slide('82%'), findsOneWidget);
    expect(picked(tester), 1);

    // Swiping works too.
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(slide('Juniors'), findsOneWidget);
    expect(slide('25%'), findsOneWidget);
    expect(picked(tester), 2);

    // Another period keeps the same group on screen.
    await tester.tap(find.text('season'));
    await settle(tester);
    expect(slide('Juniors'), findsOneWidget);
    expect(picked(tester), 2);
  });

  testWidgets('On a phone every group can be reached by tapping along', (
    tester,
  ) async {
    const names = [
      'Seniors',
      'Juniors 2',
      'Juniors 1',
      'Developmental Group 2',
      'Developmental Group 1',
      'Alumni / Masters',
    ];
    functions['club_attendance_summary'] = [
      for (final (i, n) in names.indexed) marks(n, 6 - i, {'present': i + 1}),
    ];
    await show(tester, const Size(390, 1200));
    for (final (i, n) in names.indexed) {
      // The start of the name is enough: a long one may be cut off.
      await tester.tapAt(
        tester.getRect(button(n)).centerLeft + const Offset(10, 0),
      );
      await tester.pumpAndSettle();
      expect(picked(tester), i + 1);
      expect(slide(n), findsOneWidget);
      final at = tester.getRect(button(n));
      expect(at.center.dx, inInclusiveRange(0, 390), reason: n);
    }
  });

  testWidgets('Picking a group slides the row and the numbers, both ways', (
    tester,
  ) async {
    functions['club_attendance_summary'] = [
      for (var i = 0; i < 8; i++)
        marks('Long group name $i', 9 - i, {'present': i + 1}),
    ];
    await show(tester, const Size(390, 1200));
    ScrollPosition row() => tester
        .state<ScrollableState>(
          find
              .ancestor(
                of: find.byType(ToggleButtons),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    double page() =>
        tester.widget<PageView>(find.byType(PageView)).controller!.page!;
    void pick(int i) =>
        tester.widget<ToggleButtons>(find.byType(ToggleButtons)).onPressed!(i);

    pick(4);
    await tester.pump();
    expect(picked(tester), 4); // straight away
    await tester.pump(const Duration(milliseconds: 16)); // the row sets off
    await tester.pump(const Duration(milliseconds: 150));
    expect(row().pixels, greaterThan(0));
    expect(page(), inExclusiveRange(0, 4)); // on its way
    await tester.pumpAndSettle();
    expect((picked(tester), page()), (4, 4));
    final middle = row().pixels;

    pick(8); // the last one
    await tester.pumpAndSettle();
    expect((picked(tester), page()), (8, 8));
    expect(row().pixels, row().maxScrollExtent);

    pick(4); // back again
    await tester.pumpAndSettle();
    expect(row().pixels, moreOrLessEquals(middle, epsilon: 1));

    // Two quick picks: the second one wins.
    pick(7);
    await tester.pump(const Duration(milliseconds: 100));
    pick(0);
    await tester.pumpAndSettle();
    expect((picked(tester), page(), row().pixels), (0, 0, 0));

    // Swiping still picks the group after that.
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(picked(tester), 1);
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
    expect(button('Combined'), findsOneWidget);
    expect(picked(tester), 0);
  });

  testWidgets('A club with one group has no group buttons', (tester) async {
    functions['club_attendance_summary'] = [
      marks('Seniors', 3, {'present': 8}),
    ];
    await show(tester, const Size(390, 1200));
    expect(slide('Seniors'), findsOneWidget);
    expect(find.byType(ToggleButtons), findsNothing);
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
