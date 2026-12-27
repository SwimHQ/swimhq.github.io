import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/family_screen.dart';
import 'package:swimbase/widgets/child_summary_card.dart';
import 'package:swimbase/widgets/common.dart';
import 'package:swimbase/widgets/home_overview.dart';
import 'package:swimbase/widgets/swimmer_bests.dart';

SwimResult swim(String course, int distance, int time, DateTime date) =>
    SwimResult(
      id: '$course-$distance-$time',
      swimmerId: 's',
      course: course,
      stroke: 'free',
      distance: distance,
      timeCs: time,
      meetName: 'Batang Pinoy',
      date: date,
    );

Swimmer child(String id, String first) => Swimmer(
  id: id,
  firstName: first,
  lastName: 'Santos',
  birthDate: DateTime(2014, 5, 1),
  gender: 'male',
);

Widget app(Widget child) => MaterialApp(
  theme: brandTheme(),
  home: Scaffold(body: child),
);

void main() {
  test('latestBest is the newest best time, not the newest swim', () {
    final best = swim('lcm', 50, 2990, DateTime(2026, 6, 1));
    final results = [
      best,
      swim('lcm', 50, 3100, DateTime(2026, 12, 1)), // newer but slower
      swim('scm', 100, 6500, DateTime(2026, 5, 1)),
    ];
    expect(latestBest(results), same(best));
    expect(latestBest(const []), isNull);
  });

  test('only parents and swimmers find their details in Settings alone', () {
    expect(onlyFamily(['parent', 'swimmer']), isTrue);
    expect(onlyFamily(['parent', 'assistant_coach']), isFalse);
    expect(onlyFamily([]), isFalse);
  });

  testWidgets('The four tabs fit on a small phone and can be tapped', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FamilyTab? tapped;
    await tester.pumpWidget(
      app(
        FamilyTabBar(selected: FamilyTab.home, onSelected: (t) => tapped = t),
      ),
    );
    expect(tester.takeException(), isNull);
    for (final t in ['Home', 'Schedule', 'Times', 'Team']) {
      expect(find.text(t), findsOneWidget);
    }
    await tester.tap(find.text('Times'));
    expect(tapped, FamilyTab.times);
  });

  testWidgets('The child picker offers All only when asked', (tester) async {
    String? picked = 'none';
    Widget picker(bool showAll) => app(
      ChildPicker(
        swimmers: [child('m', 'Mia'), child('l', 'Leo')],
        selectedId: showAll ? null : 'm',
        showAll: showAll,
        onSelected: (id) => picked = id,
      ),
    );
    await tester.pumpWidget(picker(true));
    await tester.tap(find.text('Leo'));
    expect(picked, 'l');
    await tester.tap(find.text('All'));
    expect(picked, isNull);
    await tester.pumpWidget(picker(false));
    expect(find.text('All'), findsNothing);
  });

  testWidgets('Home shows points to swimmers, not to parents', (tester) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var times = 0;
    Widget home(SeasonImprovement? points) => app(
      SingleChildScrollView(
        child: HomeOverviewView(
          data: HomeData(
            swimmer: child('m', 'Mia'),
            summary: ChildSummary(
              nextTraining: null,
              nextMeet: null,
              seasonPercent: 85,
              week: '1/6',
            ),
            best: swim('lcm', 50, 2990, DateTime(2026, 6, 1)),
            fasterByCs: 62,
            points: points,
          ),
          onSchedule: () {},
          onTimes: () => times++,
        ),
      ),
    );
    await tester.pumpWidget(home(SeasonImprovement(const [])));
    expect(find.text('85%'), findsOneWidget);
    expect(find.text('Improvement points'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('0.62 seconds faster'), findsOneWidget);
    await tester.tap(find.text('29.90'));
    expect(times, 1);

    await tester.pumpWidget(home(null));
    expect(find.text('Improvement points'), findsNothing);
    expect(find.text('This week'), findsOneWidget);
  });

  testWidgets('A help link opens its explanation', (tester) async {
    await tester.pumpWidget(
      app(
        const HelpLink(
          label: 'How it counts',
          title: 'Attendance',
          message: 'Late counts as half.',
        ),
      ),
    );
    expect(find.text('Late counts as half.'), findsNothing);
    await tester.tap(find.text('How it counts'));
    await tester.pumpAndSettle();
    expect(find.text('Late counts as half.'), findsOneWidget);
  });

  testWidgets('A long meet name never hides the date of a best time', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        SizedBox(
          width: 120,
          child: SwumAt(
            result: SwimResult(
              id: 'r',
              swimmerId: 's',
              course: 'lcm',
              stroke: 'free',
              distance: 50,
              timeCs: 3401,
              meetName: '2026 Batang Pinoy National Championships Final Leg',
              date: DateTime(2026, 11, 30),
              endDate: DateTime(2026, 12, 2),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('Batang Pinoy'), findsOneWidget);
    final date = find.text('30 Nov - 2 Dec 2026');
    expect(date, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(date).didExceedMaxLines,
      isFalse,
    );
  });
}
