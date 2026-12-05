// Arzoqi Sat (أرزقي سات) logo. Renders the 1024 px masters with Chromium:
//   node tool/brand/logo.js <out dir>
// then `python3 tool/brand/export_icons.py <out dir>` writes the app icons.
const FONT = 'data:font/ttf;base64,' + require('fs').readFileSync(require('path').join(__dirname, '../../assets/fonts/Tajawal-ExtraBold.ttf')).toString('base64');
const C = { night: '#120A2A', plum: '#2E0F63', berry: '#F2207A', tang: '#FF7A1A', sun: '#FFC83D', aqua: '#22E3C4' };

const defs = `
<defs>
  <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#3A1178"/><stop offset="0.55" stop-color="${C.plum}"/><stop offset="1" stop-color="${C.night}"/>
  </linearGradient>
  <radialGradient id="glow" cx="0.82" cy="0.12" r="0.65">
    <stop offset="0" stop-color="${C.berry}" stop-opacity="0.55"/><stop offset="1" stop-color="${C.berry}" stop-opacity="0"/>
  </radialGradient>
  <radialGradient id="glow2" cx="0.08" cy="0.95" r="0.55">
    <stop offset="0" stop-color="${C.aqua}" stop-opacity="0.28"/><stop offset="1" stop-color="${C.aqua}" stop-opacity="0"/>
  </radialGradient>
  <linearGradient id="hot" x1="0" y1="0" x2="1" y2="0">
    <stop offset="0" stop-color="${C.berry}"/><stop offset="1" stop-color="${C.tang}"/>
  </linearGradient>
  <linearGradient id="hotv" x1="0" y1="1" x2="1" y2="0">
    <stop offset="0" stop-color="${C.berry}"/><stop offset="1" stop-color="${C.tang}"/>
  </linearGradient>
  <linearGradient id="sun" x1="0" y1="1" x2="1" y2="0">
    <stop offset="0" stop-color="${C.tang}"/><stop offset="1" stop-color="${C.sun}"/>
  </linearGradient>
  <linearGradient id="dishIn" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#4A1A9A"/><stop offset="0.6" stop-color="#7A1FA8"/><stop offset="1" stop-color="${C.berry}"/>
  </linearGradient>
  <linearGradient id="shell" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#E4DDF5"/>
  </linearGradient>
  <filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">
    <feDropShadow dx="0" dy="10" stdDeviation="14" flood-color="#0A0420" flood-opacity="0.55"/>
  </filter>
</defs>`;

function arc(cx, cy, r, a0, a1) {
  const p = a => [cx + r * Math.cos(a * Math.PI / 180), cy + r * Math.sin(a * Math.PI / 180)];
  const [x0, y0] = p(a0), [x1, y1] = p(a1);
  return `M ${x0.toFixed(1)} ${y0.toFixed(1)} A ${r} ${r} 0 0 1 ${x1.toFixed(1)} ${y1.toFixed(1)}`;
}

// The mark in a 700 x 520 box. mono: one colour silhouette.
function mark(mono) {
  const W = mono ? '#fff' : null;
  const f = (c) => mono ? '#fff' : c;
  const dishC = [250, 285], rot = 35;
  const knob = [dishC[0] + 160 * Math.sin(rot * Math.PI / 180), dishC[1] - 160 * Math.cos(rot * Math.PI / 180)];
  const waves = [58, 98, 138].map(r => `<path d="${arc(knob[0], knob[1], r, -78, 2)}" fill="none" stroke="${f('url(#sun)')}" stroke-width="22" stroke-linecap="round"/>`).join('');
  return `
  <g ${mono ? '' : 'filter="url(#shadow)"'}>
    <path d="M 40 330 C 10 440 190 500 420 488 C 560 480 650 450 700 420 C 610 452 500 462 400 460 C 200 455 70 420 40 330 Z" fill="${f('url(#hot)')}"/>
    ${waves}
    <path d="M 214 330 L 236 330 L 268 432 L 182 432 Z" fill="${f('url(#shell)')}"/>
    <rect x="120" y="428" width="210" height="30" rx="15" fill="${f('#FFFFFF')}"/>
    <g transform="translate(${dishC[0]} ${dishC[1]}) rotate(${rot})">
      <path d="M -158 0 C -158 120 158 120 158 0 Z" fill="${f('url(#shell)')}"/>
      <ellipse cx="0" cy="0" rx="158" ry="56" fill="${mono ? 'none' : 'url(#dishIn)'}" stroke="#fff" stroke-width="16"/>
      ${mono ? '' : '<ellipse cx="-40" cy="-12" rx="70" ry="18" fill="#fff" opacity="0.18"/>'}
      <path d="M -112 -6 L 0 -150 L 112 -6" fill="none" stroke="#fff" stroke-width="13" stroke-linejoin="round" stroke-linecap="round"/>
      <line x1="0" y1="0" x2="0" y2="-150" stroke="#fff" stroke-width="13" stroke-linecap="round"/>
    </g>
    <circle cx="${knob[0].toFixed(1)}" cy="${knob[1].toFixed(1)}" r="32" fill="${f('url(#sun)')}" stroke="${mono ? 'none' : '#fff'}" stroke-width="6"/>
    <g transform="translate(450 255)">
      <line x1="105" y1="8" x2="62" y2="-44" stroke="#fff" stroke-width="12" stroke-linecap="round"/>
      <line x1="105" y1="8" x2="150" y2="-50" stroke="#fff" stroke-width="12" stroke-linecap="round"/>
      <circle cx="62" cy="-44" r="11" fill="#fff"/><circle cx="150" cy="-50" r="11" fill="#fff"/>
      <rect x="0" y="8" width="215" height="148" rx="30" fill="${mono ? 'none' : '#1A0A3A'}" stroke="#fff" stroke-width="15"/>
      <path d="M 88 52 L 148 82 L 88 112 Z" fill="${f('url(#hotv)')}" stroke="${f('url(#hotv)')}" stroke-width="14" stroke-linejoin="round"/>
    </g>
  </g>`;
}

