import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/screens/coach_menu.dart';

/// A page with the menu button, and a menu of 30 tools. Tool 1 opens a page.
class _Club extends StatelessWidget {
  const _Club(this.menu, this.tapped);
  final CoachMenu menu;
  final List<String> tapped;

  @override
  Widget build(BuildContext context) {
    void open() => menu.open(
      context,
      clubName: 'Test Club',
      sections: [
        (
          'Tools',
          [
            for (var i = 0; i < 30; i++)
              (
                Icons.pool,
                'Tool $i',
                () {
                  tapped.add('Tool $i');
                  if (i != 1) return;
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          Scaffold(appBar: AppBar(title: const Text('A page'))),
                    ),
                  );
                },
              ),
          ],
        ),
      ],
    );
    return CoachMenuEdge(
      onOpen: open,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Dashboard'),
          actions: [CoachMenuButton(onPressed: open)],
        ),
      ),
    );
  }
}

void main() {
  late CoachMenu menu;
  late List<String> tapped;

  Future<void> show(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    menu = CoachMenu();
    tapped = [];
    await tester.pumpWidget(
      MaterialApp(theme: brandTheme(), home: _Club(menu, tapped)),
    );
  }

  final panel = find.byType(CoachMenuDrawer);
  final button = find.byTooltip('Menu');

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
      await show(tester, width);
      expect(panel, findsNothing);
      expect(menu.panel, isNull);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(panel).right, width);
      expect(tester.getSize(panel), Size(CoachMenuDrawer.widthFor(width), 600));
      expect(menu.panel, isNotNull);

      // Tapping a choice closes the menu and does the action.
      await tester.tap(find.text('Tool 2'));
      await tester.pumpAndSettle();
      expect(tapped, ['Tool 2']);
      expect(panel, findsNothing);
    });
  }

  testWidgets('Opens every time, after every way of closing it', (
    tester,
  ) async {
    await show(tester, 1200);
    final ways = <Future<void> Function()>[
      () => tester.tap(find.byTooltip('Close menu')),
      () => tester.tapAt(const Offset(300, 300)),
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      () => tester.binding.handlePopRoute(),
      () async => menu.close(),
      () => tester.tap(find.text('Tool 2')),
    ];
    // Also when the button is clicked while the menu still slides away.
    for (final wait in [0, 50, 150, 1000]) {
      for (final close in ways) {
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(panel, findsOneWidget);
        await close();
        await tester.pump();
        await tester.pump(Duration(milliseconds: wait));
        await tester.tapAt(const Offset(1176, 28));
        await tester.pumpAndSettle();
        expect(menu.isOpen, isTrue, reason: 'after $wait ms');
        expect(panel, findsOneWidget);
        menu.close();
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(find.text('Dashboard'), findsOneWidget);
      }
    }
  });

  testWidgets('In and out of a tool, many times', (tester) async {
    await show(tester, 1200);
    for (var i = 0; i < 20; i++) {
      await tester.tap(button);
      await tester.pumpAndSettle();
      // A double click opens one page, not two.
      final at = tester.getCenter(find.text('Tool 1'));
      await tester.tapAt(at);
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(find.text('A page'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Dashboard'), findsOneWidget);
    }
    expect(tapped, hasLength(20));
  });

  testWidgets('The X stays in the corner when the menu is scrolled', (
    tester,
  ) async {
    await show(tester, 1200);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final corner = tester.getCenter(find.byTooltip('Close menu'));
    await tester.drag(find.text('Tool 5'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Tool 0').hitTestable(), findsNothing);

    await tester.tapAt(corner);
    await tester.pumpAndSettle();
    expect(tapped, isEmpty);
    expect(panel, findsNothing);
  });

  testWidgets('Phones: swipe in from the edge, and swipe away', (tester) async {
    await show(tester, 390);
    await tester.dragFrom(const Offset(385, 300), const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(panel, findsOneWidget);
    // A small swipe lets it slide back; a long one closes it.
    await tester.drag(panel, const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(tester.getRect(panel).right, 390);
    await tester.drag(panel, const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(panel, findsOneWidget);
    // Dragged all the way out.
    await tester.drag(panel, const Offset(380, 0));
    await tester.pumpAndSettle();
    expect(menu.isOpen, isFalse);
    expect(panel, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
