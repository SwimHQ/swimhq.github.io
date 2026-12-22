import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swimbase/app.dart';
import 'package:swimbase/brand/brand_colors.dart';
import 'package:swimbase/settings/app_settings.dart';
import 'package:swimbase/settings/settings_button.dart';

/// How well [a] reads on [b]; 4.5 or more is easy to read.
double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppSettings.darkMode.value = false;
  });

  testWidgets('The Settings button switches dark mode on and remembers it', (
    tester,
  ) async {
    await tester.pumpWidget(
      ValueListenableBuilder<bool>(
        valueListenable: AppSettings.darkMode,
        builder: (_, dark, _) => MaterialApp(
          theme: brandTheme(),
          darkTheme: brandTheme(Brightness.dark),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          home: Scaffold(appBar: AppBar(actions: const [TopBarEnd()])),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsOneWidget);

    await tester.tap(find.text('Dark mode'));
    await tester.pumpAndSettle();
    final context = tester.element(find.text('Dark mode'));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(BrandPalette.of(context), BrandPalette.dark);

    // As if the app was closed and opened again.
    AppSettings.darkMode.value = false;
    await AppSettings.load();
    expect(AppSettings.darkMode.value, isTrue);
  });

  testWidgets('The app follows the saved choice', (tester) async {
    AppSettings.darkMode.value = true;
    await tester.pumpWidget(const SwimHQApp(configured: false));
    final context = tester.element(find.byType(Scaffold));
    expect(Theme.of(context).scaffoldBackgroundColor, BrandColors.navy);
  });

  test('Dark mode text and status colours are easy to read', () {
    const p = BrandPalette.dark;
    for (final back in [p.background, p.surface, p.surfaceMuted]) {
      for (final front in [
        p.text,
        p.secondaryText,
        p.accent,
        p.success,
        p.warning,
        p.danger,
      ]) {
        expect(_contrast(front, back), greaterThanOrEqualTo(4.5));
      }
    }
    expect(_contrast(p.accent, p.blueTint), greaterThanOrEqualTo(4.5));
    expect(_contrast(p.text, p.floating), greaterThanOrEqualTo(4.5));
  });
}
