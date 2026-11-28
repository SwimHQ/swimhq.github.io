import 'package:material_ui/material_ui.dart';

/// The SwimHQ brand colours. Use these for the logo and for the few
/// places that carry the brand (buttons, links, the app's background).
/// Everything else keeps taking its colours from the app's theme.
abstract final class BrandColors {
  /// Deep navy: the main brand colour.
  static const navy = Color(0xFF071B35);

  /// Electric cyan: the accent, used for "HQ" and highlights.
  static const cyan = Color(0xFF00B8D9);

  static const white = Color(0xFFFFFFFF);

  /// The very light blue behind every screen.
  static const lightBackground = Color(0xFFF5FAFF);

  /// Grey-blue for less important text.
  static const secondaryText = Color(0xFF64748B);
}
