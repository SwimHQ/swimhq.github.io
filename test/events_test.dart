import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/events_tab.dart';
import 'package:swimbase/widgets/swimmer_events.dart';

final club = Membership(
  clubId: 'c',
  clubName: 'Club',
  clubStatus: 'approved',
  role: 'assistant_coach',
  canCreateGroups: false,
  canMoveSwimmers: false,
);
final groups = [
  Group(id: 'g1', name: 'Gold', level: 3),
  Group(id: 'g2', name: 'Silver', level: 2),
];

/// A tall phone screen, so the whole form is built at once.
void tallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('event form checks the title and the groups before saving', (
    tester,
  ) async {
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: EventFormScreen(club: club, groups: groups),
      ),
    );
    expect(find.text('New event'), findsOneWidget);
    // Meets have a pool course; socials don't.
    expect(find.text('LCM 50 m'), findsOneWidget);
    await tester.tap(find.text('Social'));
    await tester.pump();
    expect(find.text('LCM 50 m'), findsNothing);

    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Give the event a title.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Christmas party');
    await tester.tap(find.text('Whole club'));
    await tester.pump();
    expect(find.text('Gold'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(
      find.text('Pick at least one group, or Whole club.'),
      findsOneWidget,
    );
  });

  testWidgets('editing an event fills in the form and offers delete', (
    tester,
  ) async {
    final event = ClubEvent(
      id: 'e',
      title: 'Regional Champs',
      kind: 'meet',
      startDate: DateTime(2026, 12, 12),
      endDate: DateTime(2026, 12, 13),
      course: 'lcm',
      wholeClub: false,
      groupIds: ['g1'],
      cancelsTraining: true,
    );
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: EventFormScreen(club: club, groups: groups, event: event),
      ),
    );
    expect(find.text('Edit event'), findsOneWidget);
    expect(find.text('Regional Champs'), findsOneWidget);
    expect(find.byTooltip('Delete event'), findsOneWidget);
    expect(find.text('Notify families of the change'), findsOneWidget);
  });

  testWidgets('event row shows when, where and tags', (tester) async {
    final event = ClubEvent(
      id: 'e',
      title: 'Regional Champs',
      kind: 'meet',
      startDate: DateTime(2026, 12, 12),
      endDate: DateTime(2026, 12, 12),
      venue: 'City Aquatic Centre',
      course: 'scm',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EventTile(event: event, onTap: () {}),
        ),
      ),
    );
    expect(
      find.text('Sat 12 Dec  ·  City Aquatic Centre  ·  SCM'),
      findsOneWidget,
    );
  });

  testWidgets('meets pick swimmers going from the groups in For', (
    tester,
  ) async {
    Swimmer sw(String id, String first, String last, String group) => Swimmer(
      id: id,
      firstName: first,
      lastName: last,
      birthDate: DateTime(2012),
      gender: 'female',
      currentGroupId: group,
    );
    final swimmers = [
      sw('a', 'Zoe', 'Bautista', 'g1'),
      sw('b', 'Ana', 'Abad', 'g1'),
      sw('c', 'Carl', 'Cruz', 'g2'),
    ];
    final event = ClubEvent(
      id: 'e',
      title: 'Regional Champs',
      kind: 'meet',
      startDate: DateTime(2026, 12, 12),
      endDate: DateTime(2026, 12, 13),
      wholeClub: false,
      groupIds: ['g1'],
    );
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: EventFormScreen(
          club: club,
          groups: groups,
          event: event,
          swimmers: swimmers,
          goingIds: const ['a'],
        ),
      ),
    );
    expect(find.text('Swimmers going (1)'), findsOneWidget);
    expect(find.text('Bautista, Zoe'), findsOneWidget);

    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    // Only Gold swimmers, Last, First, A to Z.
    expect(find.text('Cruz, Carl'), findsNothing);
    final abad = tester.getTopLeft(find.text('Abad, Ana')).dy;
    final bautista = tester.getTopLeft(find.text('Bautista, Zoe')).dy;
    expect(abad, lessThan(bautista));
    await tester.tap(find.text('Abad, Ana'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Swimmers going (2)'), findsOneWidget);
    expect(find.text('Abad, Ana; Bautista, Zoe'), findsOneWidget);

    // Socials have nobody going.
    await tester.tap(find.text('Social'));
    await tester.pump();
    expect(find.text('Swimmers going (2)'), findsNothing);
  });

  test('who a meet is for, going by its name', () {
    for (final (name, want) in [
      ('Reef Interschool ALL BOYS', 'male'),
      ('all-girls sprint meet', 'female'),
      ('Harbor Cup (Boys only)', 'male'),
      ('Girls Only Invitational', 'female'),
      ('Harbor Cup', 'everyone'),
      ('Boys and girls relays', 'everyone'),
      ('All boys and all girls finals', 'everyone'),
      ('All boys / women open', 'everyone'),
      ('Cowboys Town Boys Cup', 'everyone'),
      ('Overall Boys Trophy', 'everyone'),
    ]) {
      expect(meetForFromName(name), want, reason: name);
    }
  });

  test('families only get meets their swimmer can be in', () {
    final row = {
      'event_id': 'e',
      'title': 'Reef Cup ALL BOYS',
      'kind': 'meet',
      'start_date': '2027-01-10',
      'end_date': '2027-01-10',
    };
    // Before the database update the name decides; after it, the coach does.
    expect(ClubEvent.fromRow(row).isFor('female'), isFalse);
    expect(ClubEvent.fromRow(row).isFor('male'), isTrue);
    expect(
      ClubEvent.fromRow({...row, 'meet_for': 'everyone'}).isFor('female'),
      isTrue,
    );
    expect(ClubEvent.fromRow({...row, 'meet_for': null}).onlyLabel, isNull);
    expect(ClubEvent.fromRow({...row, 'kind': 'social'}).onlyLabel, isNull);
  });

  final mixed = [
    for (final (id, first, gender) in [
      ('b1', 'Finn', 'male'),
      ('b2', 'Reef', 'male'),
      ('g1', 'Coral', 'female'),
      ('g2', 'Pearl', 'female'),
    ])
      Swimmer(
        id: id,
        firstName: first,
        lastName: 'Test',
        birthDate: DateTime(2012),
        gender: gender,
        currentGroupId: 'g1',
      ),
  ];

  testWidgets('tick all only ticks the boys or girls shown', (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: PickSwimmersGoingScreen(
          swimmers: mixed,
          groups: groups,
          groupIds: const {'g1'},
          picked: const {'g1'},
        ),
      ),
    );
    await tester.tap(find.text('Boys'));
    await tester.pump();
    expect(find.text('Test, Coral'), findsNothing);
    expect(find.text('1 girl is also ticked.'), findsOneWidget);
    await tester.tap(find.text('Tick all shown'));
    await tester.pump();
    expect(find.text('Swimmers going (3)'), findsOneWidget);
    await tester.tap(find.text('Show'));
    await tester.pump();
    expect(find.text('Test, Finn'), findsNothing);
    expect(find.text('2 boys are also ticked.'), findsOneWidget);
  });

  testWidgets('a boys only meet takes girls off, and back', (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: EventFormScreen(
          club: club,
          groups: groups,
          swimmers: mixed,
          goingIds: const ['b1', 'g1'],
          canPickMeetFor: true,
        ),
      ),
    );
    expect(find.text('Swimmers going (2)'), findsOneWidget);
    // A new meet follows its title.
    await tester.enterText(find.byType(TextField).first, 'Reef Cup ALL BOYS');
    await tester.pump();
    expect(find.text('Swimmers going (1)'), findsOneWidget);
    expect(
      find.text('1 girl ticked before will come off when you save.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.text('Test, Coral'), findsNothing);
    await tester.tap(find.text('Test, Reef'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Everyone'));
    await tester.pump();
    expect(find.text('Swimmers going (3)'), findsOneWidget);
    // The coach's own pick stays when the title changes.
    await tester.enterText(find.byType(TextField).first, 'Reef ALL BOYS Cup');
    await tester.pump();
    expect(find.text('Swimmers going (3)'), findsOneWidget);
  });

  testWidgets('a meet has a sign-up deadline with reminders', (tester) async {
    tallScreen(tester);
    final start = dateOnly().add(const Duration(days: 20));
    Future<void> open(ClubEvent event, {bool ready = true}) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: EventFormScreen(
            club: club,
            groups: groups,
            event: event,
            canSetDeadline: ready,
          ),
        ),
      );
    }

    ClubEvent meet({String? link, DateTime? by, DateTime? sent}) => ClubEvent(
      id: 'e',
      title: 'Reef Cup',
      kind: 'meet',
      startDate: start,
      endDate: start,
      link: link,
      signUpBy: by,
      signUpAlertAt: sent,
    );
    const again = 'Send sign-up alert again';

    // No link yet: nothing to send. Reminders show once there is a deadline.
    await open(meet());
    expect(find.text(again), findsNothing);
    expect(find.text('3 days before'), findsNothing);
    await tester.tap(find.text('Add sign-up deadline'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Sign up by ${formatDayShort(start)}'), findsOneWidget);
    bool ticked(String label) => tester
        .widget<FilterChip>(find.widgetWithText(FilterChip, label))
        .selected;
    expect(ticked('3 days before'), isTrue);
    expect(ticked('1 day before'), isTrue);
    expect(ticked('1 week before'), isFalse);
    await tester.tap(find.text('Remove'));
    await tester.pump();
    expect(find.text('Add sign-up deadline'), findsOneWidget);

    await open(
      meet(
        link: 'https://example.com/join',
        by: start.add(const Duration(days: 1)),
        sent: DateTime(2027, 1, 2, 15, 5),
      ),
    );
    expect(find.text(again), findsOneWidget);
    expect(find.text('Last sent Sat 2 Jan, 3:05 PM.'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(
      find.text('The sign-up deadline must be on or before the first day.'),
      findsOneWidget,
    );

    // Nothing new before the database update.
    await open(meet(link: 'https://example.com/join'), ready: false);
    expect(find.text(again), findsNothing);
    expect(find.text('Add sign-up deadline'), findsNothing);
  });

  testWidgets('no swimmers going picker before the database update', (
    tester,
  ) async {
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: EventFormScreen(club: club, groups: groups),
      ),
    );
    expect(find.text('Swimmers going'), findsNothing);
  });
}
