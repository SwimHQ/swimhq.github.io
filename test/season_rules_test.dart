import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/open_club.dart';
import 'package:swimbase/screens/season_rules_screen.dart';
import 'package:swimbase/season_rules.dart';

import 'support/pretend_supabase.dart';

// The head coach decides when the season starts, and the age groups.

const _row = {
  'start_month': 8,
  'age_tops': [9, 10, 12],
};

Future<void> _open(WidgetTester tester, {bool canEdit = true}) async {
  tester.view.physicalSize = const Size(320, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(),
      home: SeasonRulesScreen(clubId: 'club', canEdit: canEdit),
    ),
  );
  await settle(tester);
}

Future<void> _pick(WidgetTester tester, String key, String choice) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(choice).last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  test('a season over two years', () {
    final rules = SeasonRules.fromRow(_row);
    expect(rules.seasonOf(DateTime(2026, 7, 31)), 2025);
    expect(rules.seasonOf(DateTime(2026, 8, 1)), 2026);
    expect(rules.start(DateTime(2027, 2, 5)), DateTime(2026, 8, 1));
    expect(rules.lastDay(2026), DateTime(2027, 7, 31));
    expect(rules.name(2026), '2026-27');
    expect(rules.name(2099), '2099-00');
    expect(rules.since, 'since 1 Aug');
    expect(rules.days, '1 Aug to 31 Jul');
    expect(const SeasonRules(startMonth: 3).days, '1 Mar to the end of Feb');
    expect(const SeasonRules().name(2026), '2026');
    expect(const SeasonRules().days, '1 Jan to 31 Dec');
  });

  test('age groups', () {
    expect(const SeasonRules().ageGroups, const [
      ('10 & under', 0, 10), ('11-12', 11, 12), ('13-14', 13, 14), //
      ('15-17', 15, 17), ('18 & over', 18, null),
    ]);
    expect(SeasonRules.fromRow(_row).ageGroups, const [
      ('9 & under', 0, 9), ('10', 10, 10), ('11-12', 11, 12), //
      ('13 & over', 13, null),
    ]);
  });

  test('the open club decides, until it is left', () async {
    tables['club_season_rules'] = [_row];
    final day = DateTime(2027, 2, 5);
    OpenClub.enter('club');
    await OpenClub.ready();
    expect(dashboardPeriodStart('season', day), DateTime(2026, 8, 1));
    expect(
      attendanceByPeriod(const [], 'month', day).map((p) => p.start.month),
      [8, 9, 10, 11, 12, 1, 2],
    );
    expect(ageGroups.length, 4);
    OpenClub.leave('club');
    expect(dashboardPeriodStart('season', day), DateTime(2027, 1, 1));
    expect(ageGroups.length, 5);
  });

  testWidgets('starts on the usual rules and saves changes', (tester) async {
    functions['set_season_rules'] = null;
    await _open(tester);
    expect(find.text('1 January'), findsOneWidget);
    await _pick(tester, 'start-month', '1 August');
    await tester.tap(find.byTooltip('Remove 11-12'));
    await tester.pump();
    expect(find.text('11-14'), findsOneWidget);
    await tester.tap(find.text('Add an age group'));
    await tester.pump();
    expect(find.text('19 & over'), findsOneWidget);
    await _pick(tester, 'age-3', '24');
    expect(find.text('18-24'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(sent['set_season_rules'], {
      'p_club_id': 'club',
      'p_start_month': 8,
      'p_age_tops': [10, 14, 17, 24],
    });
  });

  testWidgets('other coaches only look', (tester) async {
    tables['club_season_rules'] = [_row];
    await _open(tester, canEdit: false);
    expect(
      find.text('Age groups: 9 & under, 10, 11-12, 13 & over.'),
      findsOneWidget,
    );
    expect(find.text('Save'), findsNothing);
  });
}
