import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/screens/admin_screen.dart';

import 'support/pretend_supabase.dart';

Map<String, dynamic> person(
  String name, {
  String signedUp = '2026-12-01T00:00:00Z',
  String? lastSignIn,
  List<Map<String, dynamic>> clubs = const [],
}) => {
  'user_id': name,
  'full_name': name,
  'email': '${name.toLowerCase().replaceAll(' ', '.')}@example.com',
  'signed_up_at': signedUp,
  'last_sign_in_at': lastSignIn,
  'is_owner': false,
  'clubs': clubs,
  'schools': <String>[],
};

Map<String, dynamic> club(String role) => {
  'id': 'c1',
  'name': 'Manila Marlins',
  'status': 'approved',
  'role': role,
};

Map<String, dynamic> change(int i) => {
  'entry': 'club-$i',
  'happened_at': '2026-12-01T00:00:00Z',
  'by_me': false,
  'actor': 'Coach Test',
  'place': 'Manila Marlins',
  'action': 'swimmer_deleted',
  'about': 'Swimmer $i',
  'details': <String, dynamic>{},
};

Future<void> open(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: AdminScreen()));
  await settle(tester);
}

void main() {
  setUpAll(startPretendSupabase);
  setUp(() {
    clearPretendSupabase();
    functions['admin_people'] = [
      person('Ana Coach', clubs: [club('head_coach')]),
      person(
        'Ben Parent',
        signedUp: '2026-12-20T00:00:00Z',
        clubs: [club('parent')],
      ),
    ];
    functions['admin_changes'] = <Object>[];
    functions['admin_plans'] = {'on': false};
  });

  test('sorting puts people who never signed in last', () {
    final people = [
      for (final r in [
        person('A'),
        person('B', lastSignIn: '2026-12-02T00:00:00Z'),
        person('C', lastSignIn: '2026-12-09T00:00:00Z'),
      ])
        AdminPerson.fromRow(r),
    ];
    expect(sortPeople(people, PeopleOrder.lastSignIn).map((p) => p.name), [
      'C',
      'B',
      'A',
    ]);
  });

  test('changes read as plain words, also unknown ones', () {
    expect(changeLabel('swimmer_deleted'), 'Swimmer deleted');
    expect(changeLabel('some_new_thing'), 'Some new thing');
  });

  testWidgets('finds people by name, email or club', (tester) async {
    await open(tester);
    expect(find.text('2 people'), findsOneWidget);
    expect(find.textContaining('Last sign-in: never'), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), 'ben.parent@');
    await tester.pump();
    expect(find.text('Ben Parent'), findsOneWidget);
    expect(find.text('Ana Coach'), findsNothing);
    await tester.enterText(find.byType(TextField), 'marlins');
    await tester.pump();
    expect(find.text('Ana Coach'), findsOneWidget);
  });

  testWidgets('"See what they see" is for families only', (tester) async {
    await open(tester);
    await tester.tap(find.text('Ana Coach'));
    await tester.pumpAndSettle();
    expect(find.text('Send a password reset'), findsOneWidget);
    expect(find.textContaining('See what they see'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ben Parent'));
    await tester.pumpAndSettle();
    expect(find.text('See what they see as a parent'), findsOneWidget);
  });

  testWidgets('changes load a page at a time, and "Only mine" starts over', (
    tester,
  ) async {
    functions['admin_changes'] = (Map<String, dynamic> sent) => [
      for (var i = sent['p_offset'] as int; i < 60; i++)
        if (i < (sent['p_offset'] as int) + (sent['p_limit'] as int)) change(i),
    ];
    await open(tester);
    await tester.tap(find.text('Changes'));
    await settle(tester);
    expect(find.text('Swimmer deleted: Swimmer 0'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Show older changes'),
      800,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Show older changes'));
    await settle(tester);
    expect(sent['admin_changes']!['p_offset'], 50);
    await tester.scrollUntilVisible(
      find.text('That is everything.'),
      800,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.scrollUntilVisible(
      find.text('Only mine'),
      -2000,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Only mine'));
    await settle(tester);
    expect(sent['admin_changes']!['p_mine'], true);
    expect(sent['admin_changes']!['p_offset'], 0);
  });

  testWidgets('no sign of plans or refunds while switched off', (tester) async {
    await open(tester);
    expect(find.text('Plans'), findsNothing);
    expect(find.textContaining('efund'), findsNothing);
  });

  testWidgets('switched on: a refund sends the amount left, in cents', (
    tester,
  ) async {
    functions['admin_plans'] = {
      'on': true,
      'clubs': [
        {'id': 'c1', 'name': 'Manila Marlins', 'plan': 'paid'},
      ],
      'payments': [
        {
          'id': 'pay1',
          'club': 'Manila Marlins',
          'amount_cents': 50000,
          'currency': 'PHP',
          'paid_at': '2026-12-01T00:00:00Z',
          'refund_cents': 10050,
        },
      ],
    };
    functions['admin_request_refund'] = 'r1';
    await open(tester);
    await tester.tap(find.text('Plans'));
    await settle(tester);
    await tester.tap(find.text('Refund'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Left early');
    await tester.tap(find.text('Ask for refund'));
    await settle(tester);
    expect(sent['admin_request_refund'], {
      'p_payment_id': 'pay1',
      'p_amount_cents': 39950,
      'p_reason': 'Left early',
    });
  });
}
