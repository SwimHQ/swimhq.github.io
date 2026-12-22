import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/widgets/cant_make_it.dart';
import 'package:swimbase/widgets/swimmer_schedule.dart';

ScheduleEntry session(
  String id,
  DateTime date, {
  String status = 'scheduled',
}) => ScheduleEntry(
  date: date,
  groupId: 'g',
  groupName: 'Seniors',
  status: status,
  sessionId: id,
  start: 990,
  end: 1140,
  label: 'PM',
);

Widget app(Widget child) => MaterialApp(
  theme: brandTheme(),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  final day = dateOnly().add(const Duration(days: 1));

  test('a session can be missed until it ends', () {
    final e = session('a', DateTime(2026, 12, 22)); // 4:30-7:00 PM
    bool at(int h, int m) =>
        canReportAbsence(e, now: DateTime(2026, 12, 22, h, m));
    expect(at(18, 59), isTrue);
    expect(at(19, 0), isFalse);
    final now = DateTime(2026, 12, 1);
    for (final status in ['cancelled', 'rest']) {
      expect(
        canReportAbsence(
          session('a', DateTime(2026, 12, 22), status: status),
          now: now,
        ),
        isFalse,
      );
    }
  });

  test('attendance starts as Excused for them, and a saved mark wins', () {
    RosterEntry entry(String? status) => RosterEntry(
      swimmerId: 's',
      firstName: 'Mia',
      lastName: 'Santos',
      status: status,
    );
    expect(startingMark(entry(null), unmarked: 'absent', absence: 'school'), (
      status: 'excused',
      reason: 'school',
    ));
    expect(
      startingMark(entry('present'), unmarked: 'absent', absence: 'school'),
      (status: 'present', reason: null),
    );
    expect(startingMark(entry(null), unmarked: 'absent'), (
      status: 'absent',
      reason: null,
    ));
  });

  testWidgets('Pick sessions and a reason, then send', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    CantMakeIt? sent;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => sent = await showCantMakeIt(
              context,
              entries: [
                for (var i = 0; i < 12; i++)
                  session('s$i', day.add(Duration(days: i))),
              ],
              absences: {'s0': 'family'},
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The one already reported isn't offered again.
    expect(find.textContaining(formatDayShort(day)), findsNothing);
    final send = find.text('Tell the coaches');
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent, isNull, reason: 'nothing picked yet');
    await tester.tap(
      find.textContaining(formatDayShort(day.add(const Duration(days: 1)))),
    );
    await tester.tap(find.text('School'));
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent?.sessionIds, ['s1']);
    expect(sent?.reason, 'school');
  });

  testWidgets('The schedule shows what was reported, with Undo', (
    tester,
  ) async {
    ScheduleEntry? undone;
    await tester.pumpWidget(
      app(
        SwimmerScheduleView(
          entries: [session('a', day), session('b', day)],
          firstDays: 7,
          absences: const {'a': 'medical'},
          onReport: () {},
          onTakeBack: (e) => undone = e,
        ),
      ),
    );
    expect(find.text('Can\'t make it (Medical)'), findsOneWidget);
    expect(find.text('Can\'t make it'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    expect(undone?.sessionId, 'a');
  });

  testWidgets('Coaches get no button', (tester) async {
    await tester.pumpWidget(
      app(SwimmerScheduleView(entries: [session('a', day)])),
    );
    expect(find.text('Can\'t make it'), findsNothing);
  });
}
