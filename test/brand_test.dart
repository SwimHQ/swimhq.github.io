import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/brand/brand_colors.dart';
import 'package:swimbase/brand/brand_theme.dart';
import 'package:swimbase/brand/swimhq_artwork.dart';
import 'package:swimbase/brand/swimhq_artwork_types.dart';
import 'package:swimbase/brand/swimhq_logo.dart';

SwimHQLogoPainter _painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.descendant(
                of: find.byType(SwimHQLogo),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter!
        as SwimHQLogoPainter;

Widget _host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('Every logo layout reads SwimHQ and keeps its shape', (
    tester,
  ) async {
    for (final logo in [
      const SwimHQLogo.horizontal(height: 30),
      const SwimHQLogo.stacked(height: 120),
      const SwimHQLogo.mark(height: 24),
      const SwimHQLogo.wordmark(height: 20),
    ]) {
      await tester.pumpWidget(_host(logo));
      expect(find.bySemanticsLabel('SwimHQ'), findsOneWidget);
      final size = tester.getSize(find.byType(SwimHQLogo));
      expect(size.width / size.height, closeTo(logo.artwork.aspectRatio, 0.01));
    }
  });

  testWidgets('Light background: navy Swim, cyan HQ', (tester) async {
    await tester.pumpWidget(_host(const SwimHQLogo.horizontal()));
    final p = _painter(tester);
    expect(p.colorOf(LogoRole.ink), BrandColors.navy);
    expect(p.colorOf(LogoRole.hq), BrandColors.cyanOnLight);
    expect(p.colorOf(LogoRole.down), BrandColors.blue);
  });

  testWidgets('Dark background: white Swim, electric cyan HQ', (tester) async {
    await tester.pumpWidget(
      _host(const SwimHQLogo.horizontal(), brightness: Brightness.dark),
    );
    expect(_painter(tester).colorOf(LogoRole.ink), BrandColors.white);
    expect(_painter(tester).colorOf(LogoRole.hq), BrandColors.cyan);

    await tester.pumpWidget(
      _host(const SwimHQLogo.horizontal(tone: LogoTone.onDark)),
    );
    expect(_painter(tester).colorOf(LogoRole.ink), BrandColors.white);
  });

  testWidgets('Monochrome logo uses one colour', (tester) async {
    await tester.pumpWidget(
      _host(
        const SwimHQLogo.stacked(
          tone: LogoTone.monochrome,
          monoColor: BrandColors.white,
        ),
      ),
    );
    final p = _painter(tester);
    for (final role in LogoRole.values) {
      expect(p.colorOf(role), BrandColors.white);
    }
  });

  testWidgets('App icon shows the full name', (tester) async {
    await tester.pumpWidget(_host(const SwimHQAppIcon(size: 96)));
    expect(find.bySemanticsLabel('SwimHQ'), findsOneWidget);
    expect(tester.getSize(find.byType(SwimHQAppIcon)), const Size(96, 96));
  });

  test('Logo shapes read correctly', () {
    for (final art in [
      markArtwork,
      stackedArtwork,
      horizontalArtwork,
      wordmarkArtwork,
    ]) {
      for (final path in art.paths) {
        final b = path.getBounds();
        expect(b.isEmpty, isFalse);
        // Every shape stays inside its artwork's box. (Bounds here
        // include curve handles, which can poke out a little.)
        final slack = art.height * 0.05;
        expect(b.left, greaterThanOrEqualTo(-slack));
        expect(b.top, greaterThanOrEqualTo(-slack));
        expect(b.right, lessThanOrEqualTo(art.width + slack));
        expect(b.bottom, lessThanOrEqualTo(art.height + slack));
      }
    }
  });

  test('Theme uses the brand colours and Inter', () {
    final theme = brandTheme();
    expect(theme.colorScheme.primary, BrandColors.action);
    expect(theme.colorScheme.onSurface, BrandColors.navy);
    expect(theme.scaffoldBackgroundColor, BrandColors.lightBackground);
    expect(theme.textTheme.bodyMedium?.fontFamily, 'Inter');
  });

  test('Text is easy to read in light and dark mode (WCAG AA, 4.5 to 1)', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
    }

    for (final p in [BrandPalette.light, BrandPalette.dark]) {
      for (final back in [p.background, p.surface, p.blueTint]) {
        for (final ink in [p.text, p.secondaryText, p.accent]) {
          expect(contrast(ink, back), greaterThanOrEqualTo(4.5));
        }
      }
      for (final ink in [p.hintText, p.success, p.warning, p.danger]) {
        expect(contrast(ink, p.surface), greaterThanOrEqualTo(4.5));
      }
    }
    for (final p in [BrandPalette.light, BrandPalette.dark]) {
      expect(contrast(p.fieldBorder, p.surface), greaterThanOrEqualTo(3));
    }
    // White words on buttons, also while pressed.
    for (final button in [BrandColors.action, BrandColors.blueDark]) {
      expect(contrast(BrandColors.white, button), greaterThanOrEqualTo(4.5));
    }
  });
}
