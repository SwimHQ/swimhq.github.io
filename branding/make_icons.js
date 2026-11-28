// Makes the SwimHQ SVG logo files and every app icon PNG (website,
// Android, iOS) from one drawing. Run from the repo root:
//   node branding/make_icons.js
// Needs Node and Playwright (it uses a headless browser to draw PNGs).
// Afterwards, remove transparency from the iOS icons (Apple refuses it):
//   python3 -c "from PIL import Image;import glob;[Image.open(f).convert('RGB').save(f) for f in glob.glob('ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png')]"
// The wave shape must match SwimHQMarkPainter.wave in
// lib/brand/swimhq_logo.dart.
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const NAVY = '#071B35';
const CYAN = '#00B8D9';
const WHITE = '#FFFFFF';
const WAVE =
  'M82 22C72 9 55 4 40 7C21 11 10 27 17 41C23 51 42 50 66 46.5' +
  'C49 44 36 42 32 35C27 26 36 19 49 18C61 17 73 19 82 22Z';

// The two waves on a 100 x 100 grid, shrunk by [scale] around the centre.
const waves = (bottom, scale = 1) =>
  `<g transform="translate(50 50) scale(${scale}) translate(-50 -50)">` +
  `<path d="${WAVE}" fill="${CYAN}"/>` +
  `<path d="${WAVE}" fill="${bottom}" transform="rotate(180 50 50)"/></g>`;

const svg = (w, h, body) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" ` +
  `viewBox="0 0 ${w} ${h}">${body}</svg>\n`;

// App icon: navy tile with the mark. [radius] 0 gives a full square
// (iOS and maskable icons, which the phone rounds itself).
const icon = (radius, scale) =>
  svg(100, 100, `<rect width="100" height="100" rx="${radius}" fill="${NAVY}"/>` +
    waves(WHITE, scale));

// "SwimHQ" as outlines (Roboto ExtraBold, 72 px), so the SVG looks the
// same everywhere without needing the font. Made with fontTools from
// assets/fonts/SwimHQWordmark.ttf.
const GLYPHS = JSON.parse(
  fs.readFileSync(path.join(__dirname, 'wordmark_glyphs.json')));
const letters = (fill, chars) =>
  chars.split('').map((c) => `<path d="${GLYPHS[c]}" fill="${fill}"/>`).join('');

// Same layout as SwimHQLogo: mark, a gap of a quarter of its height, then
// the word with its capitals centred on the mark.
const wordmark = (word) =>
  svg(400, 100,
    waves(word === WHITE ? WHITE : NAVY) +
    `<g transform="translate(125 75.6)">` +
    letters(word, 'Swim') + letters(CYAN, 'HQ') + `</g>`);

const files = {
  'branding/swimhq-mark.svg': svg(100, 100, waves(NAVY)),
  'branding/swimhq-mark-on-dark.svg': svg(100, 100, waves(WHITE)),
  'branding/swimhq-logo.svg': wordmark(NAVY),
  'branding/swimhq-logo-on-dark.svg': wordmark(WHITE),
  'branding/swimhq-app-icon.svg': icon(22, 0.66),
  'web/favicon.svg': icon(22, 0.72),
};

const rounded = icon(22, 0.66);
const square = icon(0, 0.62);
const maskable = icon(0, 0.5); // keeps the mark inside the safe circle
const pngs = [
  ['web/favicon.png', icon(22, 0.72), 32],
  ['web/icons/Icon-192.png', rounded, 192],
  ['web/icons/Icon-512.png', rounded, 512],
  ['web/icons/Icon-maskable-192.png', maskable, 192],
  ['web/icons/Icon-maskable-512.png', maskable, 512],
  ...[['mdpi', 48], ['hdpi', 72], ['xhdpi', 96], ['xxhdpi', 144], ['xxxhdpi', 192]]
    .map(([d, s]) => [`android/app/src/main/res/mipmap-${d}/ic_launcher.png`, rounded, s]),
];

// iOS: one PNG per entry in Contents.json, full square, no transparency.
const iosDir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
for (const img of JSON.parse(fs.readFileSync(`${iosDir}/Contents.json`)).images) {
  if (!img.filename) continue;
  const px = Math.round(parseFloat(img.size) * parseInt(img.scale));
  pngs.push([`${iosDir}/${img.filename}`, square, px]);
}

(async () => {
  for (const [file, text] of Object.entries(files)) fs.writeFileSync(file, text);
  const browser = await chromium.launch();
  const page = await browser.newPage();
  for (const [file, art, px] of pngs) {
    await page.setViewportSize({ width: px, height: px });
    await page.setContent(
      `<html><body style="margin:0;background:transparent">` +
      art.replace('<svg ', `<svg style="display:block" `)
         .replace(/width="100" height="100"/, `width="${px}" height="${px}"`) +
      `</body></html>`);
    await page.screenshot({ path: file, omitBackground: !file.startsWith('ios/') });
    console.log(path.normalize(file), px);
  }
  await browser.close();
})();
