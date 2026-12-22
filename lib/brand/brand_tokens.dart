import 'package:material_ui/material_ui.dart';

import 'brand_colors.dart';

/// Sizes SwimHQ uses again and again, so every screen lines up the same
/// way. Colours live in [BrandColors]; the theme in `brand_theme.dart`
/// puts all of these to work.

/// Space between things, on a 4-pixel grid.
abstract final class BrandSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// How wide pages get on a computer screen.
abstract final class BrandLayout {
  /// Lists, profiles and forms stop growing at this width and sit in the
  /// middle of the screen, so lines stay easy to read on a big monitor.
  /// Wide tables (Hall of Fame, race pace, the dashboard) can use more.
  static const double pageMaxWidth = 960;
}

/// How round corners are.
abstract final class BrandRadius {
  /// Chips and small tags.
  static const double sm = 8;

  /// Buttons, inputs and menus.
  static const double md = 10;

  /// Cards and list panels.
  static const double lg = 14;

  /// Dialogs and bottom sheets.
  static const double xl = 20;
}

/// Soft shadows. Most surfaces use a thin border instead; shadows are
/// kept for things that float (menus, dialogs, the app icon).
abstract final class BrandShadows {
  static const card = [
    BoxShadow(color: Color(0x0A0B1220), blurRadius: 2, offset: Offset(0, 1)),
  ];

  static const floating = [
    BoxShadow(color: Color(0x1F0B1220), blurRadius: 24, offset: Offset(0, 8)),
  ];
}

/// The app's typeface and text sizes.
///
/// Inter: a clean, modern sans-serif made for screens. Its numbers all
/// have the same width ("tabular figures"), so times like 1:02.45 and
/// 59.87 line up neatly in lists and tables.
abstract final class BrandType {
  static const fontFamily = 'Inter';

  /// Makes every digit the same width, so columns of times line up.
  static const tabularFigures = [FontFeature.tabularFigures()];

  /// The full scale. Sizes are in logical pixels; weights avoid anything
  /// thinner than Regular.
  static TextTheme textTheme([BrandPalette palette = BrandPalette.light]) {
    TextStyle s(
      double size,
      FontWeight weight,
      double lineHeight, {
      double spacing = 0,
      Color? color,
    }) => TextStyle(
      fontFamily: fontFamily,
      fontSize: size,
      fontWeight: weight,
      height: lineHeight / size,
      letterSpacing: spacing,
      color: color ?? palette.text,
      fontFeatures: tabularFigures,
    );

    return TextTheme(
      // Big numbers (e.g. a dashboard total).
      displayLarge: s(48, FontWeight.w700, 56, spacing: -1),
      displayMedium: s(40, FontWeight.w700, 48, spacing: -0.8),
      displaySmall: s(32, FontWeight.w700, 40, spacing: -0.6),
      // Page titles.
      headlineLarge: s(28, FontWeight.w700, 36, spacing: -0.4),
      headlineMedium: s(24, FontWeight.w700, 32, spacing: -0.3),
      headlineSmall: s(22, FontWeight.w600, 28, spacing: -0.2),
      // Section headings and card titles.
      titleLarge: s(19, FontWeight.w600, 26, spacing: -0.1),
      titleMedium: s(16, FontWeight.w600, 24),
      titleSmall: s(14, FontWeight.w600, 20),
      // Regular reading text.
      bodyLarge: s(16, FontWeight.w400, 24),
      bodyMedium: s(14, FontWeight.w400, 21),
      bodySmall: s(12.5, FontWeight.w400, 18, color: palette.secondaryText),
      // Buttons, tabs, field labels, small captions.
      labelLarge: s(14, FontWeight.w600, 20, spacing: 0.1),
      labelMedium: s(12.5, FontWeight.w500, 16, spacing: 0.2),
      labelSmall: s(11.5, FontWeight.w500, 16, spacing: 0.3),
    );
  }
}
