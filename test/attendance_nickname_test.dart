import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/attendance_screen.dart';

import 'support/pretend_supabase.dart';

void main() {
  setUpAll(startPretendSupabase);
  setUp(clearPretendSupabase);

  testWidgets('taking attendance shows and finds nicknames', (tester) async {
    functions['session_roster'] = [
      {'swimmer_id': 's1', 'first_name': 'Ramon', 'last_name': 'Silang'},
      {'swimmer_id': 's2', 'first_name': 'Paolo', 'last_name': 'Vega'},
    ];
    functions['session_joined_later'] = <String>[];
    tables['swimmers'] = [
      {'id': 's1', 'nickname': 'Monch'},
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: AttendanceScreen(
          club: Membership(
            clubId: 'c1',
            clubName: 'Test Club',
            clubStatus: 'approved',
            role: 'head_coach',
            canCreateGroups: true,
            canMoveSwimmers: true,
          ),
          session: SessionOverview(
            sessionId: 'x1',
            groupId: 'g1',
            groupName: 'Seniors',
            groupLevel: 1,
            date: DateTime.now(),
            start: 360,
            end: 480,
            marked: 0,
            swimmers: 2,
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Silang, Ramon "Monch"'), findsOneWidget);
    expect(find.text('Vega, Paolo'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Search swimmers'),
      'monch',
    );
    await settle(tester);
    expect(find.text('Silang, Ramon "Monch"'), findsOneWidget);
    expect(find.text('Vega, Paolo'), findsNothing);
  });
}
