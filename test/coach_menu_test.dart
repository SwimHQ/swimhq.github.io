import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/screens/coach_menu.dart';

void main() {
  test('Side menu is about half the screen, between 280 and 380 wide', () {
    expect(CoachMenuDrawer.widthFor(700), 350);
    expect(CoachMenuDrawer.widthFor(390), 280); // phone: wide enough to read
    expect(CoachMenuDrawer.widthFor(300), 270); // tiny phone: 90%
    expect(CoachMenuDrawer.widthFor(1400), 380); // computer: stays a panel
  });

  for (final width in [320.0, 390.0, 1200.0]) {
    testWidgets('Menu button opens the side menu (${width.toInt()}px)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var tapped = '';
      CoachMenuItem item(IconData icon, String title) =>
          (icon, title, () => tapped = title);

      await tester.pumpWidget(
        MaterialApp(
          theme: brandTheme(),
          home: Scaffold(
            appBar: AppBar(
              title: const Text('Xavier School Swim Club'),
              actions: const [CoachMenuButton()],
            ),
            endDrawer: CoachMenuDrawer(
              clubName: 'Xavier School Swim Club',
              sections: [
                (
                  'Attendance',
                  [
                    item(Icons.calendar_month, 'Attendance for another day'),
                    item(Icons.upload_file, 'Upload attendance PDF'),
                  ],
                ),
                (
                  'Reports',
                  [
                    item(Icons.fact_check_outlined, 'Attendance report'),
                    item(Icons.emoji_events_outlined, 'Meet report'),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Upload attendance PDF'), findsNothing);
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Attendance'), findsOneWidget);
      expect(find.text('Upload attendance PDF'), findsOneWidget);

      // Tapping a choice closes the menu and does the action.
      await tester.tap(find.text('Meet report'));
      await tester.pumpAndSettle();
      expect(tapped, 'Meet report');
      expect(find.text('Upload attendance PDF'), findsNothing);
    });
  }

  testWidgets('The X stays in the corner when the menu is scrolled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var tapped = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(),
        home: Scaffold(
          appBar: AppBar(actions: const [CoachMenuButton()]),
          endDrawer: CoachMenuDrawer(
            clubName: 'Test Club',
            sections: [
              (
                'Tools',
                [
                  for (var i = 0; i < 30; i++)
                    (Icons.pool, 'Tool $i', () => tapped = 'Tool $i'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    final corner = tester.getCenter(find.byTooltip('Close menu'));
    await tester.drag(find.text('Tool 5'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Tool 0').hitTestable(), findsNothing);

    await tester.tapAt(corner);
    await tester.pumpAndSettle();
    expect(tapped, '');
    expect(find.byType(CoachMenuDrawer), findsNothing);
  });
}
