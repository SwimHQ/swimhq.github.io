import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/widgets/my_profile_card.dart';
import 'package:swimbase/widgets/upcoming_birthdays.dart';

Swimmer swimmer(
  String first,
  String last,
  DateTime birth, {
  bool active = true,
}) => Swimmer(
  id: '$first$last',
  firstName: first,
  lastName: last,
  birthDate: birth,
  gender: 'female',
  active: active,
);

void main() {
  final today = DateTime(2026, 11, 30);
  final swimmers = [
    swimmer('Ana', 'Cruz', DateTime(2014, 12, 3)),
    swimmer('Ben', 'Abad', DateTime(2013, 11, 29)), // yesterday: next year
    swimmer('Cara', 'Diaz', DateTime(2015, 11, 30)), // today
    swimmer('Dan', 'Bato', DateTime(2012, 12, 3)), // same day as Ana
    swimmer('Eli', 'Go', DateTime(2016, 1, 10)),
    swimmer('Fay', 'Uy', DateTime(2011, 2, 2)),
    swimmer('Gus', 'Lim', DateTime(2014, 12, 1), active: false), // left
  ];

  test('next 5 birthdays, soonest first, rolling into next months', () {
    final list = upcomingBirthdays(swimmers, today: today);
    expect(
      [for (final b in list) b.name],
      ['Diaz, Cara', 'Bato, Dan', 'Cruz, Ana', 'Go, Eli', 'Uy, Fay'],
    );
    expect(list.first.turning, 11);
    expect(list.first.date, today);
    expect(list[3].date, DateTime(2027, 1, 10));
    expect(list[3].turning, 11);
  });

  test('29 Feb birthdays show on 28 Feb in other years', () {
    final leap = swimmer('Lea', 'Pe', DateTime(2012, 2, 29));
    final list = upcomingBirthdays([leap], today: today);
    expect(list.single.date, DateTime(2027, 2, 28));
    expect(list.single.turning, 15);
  });

  test('coaches\' birthdays mix in with the swimmers\'', () {
    final list = upcomingBirthdays(
      swimmers,
      coaches: [(name: 'Miguel Ibazeta', birthDate: DateTime(1990, 12, 2))],
      today: today,
    );
    expect(list[1].name, 'Miguel Ibazeta');
    expect(list[1].coach, isTrue);
    expect(list[1].date, DateTime(2026, 12, 2));
    expect(list.length, 5);
  });

  testWidgets('card shows coaches with a Coach tag and no age', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UpcomingBirthdaysCard(
            swimmers: swimmers,
            coaches: [
              (name: 'Miguel Ibazeta', birthDate: DateTime(1990, 12, 2)),
            ],
            today: today,
          ),
        ),
      ),
    );
    expect(find.text('Miguel Ibazeta (Coach)'), findsOneWidget);
    expect(find.text('Wed 2 Dec'), findsOneWidget);
  });

  testWidgets('My details asks coaches for an optional birthday', (
    tester,
  ) async {
    ProfileEdit? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              saved = await showDialog<ProfileEdit>(
                context: context,
                builder: (_) => EditProfileDialog(
                  name: 'Miguel',
                  phone: '',
                  askBirthday: true,
                  birthDate: DateTime(1990, 12, 2),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Birthday  2 Dec 1990'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved?.birthDate, DateTime(1990, 12, 2));
  });

  testWidgets('My details has no birthday for parents and swimmers', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: EditProfileDialog(name: 'Pat', phone: ''),
        ),
      ),
    );
    expect(find.text('Add your birthday (optional)'), findsNothing);
  });

  testWidgets('card shows names last name first and the age they turn', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UpcomingBirthdaysCard(swimmers: swimmers, today: today),
        ),
      ),
    );
    expect(find.text('Upcoming birthdays'), findsOneWidget);
    expect(find.text('Diaz, Cara'), findsOneWidget);
    expect(find.text('Today  ·  turns 11'), findsOneWidget);
    expect(find.text('Thu 3 Dec  ·  turns 14'), findsOneWidget);
    expect(find.text('Lim, Gus'), findsNothing);
  });
}
