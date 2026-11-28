import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/brand/brand_colors.dart';
import 'package:swimbase/brand/swimhq_logo.dart';

SwimHQMarkPainter _painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.descendant(
                of: find.byType(SwimHQMark),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter!
        as SwimHQMarkPainter;

Widget _host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('Full logo shows the mark and reads SwimHQ', (tester) async {
    await tester.pumpWidget(_host(const SwimHQLogo()));
    expect(find.byType(SwimHQMark), findsOneWidget);
    expect(find.bySemanticsLabel('SwimHQ'), findsOneWidget);
  });

  testWidgets('Mark is navy and cyan on a light background', (tester) async {
    await tester.pumpWidget(_host(const SwimHQMark()));
    final p = _painter(tester);
    expect(p.top, BrandColors.cyan);
    expect(p.bottom, BrandColors.navy);
  });

  testWidgets('Mark turns white and cyan on a dark background', (tester) async {
    await tester.pumpWidget(
      _host(const SwimHQMark(), brightness: Brightness.dark),
    );
    expect(_painter(tester).bottom, BrandColors.white);

    await tester.pumpWidget(_host(const SwimHQMark(onDark: true)));
    expect(_painter(tester).bottom, BrandColors.white);
  });

  test('Theme uses the brand colours', () {
    final scheme = brandTheme().colorScheme;
    expect(scheme.primary, BrandColors.navy);
    expect(scheme.surface, BrandColors.lightBackground);
  });
}
