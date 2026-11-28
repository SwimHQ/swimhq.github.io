import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'brand_colors.dart';

/// The SwimHQ logo, drawn in code so it stays sharp at any size and needs
/// no image files. The same shape is saved as SVG files in `branding/`.
///
/// * [SwimHQMark]: the icon on its own (an "S" made of two waves).
/// * [SwimHQLogo]: the icon followed by the word "SwimHQ".
///
/// Both pick light or dark colours to suit what they sit on. They follow
/// the app's light or dark theme; pass `onDark` to choose yourself.

/// The icon on its own: an abstract "S" made of two flowing wave shapes,
/// the top one cyan and the bottom one navy (white on dark backgrounds).
class SwimHQMark extends StatelessWidget {
  const SwimHQMark({
    super.key,
    this.size = 32,
    this.onDark,
    this.semanticLabel,
  });

  /// Width and height in logical pixels.
  final double size;

  /// True on a dark background, false on a light one. Left out, it
  /// follows the theme.
  final bool? onDark;

  /// What screen readers say. Left out, they say "SwimHQ".
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final dark = onDark ?? Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: semanticLabel ?? 'SwimHQ',
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: SwimHQMarkPainter(
            top: BrandColors.cyan,
            bottom: dark ? BrandColors.white : BrandColors.navy,
          ),
        ),
      ),
    );
  }
}

/// Paints the two wave shapes. Kept public so the same drawing can be
/// reused, for example inside a coloured badge.
class SwimHQMarkPainter extends CustomPainter {
  const SwimHQMarkPainter({required this.top, required this.bottom});

  final Color top;
  final Color bottom;

  /// One wave, on a 100 x 100 grid. The second wave is this one turned
  /// half a circle around the centre. Keep in step with `branding/*.svg`.
  static Path wave() => Path()
    ..moveTo(82, 22)
    ..cubicTo(72, 9, 55, 4, 40, 7)
    ..cubicTo(21, 11, 10, 27, 17, 41)
    ..cubicTo(23, 51, 42, 50, 66, 46.5)
    ..cubicTo(49, 44, 36, 42, 32, 35)
    ..cubicTo(27, 26, 36, 19, 49, 18)
    ..cubicTo(61, 17, 73, 19, 82, 22)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    // The two waves fill about x 15..85 and y 4..96 of the grid.
    final scale = math.min(size.width, size.height) / 100;
    canvas
      ..save()
      ..translate(
        (size.width - 100 * scale) / 2,
        (size.height - 100 * scale) / 2,
      )
      ..scale(scale);
    final shape = wave();
    final paint = Paint()..isAntiAlias = true;
    canvas.drawPath(shape, paint..color = top);
    canvas
      ..translate(100, 100)
      ..rotate(math.pi)
      ..drawPath(shape, paint..color = bottom)
      ..restore();
  }

  @override
  bool shouldRepaint(SwimHQMarkPainter old) =>
      old.top != top || old.bottom != bottom;
}

/// The full logo: the icon followed by the word "SwimHQ", with "HQ" in
/// cyan. [height] sets the overall size; the text scales with it.
class SwimHQLogo extends StatelessWidget {
  const SwimHQLogo({super.key, this.height = 32, this.onDark});

  final double height;

  /// True on a dark background, false on a light one. Left out, it
  /// follows the theme.
  final bool? onDark;

  @override
  Widget build(BuildContext context) {
    final dark = onDark ?? Theme.of(context).brightness == Brightness.dark;
    // Roboto (the app's own font) in ExtraBold, slightly tight. The font
    // file holds only the letters of "SwimHQ".
    final style = TextStyle(
      fontFamily: 'SwimHQWordmark',
      fontSize: height * 0.72,
      height: 1,
      fontWeight: FontWeight.w800,
      letterSpacing: -height * 0.02,
      color: dark ? BrandColors.white : BrandColors.navy,
    );
    return Semantics(
      label: 'SwimHQ',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwimHQMark(size: height, onDark: dark),
          SizedBox(width: height * 0.25),
          Text.rich(
            TextSpan(
              text: 'Swim',
              children: const [
                TextSpan(
                  text: 'HQ',
                  style: TextStyle(color: BrandColors.cyan),
                ),
              ],
            ),
            style: style,
            maxLines: 1,
            softWrap: false,
            textScaler: TextScaler.noScaling,
          ),
        ],
      ),
    );
  }
}
