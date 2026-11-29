"""Makes every SwimHQ logo file from one drawing.

Run from the repo root:   python3 branding/make_logo.py
Needs:                    pip install fonttools

It writes
  * branding/logo/*.svg               the logo files (sharp at any size)
  * lib/brand/swimhq_artwork.dart     the same shapes for the app itself
Then run `node branding/make_icons.js` to redraw the PNG app icons.

The MI symbol is drawn by hand below (on the grid of the 1254 x 1254
reference picture, so it is easy to compare). The word "SwimHQ" is
Inter Display ExtraBold, turned into outlines, widened a little and
slanted, so it looks the same everywhere without needing the font.
Font file: InterDisplay-ExtraBold.ttf from https://github.com/rsms/inter
(SIL Open Font Licence), path given with --font.
"""

import argparse
import math
import os

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path
from fontTools.ttLib import TTFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# ---- The MI symbol, piece by piece. Each piece has a colour role. ----
# up:   the rising ribbons of the M (cyan)
# down: the falling ribbons of the M (electric blue), for the folded look
# ink:  the I bar (white on dark, navy on light)
# wave1 / wave2: the two water waves underneath
MARK = [
    ('up', 'M163 636L470 330C520 280 575 262 612 288L640 330L527 405'
           'L360 600C335 627 300 632 163 636Z'),
    ('down', 'M612 288C625 296 632 306 640 318L742 505L607 540L527 405'
             'C560 362 590 345 612 352Z'),
    ('up', 'M712 452L768 335C800 278 855 278 880 320L905 385L816 425'
           'C806 405 790 405 778 422L742 505Z'),
    ('down', 'M880 320L912 388L858 497L816 425C832 398 850 384 870 384Z'),
    ('ink', 'M1003 280L1106 280L986 512L860 497L960 305'
            'C970 290 985 281 1003 280Z'),
    ('wave1', 'M198 666C450 690 600 598 780 556C905 528 1010 558 1106 608'
              'C1000 580 900 574 795 598C600 642 420 712 198 666Z'),
    ('wave2', 'M626 696C750 610 950 568 1088 630C955 608 800 630 626 696Z'),
]

SLANT_DEG = 13      # how far the letters lean
WIDEN = 1.12        # letters made a little wider, for an athletic look
TRACKING = -0.01    # space between letters, as a share of the font size


def transformed(d, matrix):
    """Path d moved/scaled by an affine matrix (a, b, c, d, e, f)."""
    pen = SVGPathPen(None, ntos=lambda v: ('%.1f' % v).rstrip('0').rstrip('.'))
    parse_path(d, TransformPen(pen, matrix))
    return pen.getCommands()


def bounds(paths):
    pen = BoundsPen(None)
    for _, d in paths:
        parse_path(d, pen)
    return pen.bounds


def wordmark(font_path):
    """'Swim' and 'HQ' outlines, with cap height 100 and baseline at y=0
    (y grows downwards, as in SVG)."""
    font = TTFont(font_path)
    glyphs = font.getGlyphSet()
    cmap = font.getBestCmap()
    cap = font['OS/2'].sCapHeight
    s = 100 / cap
    k = math.tan(math.radians(SLANT_DEG))
    x = 0.0
    out = []
    for ch in 'SwimHQ':
        name = cmap[ord(ch)]
        pen = SVGPathPen(glyphs, ntos=lambda v: '%.2f' % v)
        # Widen, slant (x grows with height), flip y, move along.
        m = (s * WIDEN, 0, s * k, -s, x, 0)
        glyphs[name].draw(TransformPen(pen, m))
        role = 'hq' if ch in 'HQ' else 'ink'
        out.append((role, pen.getCommands()))
        x += glyphs[name].width * s * WIDEN + TRACKING * font['head'].unitsPerEm * s
    return out


def place(paths, scale, dx, dy):
    return [(r, transformed(d, (scale, 0, 0, scale, dx, dy))) for r, d in paths]


def layouts(font_path):
    """The arrangements, each moved so its top-left corner is (0, 0)."""
    word = wordmark(font_path)
    mx0, my0, mx1, my1 = bounds(MARK)
    wx0, wy0, wx1, wy1 = bounds(word)
    mark_w, mark_h = mx1 - mx0, my1 - my0
    word_w, word_h = wx1 - wx0, wy1 - wy0
    pad = 0  # tight boxes; screens add their own space

    out = {}
    # The symbol on its own.
    out['mark'] = (place(MARK, 1, -mx0, -my0), mark_w, mark_h)

    # Stacked: symbol above the name, the name a little wider than the
    # symbol (as in the reference picture).
    ws = mark_w * 1.06 / word_w
    gap = mark_h * 0.09
    total_w = max(mark_w, word_w * ws)
    stacked = place(MARK, 1, -mx0 + (total_w - mark_w) / 2, -my0)
    stacked += place(word, ws, -wx0 * ws + (total_w - word_w * ws) / 2,
                     mark_h + gap - wy0 * ws)
    out['stacked'] = (stacked, total_w, mark_h + gap + word_h * ws)

    # Horizontal: symbol beside the name; letters about 40% of its height.
    ws = mark_h * 0.42 / 100
    gap = mark_h * 0.14
    h = mark_h
    word_top = (h - 100 * ws) / 2
    horiz = place(MARK, 1, -mx0, -my0)
    horiz += place(word, ws, mark_w + gap - wx0 * ws, word_top + 100 * ws)
    out['horizontal'] = (horiz, mark_w + gap + word_w * ws,
                         max(h, word_top + wy1 * ws + 100 * ws))
    # The name on its own.
    out['wordmark'] = (place(word, 1, -wx0, -wy0), word_w, word_h)
    return out


