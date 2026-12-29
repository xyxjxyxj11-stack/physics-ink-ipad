// Offline KaTeX -> Chromium -> PNG. The engine receives only the PNG.
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const { pathToFileURL } = require('url');
const root = path.resolve('物理板书.swiftpm/Assets');
const out = path.resolve('tmp/ial-print');
const katex = require(root + '/Web/katex.min.js');
const syllabus = require(root + '/Edexcel.json').filter(e => ['U1','U2','U4','U5'].includes(e.unit));
if (syllabus.length !== 100) throw Error('Unexpected IAL catalogue size');

// Different letter, case, constant, exponent, unit, sign and follow-up equality.
// These do not purport to be correct physical laws. Their spelling is deliberate.
const controls = [
  "w=\\sqrt{\\frac{T}{\\mu}}",
  "u=\\sqrt{\\frac{T}{\\mu}}",
  "\\nu=\\sqrt{\\frac{T}{\\mu}}",
  "v=\\sqrt{\\frac{T}{m}}",
  "v=\\sqrt{\\frac{T}{\\rho}}",
  "v=A\\omega\\sin\\omega t",
  "v=-A\\omega\\cos\\omega t",
  "w=-A\\omega\\sin\\omega t",
  "V=-A\\omega\\sin\\omega t",
  "I=nqvB",
  "I=-nqvA",
  "I=nqvA+I_0",
  "K=nqvA",
  "I=nqvA=5",
  "C=\\frac{a}{V}",
  "c=\\frac{q}{V}",
  "C=\\frac{Q}{v}",
  "C=\\frac{Q}{V^2}",
  "C=-\\frac{Q}{V}",
  "v^2=u^2-2as",
  "v^2=u^2+2aS",
  "v^2=u^2-2as=9",
  "x=\\frac{a}{V}",
  "\\lambda_{\\max}T=2.898\\times10^{-3}\\,\\mathrm{mK}",
  "\\lambda_{\\max}T=2.897\\times10^{-3}\\,\\mathrm{m\\,K}",
  "\\lambda_{\\max}T=2.898\\times10^{-2}\\,\\mathrm{m\\,K}",
  "H=2.898\\times10^{-3}\\,\\mathrm{mK}",
  "\\Delta E_{\\mathrm{grav}}=-mg\\Delta h",
  "E_{\\mathrm{lost}}=mg\\Delta h",
  "F_{net}=ma"
].map((tex, i) => ({ id: 'X' + String(i).padStart(2, '0'), tex }));
const fixtures = [...syllabus, ...controls].map(({id,tex}) => ({id,tex}));
const sizes = process.argv.includes('--extra') ? [40,26,31,33] : [40,26,31];
fs.mkdirSync(out, { recursive: true });
const css = pathToFileURL(root + '/Web/katex.min.css').href;
const html = '<!doctype html><meta charset="utf-8"><link rel="stylesheet" href="' + css +
  '"><style>body{color:#142132;margin:0}section{display:table;font-size:40px;padding:15px 20px}.katex-display{margin:0}</style>' +
  fixtures.map(e => '<section>' + katex.renderToString(e.tex, {
    displayMode: true, output: 'html', throwOnError: true, trust: false, maxExpand: 180
  }) + '</section>').join('');
fs.writeFileSync(out + '/book.html', html);

(async () => {
  const systemChrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
  const browser = await chromium.launch({
    executablePath: process.env.CHROME_BIN || (fs.existsSync(systemChrome) ? systemChrome : undefined),
    headless: true, args: ['--disable-background-networking']
  });
  try {
    const page = await browser.newPage({ viewport: { width: 1650, height: 850 }, deviceScaleFactor: 1.5, offline: true });
    await page.goto(pathToFileURL(out + '/book.html').href);
    for (const size of sizes) {
      await page.evaluate(async size => {
        document.querySelectorAll('section').forEach(v => v.style.fontSize = size + 'px');
        void document.body.offsetHeight;
        await document.fonts.ready;
        if ([...document.fonts].some(f => f.status === 'error')) throw Error('Missing offline font');
      }, size);
      for (const [i,e] of fixtures.entries()) {
        if (!/^(U[1245]-|X)\d{2}$/.test(e.id)) throw Error('Invalid fixture name');
        await page.locator('section').nth(i).screenshot({ path: out + '/' + e.id + '-' + size + '.png' });
      }
      console.log('Generated', fixtures.length, 'images at', size + 'px');
    }
    fs.writeFileSync(out + '/manifest.json', JSON.stringify({ fixtures, sizes }));
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
