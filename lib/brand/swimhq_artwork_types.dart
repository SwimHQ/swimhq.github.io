import 'package:material_ui/material_ui.dart';

/// What each piece of the logo is, so the right colour can go on it.
enum LogoRole {
  /// The rising ribbons of the M (cyan).
  up,

  /// The falling ribbons of the M (electric blue), for the folded look.
  down,

  /// The I bar and the word "Swim" (white on dark, navy on light).
  ink,

  /// "HQ" (cyan).
  hq,

  /// The big water wave (cyan).
  wave1,

  /// The small water wave (electric blue).
  wave2,
}

/// One filled shape of the logo, as SVG path data.
class LogoPiece {
  const LogoPiece(this.role, this.d);

  final LogoRole role;
  final String d;
}

/// A whole logo arrangement (symbol, name, or both), on its own grid of
/// [width] x [height]. The shapes come from `swimhq_artwork.dart`.
class LogoArtwork {
  const LogoArtwork({
    required this.width,
    required this.height,
    required this.pieces,
  });

  final double width;
  final double height;
  final List<LogoPiece> pieces;

  double get aspectRatio => width / height;

  static final _cache = Expando<List<Path>>();

  /// The shapes as Flutter paths, worked out once and then reused.
  List<Path> get paths =>
      _cache[this] ??= [for (final p in pieces) parseSvgPath(p.d)];
}

final _token = RegExp(r'[MLHVCQZmlhvcqz]|-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?');

/// Reads the small part of SVG path data the logo files use: absolute
/// M, L, H, V, C, Q and Z, where a letter may be left out when it
/// repeats (as `branding/make_logo.py` writes them).
Path parseSvgPath(String d) {
  final path = Path();
  final tokens = _token.allMatches(d).map((m) => m[0]!).toList();
  var i = 0;
  var cmd = 'M';
  var x = 0.0, y = 0.0;
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    final t = tokens[i];
    if (RegExp(r'^[A-Za-z]$').hasMatch(t)) {
      cmd = t.toUpperCase();
      i++;
      if (cmd == 'Z') {
        path.close();
        continue;
      }
    }
    switch (cmd) {
      case 'M':
        x = n();
        y = n();
        path.moveTo(x, y);
        cmd = 'L'; // Numbers after a move are lines.
      case 'L':
        x = n();
        y = n();
        path.lineTo(x, y);
      case 'H':
        x = n();
        path.lineTo(x, y);
      case 'V':
        y = n();
        path.lineTo(x, y);
      case 'C':
        final x1 = n(), y1 = n(), x2 = n(), y2 = n();
        x = n();
        y = n();
        path.cubicTo(x1, y1, x2, y2, x, y);
      case 'Q':
        final x1 = n(), y1 = n();
        x = n();
        y = n();
        path.quadraticBezierTo(x1, y1, x, y);
      default:
        i++; // Unknown: skip it rather than loop forever.
    }
  }
  return path;
}
