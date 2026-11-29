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

  /// Electric blue: buttons, links, selected tabs and other things you
  /// can tap.
  static const blue = Color(0xFF007BFF);

  /// Electric cyan: "HQ" in the logo and small highlights. Use sparingly,
  /// and never for text on white (it is too light to read there).
  static const cyan = Color(0xFF00E5FF);

  static const white = Color(0xFFFFFFFF);

  /// The cyan of the logo, a shade deeper, for the logo on white (pure
  /// cyan is too pale to see well there).
  static const cyanOnLight = Color(0xFF00B4E6);

  // ---- Tints made from the brand colours ----

  /// A slightly deeper blue for buttons while pressed or hovered.
  static const blueDark = Color(0xFF0062CC);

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

  /// Input field edges (a touch darker, so empty fields are easy to see).
  static const borderStrong = Color(0xFFCBD5E1);

  /// Headings and body text.
  static const text = navy;

  /// Less important text: hints, dates, captions. Still easy to read.
  static const secondaryText = Color(0xFF526075);

  /// Disabled text and icons.
  static const disabledText = Color(0xFF94A3B8);

  // ---- Status colours (only where they mean something) ----

  static const success = Color(0xFF15803D);
  static const warning = Color(0xFFB45309);
  static const danger = Color(0xFFDC2626);
}
