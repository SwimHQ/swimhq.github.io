# SwimHQ brand

`reference/swimhq-logo-reference.jpg` is the approved logo picture. Everything
else is redrawn from it as clean vector shapes.

## Logo files (`logo/`)

| File | Use |
| --- | --- |
| `swimhq-stacked-*.svg` | Main logo: MI symbol above "SwimHQ" |
| `swimhq-horizontal-*.svg` | Symbol beside the name (headers, wide spaces) |
| `swimhq-mark-*.svg` | MI symbol on its own (tiny spaces only) |
| `swimhq-wordmark-*.svg` | The name on its own |
| `swimhq-app-icon.svg` | Rounded navy app icon with symbol and full name |
| `swimhq-app-icon-square.svg`, `-maskable.svg` | Same, for phones that round icons themselves |
| `swimhq-favicon.svg` | Browser tab icon (symbol on navy) |

Colour versions: `on-light` (white backgrounds), `on-dark` (navy
backgrounds), `mono-navy` and `mono-white` (one colour).

In the app, use the widgets in `lib/brand/swimhq_logo.dart`
(`SwimHQLogo.stacked`, `.horizontal`, `.mark`, `.wordmark`, `SwimHQAppIcon`),
never an image of the logo.

## Changing the logo

1. Edit the shapes in `make_logo.py`.
2. `python3 branding/make_logo.py --font InterDisplay-ExtraBold.ttf`
   (font from https://github.com/rsms/inter, needs `pip install fonttools`).
   This rewrites `logo/*.svg` and `lib/brand/swimhq_artwork.dart`.
3. `node branding/make_icons.js` redraws every PNG icon (web, Android, iOS).

## Colours and styles

All colours are in `lib/brand/brand_colors.dart`; spacing, corner
rounding, shadows and text sizes in `lib/brand/brand_tokens.dart`; the
theme that applies them to every button, card, field and tab in
`lib/brand/brand_theme.dart`.

- Midnight navy `#0B1220`: text, headings, dark surfaces
- Electric blue `#007BFF`: buttons, links, selected items
- Cyan `#00E5FF`: logo "HQ" and small accents only (`#00B4E6` for the
  logo on white)
- White and light greys: backgrounds, cards, lines

Typeface: Inter (bundled in `assets/fonts/`), with same-width numbers so
times line up.
