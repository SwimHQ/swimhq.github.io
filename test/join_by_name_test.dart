import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/screens/link_requests.dart';

import 'support/pretend_supabase.dart';

/// Opens the screen from another one, like the app does.
Future<void> _open(WidgetTester tester, {bool joinLink = false}) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<bool>(
                builder: (_) => FindMyChildScreen(
                  asSwimmer: false,
                  joinToken: joinLink ? 'TESTLINK' : null,
                  joinClub: joinLink
                      ? {'club_id': 'c1', 'club_name': 'Test Rays'}
                      : null,
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Ticks "I am this swimmer's parent or guardian, and I agree...".
Future<void> _agree(WidgetTester tester) async {
  await tester.ensureVisible(find.byType(Checkbox));
  await tester.tap(find.byType(Checkbox));
  await tester.pumpAndSettle();
}

Future<void> _fillIn(WidgetTester tester) async {
  await tester.enterText(find.widgetWithText(TextField, 'First name'), 'Lia ');
  await tester.enterText(find.widgetWithText(TextField, 'Last name'), 'Santos');
  await tester.pump();
  await tester.tap(find.text('Enter birthday'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  testWidgets('the name is typed, never picked from a list', (tester) async {
    functions['find_clubs_to_join'] = [
      {'club_id': 'c1', 'club_name': 'Test Rays', 'school_name': null},
    ];
    functions['request_link_by_name'] = {'status': 'sent'};
    await _open(tester);
    await tester.enterText(find.byType(TextField), 'rays');
    await settle(tester);
    await tester.tap(find.text('Test Rays'));
    await settle(tester);
    expect(called, isNot(contains('club_swimmer_names')));

    final send = find.widgetWithText(FilledButton, 'Send request to the coach');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await _fillIn(tester);
    // Not before the parent agrees.
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await _agree(tester);
    await tester.ensureVisible(send);
    await tester.tap(send);
    await settle(tester);
    expect(sent['request_link_by_name'], {
      'p_club_id': 'c1',
      'p_first_name': 'Lia',
      'p_last_name': 'Santos',
      'p_birth_date': dbDate(DateTime(DateTime.now().year - 10, 1, 1)),
      'p_role': 'parent',
    });
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('QR code: no match offers the head coach', (tester) async {
    functions['request_link_by_name'] = {'status': 'no_match', 'tries_left': 4};
    functions['ask_head_coach_by_name'] = {'status': 'sent'};
    await _open(tester, joinLink: true);
    const ask = 'Not sure of the birthday? Ask the head coach instead';
    expect(find.text(ask), findsNothing);
    await _fillIn(tester);
    await _agree(tester);
    await tester.ensureVisible(find.text('Link me'));
    await tester.tap(find.text('Link me'));
    await settle(tester);
    expect(sent['request_link_by_name']!['p_token'], 'TESTLINK');
    expect(find.textContaining('4 tries left today'), findsOneWidget);
    await tester.ensureVisible(find.text(ask));
    await tester.tap(find.text(ask));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Ask the head coach'));
    await settle(tester);
    expect(sent['ask_head_coach_by_name'], {
      'p_token': 'TESTLINK',
      'p_first_name': 'Lia',
      'p_last_name': 'Santos',
      'p_role': 'parent',
    });
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('QR code: a new swimmer keeps what was typed', (tester) async {
    functions['request_new_swimmer'] = {'status': 'sent'};
    await _open(tester, joinLink: true);
    await _fillIn(tester);
    await _agree(tester);
    await tester.ensureVisible(find.text('New to the club? Ask to be added'));
    await tester.tap(find.text('New to the club? Ask to be added'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Female'));
    await tester.pump();
    await tester.ensureVisible(find.text('Add this swimmer'));
    await tester.tap(find.text('Add this swimmer'));
    await settle(tester);
    expect(sent['request_new_swimmer']!['p_first_name'], 'Lia');
    expect(sent['request_new_swimmer']!['p_gender'], 'female');
  });
}
