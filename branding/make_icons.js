// Draws every app icon PNG (website, Android, iOS) from the SVG files
// that branding/make_logo.py makes. Run from the repo root, after it:
//   python3 branding/make_logo.py --font <InterDisplay-ExtraBold.ttf>
//   node branding/make_icons.js
// Needs Node and Playwright (it uses a headless browser to draw PNGs).
// iOS icons get a solid background (Apple refuses transparency).
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const logo = (name) =>
  fs.readFileSync(path.join(__dirname, 'logo', name), 'utf8');
const rounded = logo('swimhq-app-icon.svg');
const square = logo('swimhq-app-icon-square.svg');
const maskable = logo('swimhq-app-icon-maskable.svg');
const favicon = logo('swimhq-favicon.svg');

// SVG copies the website serves directly.
const files = {
  'web/favicon.svg': favicon,
  'web/icons/logo-stacked.svg': logo('swimhq-stacked-on-light.svg'),
};

const pngs = [
  ['web/favicon.png', favicon, 32],
  ['web/icons/Icon-192.png', rounded, 192],
  ['web/icons/Icon-512.png', rounded, 512],
  ['web/icons/Icon-maskable-192.png', maskable, 192],
  ['web/icons/Icon-maskable-512.png', maskable, 512],
  ['web/icons/apple-touch-icon.png', square, 180],
  ...[['mdpi', 48], ['hdpi', 72], ['xhdpi', 96], ['xxhdpi', 144], ['xxxhdpi', 192]]
    .map(([d, s]) => [`android/app/src/main/res/mipmap-${d}/ic_launcher.png`, rounded, s]),
];

// iOS: one PNG per entry in Contents.json, full square.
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
    const opaque = file.startsWith('ios/') || file.includes('apple-touch');
    await page.setViewportSize({ width: px, height: px });
    await page.setContent(
      `<html><body style="margin:0;background:${opaque ? '#0B1220' : 'transparent'}">` +
      art.replace(/<svg ([^>]*?)width="[\d.]+" height="[\d.]+"/,
        `<svg style="display:block" $1width="${px}" height="${px}"`) +
      `</body></html>`);
    await page.screenshot({ path: file, omitBackground: !opaque });
    console.log(path.normalize(file), px);
  }
  await browser.close();
})();
