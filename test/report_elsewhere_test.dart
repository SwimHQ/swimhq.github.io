import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/logic.dart';
import 'package:swimbase/models.dart';
import 'package:swimbase/screens/attendance_report_screen.dart';

import 'support/pretend_supabase.dart';

// Swimmers who train with another club aren't in the attendance report.
// All names are made up.
void main() {
  setUpAll(startPretendSupabase);

  testWidgets('The report leaves out who trains with another club', (
    tester,
  ) async {
    clearPretendSupabase();
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tables['groups'] = [
      {'id': 'g', 'name': 'Dolphins', 'level': 1},
    ];
    tables['sessions'] = [
      {'id': 's', 'session_date': dbDate(dateOnly()), 'group_id': 'g'},
    ];
    tables['swimmers'] = [
      {'id': 'a', 'first_name': 'Finn', 'last_name': 'Aquino'},
      {'id': 'b', 'first_name': 'Coral', 'last_name': 'Delgado'},
    ];
    tables['attendance'] = [
      for (final id in ['a', 'b'])
        {'id': id, 'session_id': 's', 'swimmer_id': id, 'status': 'present'},
    ];
    Future<void> open() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          home: AttendanceReportScreen(
            club: Membership.fromRow({
              'role': 'head_coach',
              'clubs': {'id': 'club', 'name': 'Sample', 'status': 'approved'},
            }),
          ),
        ),
      );
      await settle(tester);
    }

    await open();
    expect(find.textContaining('Aquino'), findsWidgets);
    expect(find.textContaining('Delgado'), findsWidgets);
    tables['training_elsewhere'] = [
      {'swimmer_id': 'b'},
    ];
    await open();
    expect(find.textContaining('Aquino'), findsWidgets);
    expect(find.textContaining('Delgado'), findsNothing);
  });
}