// Wordmark "Arzoqi" + SAT pill, in a 760 x 200 box.
function word() {
  return `
  <g filter="url(#shadow)">
    <text x="0" y="150" font-family="Taj" font-size="200" fill="#fff" letter-spacing="-4">Arzoqi</text>
    <g transform="translate(560 38)">
      <rect x="0" y="0" width="200" height="112" rx="56" fill="url(#hot)"/>
      <text x="100" y="88" text-anchor="middle" font-family="Taj" font-size="86" fill="#fff" letter-spacing="2">SAT</text>
    </g>
    <path d="M 10 188 C 220 168 520 168 740 190 C 520 182 240 184 10 196 Z" fill="url(#sun)"/>
  </g>`;
}

function svg(kind, size) {
  const bg = `<rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#glow)"/><rect width="1024" height="1024" fill="url(#glow2)"/>`;
  let body = '';
  if (kind === 'rounded' || kind === 'square') {
    const inner = `${bg}<g transform="translate(150 95) scale(1.0)">${mark()}</g><g transform="translate(132 640)">${word()}</g>`;
    body = kind === 'rounded'
      ? `<clipPath id="r"><rect x="24" y="24" width="976" height="976" rx="230"/></clipPath><g clip-path="url(#r)">${inner}</g>`
      : inner;
  } else if (kind === 'adaptive-bg') {
    body = bg;
  } else if (kind === 'adaptive-fg') {
    // safe zone: circle of 61% of the canvas around the centre
    body = `<g transform="translate(512 512) scale(0.56) translate(-512 -512)"><g transform="translate(150 95)">${mark()}</g><g transform="translate(132 640)">${word()}</g></g>`;
  } else if (kind === 'mono') {
    body = `<g transform="translate(512 512) scale(0.58) translate(-350 -260)">${mark(true)}</g>`;
  } else if (kind === 'mark') {
    body = `<g transform="translate(162 252)">${mark()}</g>`;
  } else if (kind === 'wordmark') {
    body = `<g transform="translate(132 412)">${word()}</g>`;
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 1024 1024">${defs}${body}</svg>`;
}

// Google Play feature graphic, 1024 x 500.
function feature() {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="500" viewBox="0 0 1024 500">${defs}
  <rect width="1024" height="500" fill="url(#bg)"/><rect width="1024" height="500" fill="url(#glow)"/><rect width="1024" height="500" fill="url(#glow2)"/>
  <g transform="translate(36 92) scale(0.6)">${mark()}</g>
  <g filter="url(#shadow)" font-family="Taj" fill="#fff" text-anchor="start" direction="rtl">
    <text x="975" y="200" font-size="92">أرزقي سات</text>
    <text x="975" y="268" font-size="36" fill="#FFE3F0">رتّب قنواتك وعرّبها في دقايق</text>
  </g>
  <g transform="translate(975 310)">
    <rect x="-400" y="0" width="400" height="60" rx="30" fill="url(#hot)"/>
    <text x="-200" y="41" font-family="Taj" font-size="27" fill="#fff" text-anchor="middle" direction="rtl">رسيفرات وشاشات · نايل سات</text>
  </g>
</svg>`;
}

module.exports = { svg, feature, C, FONT };

if (require.main === module) {
  const { chromium } = require('playwright');
  (async () => {
    const browser = await chromium.launch();
    const page = await browser.newPage({ viewport: { width: 1024, height: 1024 } });
    const out = process.argv[2] || '.';
    const kinds = ['rounded', 'square', 'adaptive-bg', 'adaptive-fg', 'mono', 'mark', 'wordmark'];
    for (const kind of kinds) {
      const html = `<html><head><style>@font-face{font-family:Taj;src:url('${FONT}')}html,body{margin:0;background:transparent}</style></head><body>${svg(kind, 1024)}</body></html>`;
      await page.setContent(html);
      await page.evaluate(() => document.fonts.ready);
      await page.waitForTimeout(150);
      await page.screenshot({ path: `${out}/${kind}.png`, omitBackground: true, clip: { x: 0, y: 0, width: 1024, height: 1024 } });
      require('fs').writeFileSync(`${out}/${kind}.svg`, svg(kind, 1024));
    }
    await page.setViewportSize({ width: 1024, height: 500 });
    await page.setContent(`<html><head><style>@font-face{font-family:Taj;src:url('${FONT}')}html,body{margin:0}</style></head><body>${feature()}</body></html>`);
    await page.evaluate(() => document.fonts.ready);
    await page.waitForTimeout(150);
    await page.screenshot({ path: `${out}/feature.png`, clip: { x: 0, y: 0, width: 1024, height: 500 } });
    await browser.close();
  })();
}
