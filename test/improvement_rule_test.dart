import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/improvement_rule.dart';
import 'package:swimbase/screens/improvement_rule_screen.dart';
import 'package:swimbase/widgets/improvement_card.dart';

import 'support/pretend_supabase.dart';

// The head coach decides how improvement points are counted.

Future<void> _open(WidgetTester tester, {bool canEdit = true}) async {
  tester.view.physicalSize = const Size(320, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: brandTheme(),
      home: ImprovementRuleScreen(clubId: 'club', canEdit: canEdit),
    ),
  );
  await settle(tester);
}

Finder _box(int distance) => find.byKey(ValueKey('seconds-$distance'));

FilledButton _save(WidgetTester tester) =>
    tester.widget(find.widgetWithText(FilledButton, 'Save'));

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  test('both ways of counting', () {
    const percent = ImprovementRule.percent();
    expect(percent.pointsX100(3200, 3100, 50), 313); // 3.125%
    expect(percent.pointsX100(100000, 99900, 1500), 10);
    expect(percent.pointsX100(null, 3100, 50), 0);
    expect(percent.pointsX100(3100, 3200, 50), 0);
    const own = ImprovementRule.seconds({50: 25, 1500: 10});
    expect(own.pointsX100(3200, 3100, 50), 400);
    expect(own.pointsX100(100000, 99900, 1500), 1000);
    expect(own.pointsX100(7000, 6900, 100), 100); // not set: SwimHQ formula
    expect(own.isStandard, isFalse);
    expect(ImprovementRule.standard.isStandard, isTrue);
  });

  test('typed seconds', () {
    expect(parseSeconds('0.5'), 50);
    expect(parseSeconds(' 0,25 '), 25);
    expect(parseSeconds('.5'), 50);
    expect(parseSeconds('15'), 1500);
    expect(parseSeconds('100'), 10000);
    for (final bad in ['', '0', '100.01', '-1', '1.234', 'one', '.']) {
      expect(parseSeconds(bad), isNull, reason: bad);
    }
    expect([50, 100, 125].map(secondsText), ['0.5', '1', '1.25']);
  });

  testWidgets('starts on the SwimHQ formula and saves own seconds', (
    tester,
  ) async {
    functions['set_improvement_rule'] = null;
    await _open(tester);
    expect(find.text('32.00 to 31.00 in a 50 = 2 pts'), findsOneWidget);
    expect(find.text('Use the SwimHQ formula'), findsNothing);
    expect(_save(tester).onPressed, isNull);

    await tester.enterText(_box(50), '0');
    await tester.pump();
    expect(find.text('Fix the numbers above first.'), findsOneWidget);
    expect(_save(tester).onPressed, isNull);

    await tester.enterText(_box(50), '0.25');
    await tester.pump();
    expect(find.text('32.00 to 31.00 in a 50 = 4 pts'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(sent['set_improvement_rule'], {
      'p_club_id': 'club',
      'p_method': 'seconds',
      'p_seconds': {
        '50': 0.25, '100': 1, '200': 2, '400': 4, '800': 8, '1500': 15, //
      },
    });
  });

  testWidgets('percent, and back to the SwimHQ formula', (tester) async {
    functions['set_improvement_rule'] = null;
    tables['club_improvement_rules'] = [
      {'method': 'percent', 'seconds': <String, dynamic>{}},
    ];
    await _open(tester);
    expect(_box(50), findsNothing);
    expect(find.text('32.00 to 31.00 in a 50 = 3.13 pts'), findsOneWidget);
    await tester.tap(find.text('Use the SwimHQ formula'));
    await tester.pump();
    expect(_box(50), findsOneWidget);
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(sent['set_improvement_rule'], {
      'p_club_id': 'club',
      'p_method': null,
      'p_seconds': null,
    });
  });

  testWidgets('other coaches only look', (tester) async {
    await _open(tester, canEdit: false);
    expect(find.textContaining('0.5 s in a 50'), findsOneWidget);
    expect(find.text('The head coach can change this.'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('a swimmer\'s own points follow the club\'s rule', (
    tester,
  ) async {
    tables['club_improvement_rules'] = [
      {
        'method': 'seconds',
        'seconds': {'50': 0.25},
      },
    ];
    tables['swim_results'] = [
      {
        'id': 'r', 'course': 'lcm', 'stroke': 'free', 'distance': 50, //
        'time_cs': 3100, 'seed_cs': 3200, 'meet_name': 'Cup',
        'swim_date': '2026-03-01',
      },
    ];
    final points = await tester.runAsync(
      () => loadSeasonImprovement('swimmer', 'club'),
    );
    expect(points!.total, 4);
  });
}
