import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/season_watch.dart';
import 'package:swimbase/widgets/improvement_card.dart';
import 'package:swimbase/widgets/swimmer_attendance.dart';

import 'support/pretend_supabase.dart';

// Improvement points and attendance start again with the season, usually
// every 1 January.
void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    currentMonth.value = monthNumber();
  });

  /// Every time the app asked for swim times.
  List<Uri> timesReads() => [
    for (final r in reads)
      if (r.path.endsWith('/swim_results')) r,
  ];

  Widget show(Widget child) => MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  test('the usual season starts again on 1 January', () {
    final lastDay = DateTime(2026, 12, 31, 23, 59);
    final firstDay = DateTime(2027, 1, 1, 0, 0);
    expect(dashboardPeriodStart('season', lastDay), DateTime(2026, 1, 1));
    expect(dashboardPeriodStart('season', firstDay), DateTime(2027, 1, 1));
    // The graph starts empty, with only 1 January on it.
    final weeks = attendanceByPeriod(const [], 'week', firstDay);
    expect(weeks.single.start, DateTime(2027, 1, 1));
  });

  test('the next check is just after midnight', () {
    final now = DateTime(2026, 12, 31, 23, 59, 30);
    expect(now.add(untilTomorrow(now)), DateTime(2027, 1, 1, 0, 0, 1));
  });

  testWidgets('points only ask for swims from this year', (tester) async {
    tables['swim_results'] = [];
    await tester.pumpWidget(
      show(const ImprovementCard(swimmerId: 's1', clubId: 'c1')),
    );
    await settle(tester);
    final year = dateOnly().year;
    expect(timesReads().single.queryParametersAll['swim_date'], [
      'gte.$year-01-01',
      'lte.$year-12-31',
    ]);
    expect(find.textContaining('No points yet this season'), findsOneWidget);
  });

  testWidgets('cards left open load again at New Year', (tester) async {
    tables['swim_results'] = [];
    functions['swimmer_attendance'] = <Object>[];
    await tester.pumpWidget(
      show(
        const Column(
          children: [
            ImprovementCard(swimmerId: 's1', clubId: 'c1'),
            SwimmerAttendance(swimmerId: 's1'),
          ],
        ),
      ),
    );
    await settle(tester);
    expect(timesReads().length, 1);
    expect(called, ['swimmer_attendance']);
    expect(
      sent['swimmer_attendance']!['p_from'],
      dbDate(DateTime(dateOnly().year, 1, 1)),
    );

    currentMonth.value++;
    await settle(tester);
    expect(timesReads().length, 2);
    expect(called, ['swimmer_attendance', 'swimmer_attendance']);
  });

  testWidgets('coming back to the app notices the new month', (tester) async {
    await tester.pumpWidget(show(const SeasonWatch(child: Text('app'))));
    currentMonth.value = monthNumber() - 1; // left open since last month
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(currentMonth.value, monthNumber());
  });
}
