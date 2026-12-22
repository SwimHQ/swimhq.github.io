import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/day_schedule.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/change_day_screen.dart';

TrainingSession session(
  String id,
  String group,
  int start,
  int end, {
  String? venue,
  String? line,
  bool cancelled = false,
  bool dayChanged = false,
}) => TrainingSession(
  id: id,
  groupId: group,
  date: dateOnly(),
  start: start * 60,
  end: end * 60,
  venue: venue,
  weeklySessionId: line,
  cancelled: cancelled,
  dayChanged: dayChanged,
);

final gold = Group(id: 'g1', name: 'Gold', level: 3);
final silver = Group(id: 'g2', name: 'Silver', level: 2);
final bronze = Group(id: 'g3', name: 'Bronze', level: 1);
final alumni = Group(
  id: 'g4',
  name: 'Alumni',
  level: 1,
  leftOutOfAttendance: true,
);

/// Gold: varsity AM (some swimmers) and PM. Silver: PM. Bronze and Alumni:
/// nothing.
List<GroupDay> week({bool changed = false}) => [
  GroupDay(
    gold,
    [
      session('am', 'g1', 5, 7, line: 'varsity'),
      session('pm', 'g1', 16, 19, venue: 'Main'),
    ],
    someOnlyLines: {'varsity'},
  ),
  GroupDay(silver, [session('s', 'g2', 15, 17, dayChanged: changed)]),
  GroupDay(bronze, []),
  GroupDay(alumni, []),
];

void main() {
  test('nothing changed, nothing to save', () {
    expect(dayPlan(week()), isEmpty);
  });

  test('same time for all: one session per group, pools kept', () {
    final days = week();
    for (final d in bulkGroups(days)) {
      d.setOnly(start: 7 * 60, end: 9 * 60);
    }
    final plan = dayPlan(days);
    // Alumni don't train that day, so they aren't given training.
    expect([for (final p in plan) p['group_id']], ['g1', 'g2', 'g3']);
    expect(plan[0]['cancel'], ['am']);
    expect(plan[0]['sessions'], [
      {
        'id': 'pm',
        'start': dbTime(7 * 60),
        'end': dbTime(9 * 60),
        'label': null,
        'venue': 'Main',
        'notes': null,
      },
    ]);
    expect((plan[2]['sessions'] as List).single.containsKey('id'), isFalse);
  });

  test('same pool keeps times; no training cancels; undo forgets', () {
    final days = week();
    for (final d in days) {
      d.setPool('Rizal');
    }
    expect([for (final p in dayPlan(days)) p['group_id']], ['g1', 'g2']);
    expect(days[1].slots.single.start, 15 * 60);
    days[1].undo();
    expect(days[1].changed, isFalse);
    days[0].removeAll();
    expect(dayPlan(days).single['cancel'], ['am', 'pm']);
  });

  test('bringing back a cancelled session is sent; leaving it is not', () {
    final d = GroupDay(gold, [session('x', 'g1', 6, 8, cancelled: true)]);
    expect(d.changed, isFalse);
    d.slots.single.off = false;
    expect((dayPlan([d]).single['sessions'] as List).single['id'], 'x');
  });

  test('moving the start keeps the length', () {
    final s = DaySlot.added(start: 16 * 60, end: 18 * 60)..moveStart(7 * 60);
    expect(s.end, 9 * 60);
    s.moveStart(23 * 60);
    expect(s.end, 23 * 60 + 59);
  });

  for (final width in [320.0, 390.0, 1200.0]) {
    testWidgets('set groups differently and save (${width.toInt()}px)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final calls = <(String, Map<String, dynamic>)>[];
      await tester.pumpWidget(_app(week(), calls));
      await tester.pumpAndSettle();
      expect(find.textContaining('Save '), findsNothing);
      expect(find.text('Back to usual'), findsNothing);

      // Same time for everyone...
      await tester.tap(find.text('Same time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('for 3 groups'), findsOneWidget);
      // ...then Silver off, and Bronze as it was.
      await tester.tap(find.byTooltip('No training').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo').last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('for 2 groups'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final (fn, params) = calls.single;
      expect(fn, 'set_day_schedule');
      expect(params['p_date'], dbDate(dateOnly()));
      expect(params['p_notify'], isTrue);
      final plan = params['p_plan'] as List;
      expect(plan.length, 2);
      expect(plan[1]['cancel'], ['s']);
      expect(find.byType(ChangeDayScreen), findsNothing);
    });
  }

  testWidgets('leaving with unsaved changes asks first', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(week(), []));
    await tester.pumpAndSettle();
    // No changes yet: leaves right away. Open it again.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(ChangeDayScreen), findsNothing);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No training').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(ChangeDayScreen), findsOneWidget);
  });

  testWidgets('a changed day can go back to usual', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <(String, Map<String, dynamic>)>[];
    await tester.pumpWidget(_app(week(changed: true), calls));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back to usual'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back to usual').last);
    await tester.pumpAndSettle();
    expect(calls.single.$1, 'reset_day_schedule');
    expect(calls.single.$2['p_group_ids'], ['g2']);
  });
}

/// Opens the screen on top of a page, so closing it can be checked.
Widget _app(List<GroupDay> days, List<(String, Map<String, dynamic>)> calls) =>
    MaterialApp(
      theme: brandTheme(),
      home: Builder(
        builder: (context) {
          void open() => Navigator.of(context).push(
            MaterialPageRoute<bool>(
              builder: (_) => ChangeDayScreen(
                club: Membership(
                  clubId: 'c',
                  clubName: 'Club',
                  clubStatus: 'approved',
                  role: 'head_coach',
                  canCreateGroups: true,
                  canMoveSwimmers: true,
                ),
                loader: (_) async => days,
                rpc: (fn, params) async => calls.add((fn, params)),
              ),
            ),
          );
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (calls.isEmpty && !_opened.contains(calls)) {
              _opened.add(calls);
              open();
            }
          });
          return Scaffold(
            body: Center(
              child: TextButton(onPressed: open, child: const Text('open')),
            ),
          );
        },
      ),
    );

final _opened = Set<List<Object>>.identity();
