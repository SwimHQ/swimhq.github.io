import 'package:material_ui/material_ui.dart';

import 'brand_colors.dart';
import 'swimhq_artwork.dart';
import 'swimhq_artwork_types.dart';

/// The SwimHQ logo: the MI symbol (an M and I made of folded ribbons
/// over two waves) and the name "SwimHQ". Drawn from the same shapes as
/// the SVG files in `branding/logo/`, so it stays sharp at any size and
/// looks identical everywhere. Use these widgets instead of images.
///
/// * [SwimHQLogo.horizontal]: symbol beside the name (top bars).
/// * [SwimHQLogo.stacked]: symbol above the name (sign-in, loading).
/// * [SwimHQLogo.mark]: the symbol on its own (very small spaces).
/// * [SwimHQLogo.wordmark]: the name on its own.
/// * [SwimHQAppIcon]: the rounded navy app icon, with the full name.
///
/// Every one takes a [LogoTone]: for light backgrounds, dark
/// backgrounds, or one colour (monochrome).

/// Which colours the logo uses.
enum LogoTone {
  /// Picks [onLight] or [onDark] from the app's theme.
  auto,

  /// For white and light grey backgrounds: navy "Swim", cyan "HQ".
  onLight,

  /// For navy and other dark backgrounds: white "Swim", cyan "HQ".
  onDark,

  /// The whole logo in one colour (see [SwimHQLogo.monoColor]).
  monochrome,
}

/// The colour of each logo piece for a tone.
Color logoColor(LogoRole role, LogoTone tone, {Color mono = BrandColors.navy}) {
  if (tone == LogoTone.monochrome) return mono;
  final dark = tone == LogoTone.onDark;
  return switch (role) {
    LogoRole.ink => dark ? BrandColors.white : BrandColors.navy,
    LogoRole.down || LogoRole.wave2 => BrandColors.blue,
    LogoRole.up ||
    LogoRole.hq ||
    LogoRole.wave1 => dark ? BrandColors.cyan : BrandColors.cyanOnLight,
  };
}

class SwimHQLogo extends StatelessWidget {
  /// Symbol beside the name. [height] is the symbol's height.
  const SwimHQLogo.horizontal({
    super.key,
    this.height = 32,
    this.tone = LogoTone.auto,
    this.monoColor = BrandColors.navy,
  }) : artwork = horizontalArtwork;

  /// Symbol above the name: the main logo. [height] is the whole height.
  const SwimHQLogo.stacked({
    super.key,
    this.height = 120,
    this.tone = LogoTone.auto,
    this.monoColor = BrandColors.navy,
  }) : artwork = stackedArtwork;

  /// The MI symbol on its own.
  const SwimHQLogo.mark({
    super.key,
    this.height = 32,
    this.tone = LogoTone.auto,
    this.monoColor = BrandColors.navy,
  }) : artwork = markArtwork;

  /// The name "SwimHQ" on its own. [height] is about the capital height.
  const SwimHQLogo.wordmark({
    super.key,
    this.height = 24,
    this.tone = LogoTone.auto,
    this.monoColor = BrandColors.navy,
  }) : artwork = wordmarkArtwork;

  final LogoArtwork artwork;
  final double height;
  final LogoTone tone;

  /// The colour for [LogoTone.monochrome].
  final Color monoColor;

  @override
  Widget build(BuildContext context) {
    final resolved = tone == LogoTone.auto
        ? (Theme.of(context).brightness == Brightness.dark
              ? LogoTone.onDark
              : LogoTone.onLight)
        : tone;
    return Semantics(
      label: 'SwimHQ',
      image: true,
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        width: height * artwork.aspectRatio,
        child: CustomPaint(
          painter: SwimHQLogoPainter(
            artwork: artwork,
            colorOf: (role) => logoColor(role, resolved, mono: monoColor),
          ),
        ),
      ),
    );
  }
}

/// Paints a [LogoArtwork], scaled to fit and centred.
class SwimHQLogoPainter extends CustomPainter {
  const SwimHQLogoPainter({required this.artwork, required this.colorOf});

  final LogoArtwork artwork;
  final Color Function(LogoRole role) colorOf;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = (size.width / artwork.width) < (size.height / artwork.height)
        ? size.width / artwork.width
        : size.height / artwork.height;
    canvas
      ..save()
      ..translate(
        (size.width - artwork.width * scale) / 2,
        (size.height - artwork.height * scale) / 2,
      )
      ..scale(scale);
    final paint = Paint()..isAntiAlias = true;
    final paths = artwork.paths;
    for (var i = 0; i < paths.length; i++) {
      canvas.drawPath(paths[i], paint..color = colorOf(artwork.pieces[i].role));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SwimHQLogoPainter old) =>
      old.artwork != artwork ||
      LogoRole.values.any((r) => old.colorOf(r) != colorOf(r));
}

/// The app icon: a rounded navy tile with the MI symbol and the full
/// SwimHQ name. Matches `branding/logo/swimhq-app-icon.svg`.
class SwimHQAppIcon extends StatelessWidget {
  const SwimHQAppIcon({super.key, this.size = 64});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'SwimHQ',
      image: true,
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.225),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF11244A), BrandColors.navy],
          ),
        ),
        alignment: Alignment.center,
        child: SizedBox(
          width: size * 0.8,
          child: AspectRatio(
            aspectRatio: stackedArtwork.aspectRatio,
            child: CustomPaint(
              painter: SwimHQLogoPainter(
                artwork: stackedArtwork,
                colorOf: (role) => logoColor(role, LogoTone.onDark),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
