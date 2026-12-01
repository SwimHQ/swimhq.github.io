import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swimbase/school_colour.dart';

void main() {
  test('reads #RRGGBB colours only', () {
    expect(parseHexColour('#0B7A3E'), const Color(0xFF0B7A3E));
    expect(parseHexColour('green'), isNull);
    expect(parseHexColour(null), isNull);
    for (final hex in schoolColours.keys) {
      expect(parseHexColour(hex), isNotNull, reason: hex);
    }
  });

  test('no colour keeps the app theme', () {
    final base = ThemeData.light();
    expect(identical(schoolTheme(base, null), base), isTrue);
    expect(
      schoolTheme(base, const Color(0xFFC62828)).colorScheme.brightness,
      Brightness.light,
    );
  });
}
