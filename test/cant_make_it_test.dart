import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/widgets/cant_make_it.dart';
import 'package:swimbase/widgets/family_schedule.dart';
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

Swimmer _child(String id, String first) => Swimmer(
  id: id,
  firstName: first,
  lastName: 'Santos',
  birthDate: DateTime(2014, 5, 1),
  gender: 'female',
);

/// The part of the sheet that scrolls.
final _sheetList = find
    .descendant(
      of: find.byType(CantMakeItSheet),
      matching: find.byType(Scrollable),
    )
    .first;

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

  test('what the coach reads', () {
    expect(
      absenceText((reason: 'medical', note: null)),
      'Can\'t make it (Medical)',
    );
    expect(
      absenceText((reason: 'school', note: 'Exam until 5 PM')),
      'Can\'t make it (School): Exam until 5 PM',
    );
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
              sessions: missableSessions([
                (
                  swimmer: _child('m', 'Mia'),
                  entries: [
                    for (var i = 0; i < 12; i++)
                      session('s$i', day.add(Duration(days: i))),
                  ],
                  absences: {'s0': (reason: 'family', note: null)},
                ),
              ]),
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
    Future<void> show(Finder f) =>
        tester.scrollUntilVisible(f, 80, scrollable: _sheetList);
    // Only the first five days, until asked for more.
    await show(find.text('Show more days (6)'));
    await show(find.text('School'));
    await tester.tap(find.text('School'));
    await show(find.byType(TextField));
    await tester.enterText(find.byType(TextField), ' Exam week ');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent?.sessions, {
      'm': ['s1'],
    });
    expect(sent?.reason, 'school');
    expect(sent?.note, 'Exam week');
  });

  testWidgets('Two children in the same session are told apart', (
    tester,
  ) async {
    CantMakeIt? sent;
    final trainings = [
      for (final s in [_child('m', 'Mia'), _child('l', 'Leo')])
        (
          swimmer: s,
          entries: [session('same', day)],
          absences: const <String, Absence>{},
        ),
    ];
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => sent = await showCantMakeIt(
              context,
              sessions: missableSessions(trainings),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Leo'));
    await tester.tap(find.text('Family'));
    await tester.pump();
    await tester.tap(find.text('Tell the coaches'));
    await tester.pumpAndSettle();
    expect(sent?.sessions, {
      'l': ['same'],
    });
  });

  testWidgets('Training shows what was reported, with Undo', (tester) async {
    (String, String?)? undone;
    await tester.pumpWidget(
      app(
        FamilyTrainingView(
          trainings: [
            (
              swimmer: _child('m', 'Mia'),
              entries: [session('a', day), session('b', day)],
              absences: const {'a': (reason: 'medical', note: 'Fever')},
            ),
            (
              swimmer: _child('l', 'Leo'),
              entries: [session('a', day)],
              absences: const {},
            ),
          ],
          onReport: () {},
          onTakeBack: (id, e) => undone = (id, e.sessionId),
        ),
      ),
    );
    // Only Mia's, not Leo's in the same session.
    expect(
      find.textContaining('Can\'t make it (Medical): Fever'),
      findsOneWidget,
    );
    expect(find.text('Can\'t make it'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    expect(undone, ('m', 'a'));
  });

  testWidgets('Coaches get no button', (tester) async {
    await tester.pumpWidget(
      app(SwimmerScheduleView(entries: [session('a', day)])),
    );
    expect(find.text('Can\'t make it'), findsNothing);
  });
}
