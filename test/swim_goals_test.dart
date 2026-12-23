import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/widgets/swim_goals.dart';

const free50 = SwimEvent('free', 50);

SwimGoal goal({int? start = 3100, int? best, int target = 2950}) => SwimGoal(
  course: 'lcm',
  event: free50,
  targetCs: target,
  startCs: start,
  bestCs: best,
);

SwimResult swim(int cs) => SwimResult(
  id: '$cs',
  swimmerId: 's',
  course: 'lcm',
  stroke: 'free',
  distance: 50,
  timeCs: cs,
  meetName: 'Meet',
  date: DateTime(2026, 6, 1),
);

void main() {
  test('how much is left, and when it is reached', () {
    expect(goal(best: 2990).status, 'Best 29.90  ·  0.40 to go');
    expect(goal(best: 3025).progress, 0.5);
    expect(goal(best: 3200).progress, 0);
    expect(goal(best: 2950).reached, isTrue);
    expect(goal(best: 2940).progress, 1);
    expect(goal(best: null, start: null).status, 'No time in this event yet');
    expect(goal(best: 3000, start: null).progress, 0);
  });

  test('the best time comes from the swims; open goals come first', () {
    final row = {
      'course': 'lcm',
      'stroke': 'free',
      'distance': 50,
      'target_cs': 2950,
      'start_cs': 3100,
    };
    final g = SwimGoal.fromRow(row, [swim(3100), swim(2940)]);
    expect(g.bestCs, 2940);
    const im = SwimGoal(
      course: 'scm',
      event: SwimEvent('im', 100),
      targetCs: 7000,
    );
    expect(sortGoals([g, im]), [im, g]);
  });

  testWidgets('Setting a goal: only a time faster than the best', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    GoalAnswer? answer;
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => SwimGoalSheet(results: [swim(2990)]),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownMenu<SwimEvent>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('50 Free').last);
    await tester.pumpAndSettle();
    expect(find.text('Best time: 29.90'), findsOneWidget);
    final time = find.widgetWithText(TextField, 'Target time');
    await tester.enterText(time, '30.10');
    await tester.pump();
    expect(find.text('Pick a time faster than 29.90'), findsOneWidget);
    await tester.tap(find.text('Save goal'));
    await tester.pumpAndSettle();
    expect(answer, isNull);
    await tester.enterText(time, '29.50');
    await tester.pump();
    expect(find.textContaining('0.40 faster'), findsOneWidget);
    await tester.tap(find.text('Save goal'));
    await tester.pumpAndSettle();
    expect(answer, (course: 'lcm', event: free50, targetCs: 2950));
    expect(tester.takeException(), isNull);
  });

  testWidgets('People who can only look get no button', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: Scaffold(
          body: SwimGoalsView(title: 'Goals', goals: [goal(best: 2990)]),
        ),
      ),
    );
    expect(find.text('29.50'), findsOneWidget);
    expect(find.text('Set a goal'), findsNothing);
  });
}
