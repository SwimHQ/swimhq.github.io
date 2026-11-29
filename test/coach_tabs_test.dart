import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/screens/club_screen.dart';

void main() {
  for (final width in [320.0, 360.0, 412.0]) {
    testWidgets('Coach tabs fit on a ${width.toInt()}px wide phone', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          home: Scaffold(
            bottomNavigationBar: CoachTabBar(
              selectedIndex: 0,
              onSelected: (_) {},
            ),
          ),
        ),
      );

      // No "overflowed" errors while laying out the tabs.
      expect(tester.takeException(), isNull);
      for (final label in [
        'Team\nDashboard',
        'Training\nGroups',
        'Team\nCalendar',
        'Meet\nResults',
        'Club\nManagement',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
    });
  }
}
