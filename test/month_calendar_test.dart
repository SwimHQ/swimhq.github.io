import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/month_calendar.dart';

Swimmer swimmer(String first, DateTime birth, {bool active = true}) => Swimmer(
  id: first,
  firstName: first,
  lastName: 'Cruz',
  birthDate: birth,
  gender: 'female',
  active: active,
);

void main() {
  test('month grid is whole weeks, Monday to Sunday', () {
    // December 2026 starts on a Tuesday and ends on a Thursday.
    final days = monthGridDays(DateTime(2026, 12));
    expect(days.length % 7, 0);
    expect(days.first, DateTime(2026, 11, 30)); // Monday
    expect(days.last, DateTime(2027, 1, 3)); // Sunday
    expect(days.length, 35);
    expect(days.where((d) => d.month == 12).length, 31);
    for (var i = 0; i < days.length; i++) {
      expect(days[i].weekday, i % 7 + 1);
    }
  });

  test('month that starts on a Monday has no days before it', () {
    // February 2027 starts on a Monday.
    final days = monthGridDays(DateTime(2027, 2));
    expect(days.first, DateTime(2027, 2, 1));
    expect(days.last, DateTime(2027, 2, 28));
    expect(days.length, 28);
  });

  test('birthdays on a day, A to Z, leap-day on 28 Feb', () {
    final swimmers = [
      swimmer('Zoe', DateTime(2012, 12, 9)),
      swimmer('Ana', DateTime(2014, 12, 9)),
      swimmer('Left', DateTime(2014, 12, 9), active: false),
      swimmer('Leap', DateTime(2012, 2, 29)),
    ];
    final CoachBirthday coach = (
      name: 'Coach Ben',
      birthDate: DateTime(1990, 12, 9),
    );
    expect(birthdaysOnDay(swimmers, [coach], DateTime(2026, 12, 9)), [
      'Ana Cruz',
      'Coach Ben (Coach)',
      'Zoe Cruz',
    ]);
    expect(birthdaysOnDay(swimmers, [], DateTime(2027, 2, 28)), ['Leap Cruz']);
    expect(birthdaysOnDay(swimmers, [], DateTime(2028, 2, 28)), isEmpty);
  });

  test('events cover every day from first to last', () {
    final e = ClubEvent.fromRow({
      'id': 'e',
      'club_id': 'c',
      'title': 'Meet',
      'kind': 'meet',
      'start_date': '2026-12-12',
      'end_date': '2026-12-14',
    });
    expect(eventOnDay(e, DateTime(2026, 12, 11)), isFalse);
    expect(eventOnDay(e, DateTime(2026, 12, 12)), isTrue);
    expect(eventOnDay(e, DateTime(2026, 12, 14)), isTrue);
    expect(eventOnDay(e, DateTime(2026, 12, 15)), isFalse);
  });

  testWidgets('tap a session on today to change its time', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final today = dateOnly();
    final sessions = [
      TrainingSession(
        id: 's1',
        groupId: 'g1',
        date: today,
        start: 6 * 60,
        end: 8 * 60,
      ),
      TrainingSession(
        id: 's2',
        groupId: 'g2',
        date: today,
        start: 16 * 60,
        end: 18 * 60,
      ),
    ];
    await tester.pumpWidget(_calendar(sessions, {'g1'}));
    await tester.pumpAndSettle();
    expect(find.text(monthLabel(today)), findsOneWidget);
    expect(find.text('6:00-8:00 AM  ·  Gold'), findsOneWidget);
    expect(find.text('4:00-6:00 PM  ·  Silver'), findsOneWidget);
    // Silver isn't this coach's to change: no menu, no tap.
    expect(find.byType(PopupMenuButton<String>), findsOneWidget);
    await tester.tap(find.text('6:00-8:00 AM  ·  Gold'));
    await tester.pumpAndSettle();
    expect(find.text('Gold, ${formatDayShort(today)}'), findsOneWidget);
    expect(
      find.text('Only this day changes. The weekly schedule stays.'),
      findsOneWidget,
    );
  });

  testWidgets('arrows change the month', (tester) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final today = dateOnly();
    await tester.pumpWidget(_calendar(const [], const {}));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    expect(
      find.text(monthLabel(DateTime(today.year, today.month + 1))),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Previous month'));
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(
      find.text(monthLabel(DateTime(today.year, today.month - 1))),
      findsOneWidget,
    );
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text(monthLabel(today)), findsOneWidget);
  });
}

final _club = Membership(
  clubId: 'c',
  clubName: 'Club',
  clubStatus: 'approved',
  role: 'head_coach',
  canCreateGroups: true,
  canMoveSwimmers: true,
);

Widget _calendar(List<TrainingSession> sessions, Set<String> editable) =>
    MaterialApp(
      home: Scaffold(
        body: ListView(
          children: [
            MonthCalendarView(
              club: _club,
              groups: [
                Group(id: 'g1', name: 'Gold', level: 3, colour: 'gold'),
                Group(id: 'g2', name: 'Silver', level: 2),
              ],
              swimmers: const [],
              coaches: const [],
              onOpenEvent: (_) async {},
              onNewEvent: (_) async {},
              loader: (days) async =>
                  MonthCalendarData(sessions, const [], editable),
            ),
          ],
        ),
      ),
    );