# ---- Colours (keep in step with lib/brand/brand_colors.dart) ----
NAVY, BLUE, CYAN, WHITE = '#0B1220', '#007BFF', '#00E5FF', '#FFFFFF'
CYAN_ON_LIGHT = '#00B4E6'
PALETTES = {
    'on-dark': {'up': CYAN, 'down': BLUE, 'ink': WHITE, 'hq': CYAN,
                'wave1': CYAN, 'wave2': BLUE},
    'on-light': {'up': CYAN_ON_LIGHT, 'down': BLUE, 'ink': NAVY,
                 'hq': CYAN_ON_LIGHT, 'wave1': CYAN_ON_LIGHT, 'wave2': BLUE},
    'mono-navy': {r: NAVY for r in ('up', 'down', 'ink', 'hq', 'wave1', 'wave2')},
    'mono-white': {r: WHITE for r in ('up', 'down', 'ink', 'hq', 'wave1', 'wave2')},
}


def fmt(v):
    return ('%.1f' % v).rstrip('0').rstrip('.')


def svg(paths, w, h, palette, background=None, pad=0):
    vb = f'{fmt(-pad)} {fmt(-pad)} {fmt(w + 2 * pad)} {fmt(h + 2 * pad)}'
    body = ''
    if background:
        body += background
    body += ''.join(f'<path fill="{palette[r]}" d="{d}"/>' for r, d in paths)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}" '
            f'width="{fmt(w + 2 * pad)}" height="{fmt(h + 2 * pad)}" '
            f'role="img" aria-label="SwimHQ"><title>SwimHQ</title>{body}</svg>\n')


def app_icon(stacked, w, h, rounded=True, size=1024, inner=0.8):
    """Navy tile with the symbol and the full SwimHQ name. [inner] is
    the logo's width as a share of the tile. Phones that crop icons to a
    circle (maskable, iOS) get the square tile with a smaller logo."""
    inner = size * inner
    s = inner / w
    dx, dy = (size - w * s) / 2, (size - h * s) / 2 + size * 0.01
    paths = place(stacked, s, dx, dy)
    r = size * 0.225 if rounded else 0
    bg = (f'<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1">'
          f'<stop offset="0" stop-color="#11244A"/>'
          f'<stop offset="1" stop-color="{NAVY}"/></linearGradient></defs>'
          f'<rect width="{size}" height="{size}" rx="{fmt(r)}" fill="url(#g)"/>')
    return svg(paths, size, size, PALETTES['on-dark'], background=bg)


def favicon(mark, w, h, size=64):
    s = size * 0.84 / w
    paths = place(mark, s, (size - w * s) / 2, (size - h * s) / 2)
    bg = f'<rect width="{size}" height="{size}" rx="14" fill="{NAVY}"/>'
    return svg(paths, size, size, PALETTES['on-dark'], background=bg)


def dart(lay):
    lines = [
        '// GENERATED by branding/make_logo.py. Do not edit by hand:',
        '// change the drawing there and run it again.',
        '',
        "import 'swimhq_artwork_types.dart';",
        '',
    ]
    for name, (paths, w, h) in lay.items():
        const = {'mark': 'markArtwork', 'stacked': 'stackedArtwork',
                 'horizontal': 'horizontalArtwork',
                 'wordmark': 'wordmarkArtwork'}[name]
        lines.append(f'const {const} = LogoArtwork(')
        lines.append(f'  width: {fmt(w)},')
        lines.append(f'  height: {fmt(h)},')
        lines.append('  pieces: [')
        for r, d in paths:
            lines.append(f"    LogoPiece(LogoRole.{r}, '{d}'),")
        lines.append('  ],')
        lines.append(');')
        lines.append('')
    return '\n'.join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--font', required=True,
                    help='path to InterDisplay-ExtraBold.ttf')
    font = ap.parse_args().font
    lay = layouts(font)
    out = os.path.join(ROOT, 'branding', 'logo')
    os.makedirs(out, exist_ok=True)
    for name, (paths, w, h) in lay.items():
        for pal in PALETTES:
            with open(os.path.join(out, f'swimhq-{name}-{pal}.svg'), 'w') as f:
                f.write(svg(paths, w, h, PALETTES[pal]))
    stacked, w, h = lay['stacked']
    with open(os.path.join(out, 'swimhq-app-icon.svg'), 'w') as f:
        f.write(app_icon(stacked, w, h, rounded=True))
    with open(os.path.join(out, 'swimhq-app-icon-square.svg'), 'w') as f:
        f.write(app_icon(stacked, w, h, rounded=False, inner=0.66))
    with open(os.path.join(out, 'swimhq-app-icon-maskable.svg'), 'w') as f:
        f.write(app_icon(stacked, w, h, rounded=False, inner=0.6))
    # Browser tab icon: at 16-32 pixels the name can't be read, so the
    # tab shows the symbol on the navy tile (the tab title says SwimHQ).
    mark, mw, mh = lay['mark']
    with open(os.path.join(out, 'swimhq-favicon.svg'), 'w') as f:
        f.write(favicon(mark, mw, mh))
    with open(os.path.join(ROOT, 'lib', 'brand', 'swimhq_artwork.dart'), 'w') as f:
        f.write(dart(lay))


if __name__ == '__main__':
    main()
