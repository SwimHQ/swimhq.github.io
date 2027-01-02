import 'package:material_ui/material_ui.dart';

/// Every colour SwimHQ uses, in one place.
///
/// The idea: the logo is the bright, expressive part of the brand. The
/// app itself is mostly white, light grey and navy, with electric blue
/// for things you can tap or that are selected, and cyan only as a small
/// accent. Screens take their colours from the theme (see
/// `brand_theme.dart`), which is built from these.
abstract final class BrandColors {
  // ---- The four official brand colours ----

  /// Midnight navy: main text, headings and dark surfaces.
  static const navy = Color(0xFF0B1220);

  /// Electric blue: the logo and other shapes. White text on it, or blue
  /// text on white, is too pale to pass the accessibility rules: use
  /// [action] for anything with words.
  static const blue = Color(0xFF007BFF);

  /// Electric cyan: "HQ" in the logo and small highlights. Use sparingly,
  /// and never for text on white (it is too light to read there).
  static const cyan = Color(0xFF00E5FF);

  static const white = Color(0xFFFFFFFF);

  /// The cyan of the logo, a shade deeper, for the logo on white (pure
  /// cyan is too pale to see well there).
  static const cyanOnLight = Color(0xFF00B4E6);

  // ---- Tints made from the brand colours ----

  /// Electric blue, a shade deeper: buttons, links, selected tabs and other
  /// things you can tap. At least 4.5 to 1 against white, the light page
  /// and [blueTint], as WCAG 2.2 AA asks for text.
  static const action = Color(0xFF0064D1);

  /// Deeper again, for buttons while pressed or hovered.
  static const blueDark = Color(0xFF004FA8);

  /// A very light blue wash behind selected items (tabs, chips).
  static const blueTint = Color(0xFFE6F1FF);

  /// Navy lifted a little, for cards and panels on a navy background.
  static const navyRaised = Color(0xFF16213A);

  // ---- Neutrals: backgrounds, lines and text ----

  /// The light grey behind every screen.
  static const lightBackground = Color(0xFFF5F7FA);

  /// Cards, dialogs, sheets and the top bar.
  static const surface = white;

  /// A slightly darker grey for table headers and inner panels.
  static const surfaceMuted = Color(0xFFEEF2F6);

  /// Card edges, dividers and table lines.
  static const border = Color(0xFFE2E8F0);

  /// The edge of outlined buttons and chips, a touch darker.
  static const borderStrong = Color(0xFFCBD5E1);

  /// The edge of text fields, tick boxes and switches: 3 to 1 against white,
  /// as WCAG asks for things you fill in.
  static const fieldBorder = Color(0xFF7C8AA0);

  /// Headings and body text.
  static const text = navy;

  /// Less important text: hints, dates, captions. Still easy to read.
  static const secondaryText = Color(0xFF526075);

  /// Example text inside an empty field.
  static const hintText = Color(0xFF647389);

  /// Disabled text and icons.
  static const disabledText = Color(0xFF94A3B8);

  // ---- Status colours (only where they mean something) ----

  static const success = Color(0xFF15803D);
  static const warning = Color(0xFFB45309);
  static const danger = Color(0xFFDC2626);

  /// A very light red wash behind something that needs attention, and a
  /// deeper red for words and numbers on it (or on light grey).
  static const dangerTint = Color(0xFFFDECEC);
  static const dangerText = Color(0xFFB91C1C);

  // ---- Medals: 1st, 2nd and 3rd in every ranking ----

  static const gold = Color(0xFFF2BE22);
  static const silver = Color(0xFFC0C7D0);
  static const bronze = Color(0xFFCD7F32);

  /// A swimmer's time standard, and the seconds to drop for the next one.
  /// Miguel chose these, the same in light and dark mode (Jan 2027), so
  /// each is a middle shade that shows on white, navy and the blue row.
  static const timeStandard = Color(0xFF0C9A40);
  static const timeToDrop = Color(0xFFF34343);

  /// The medal colour of a [place], or null from 4th on.
  static Color? medal(int place) => switch (place) {
    1 => gold,
    2 => silver,
    3 => bronze,
    _ => null,
  };
}

/// The colours that change between light and dark mode.
///
/// In a screen, use `BrandPalette.of(context)` for these instead of
/// [BrandColors], so they stay readable in both.
class BrandPalette {
  const BrandPalette._({
    required this.background,
    required this.surface,
    required this.surfaceMuted,
    required this.floating,
    required this.border,
    required this.borderStrong,
    required this.fieldBorder,
    required this.text,
    required this.secondaryText,
    required this.hintText,
    required this.disabledText,
    required this.accent,
    required this.blueTint,
    required this.success,
    required this.warning,
    required this.danger,
    required this.dangerTint,
    required this.dangerText,
    required this.panel,
  });

  /// The usual look: light grey pages, white cards, navy text.
  static const light = BrandPalette._(
    background: BrandColors.lightBackground,
    surface: BrandColors.surface,
    surfaceMuted: BrandColors.surfaceMuted,
    floating: BrandColors.navy,
    border: BrandColors.border,
    borderStrong: BrandColors.borderStrong,
    fieldBorder: BrandColors.fieldBorder,
    text: BrandColors.text,
    secondaryText: BrandColors.secondaryText,
    hintText: BrandColors.hintText,
    disabledText: BrandColors.disabledText,
    accent: BrandColors.action,
    blueTint: BrandColors.blueTint,
    success: BrandColors.success,
    warning: BrandColors.warning,
    danger: BrandColors.danger,
    dangerTint: BrandColors.dangerTint,
    dangerText: BrandColors.dangerText,
    panel: BrandColors.lightBackground,
  );

  /// Dark mode: midnight navy pages, raised navy cards, white text.
  static const dark = BrandPalette._(
    background: BrandColors.navy,
    surface: BrandColors.navyRaised,
    surfaceMuted: Color(0xFF1E2B49),
    floating: Color(0xFF2A3A5F),
    border: Color(0xFF283756),
    borderStrong: Color(0xFF42547A),
    fieldBorder: Color(0xFF7485A6),
    text: Color(0xFFF1F5FB),
    secondaryText: Color(0xFFA9B7CE),
    hintText: Color(0xFF8494B2),
    disabledText: Color(0xFF6B7B98),
    accent: Color(0xFF5CADFF),
    blueTint: Color(0xFF12366B),
    success: Color(0xFF4ADE80),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFFF8080),
    dangerTint: Color(0xFF43243A),
    dangerText: Color(0xFFFF8080),
    panel: Color(0xFF1E2B49),
  );

  static BrandPalette forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// The palette for the mode the app is in now.
  static BrandPalette of(BuildContext context) =>
      forBrightness(Theme.of(context).brightness);

  /// The page behind everything.
  final Color background;

  /// Cards, dialogs, sheets and the top bar.
  final Color surface;

  /// Table headers and inner panels.
  final Color surfaceMuted;

  /// Messages and hints that float over the page.
  final Color floating;

  final Color border;
  final Color borderStrong;
  final Color fieldBorder;
  final Color text;
  final Color secondaryText;
  final Color hintText;
  final Color disabledText;

  /// Links, selected tabs and icons: [BrandColors.action], much lighter
  /// in dark mode so it is easy to read on navy.
  final Color accent;

  /// The wash behind selected items.
  final Color blueTint;

  final Color success;
  final Color warning;
  final Color danger;

  /// The wash behind something that needs attention.
  final Color dangerTint;

  /// Red words and numbers on [dangerTint] or [panel].
  final Color dangerText;

  /// A quiet box inside a card, e.g. around one number.
  final Color panel;
}
