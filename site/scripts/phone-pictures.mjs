// Takes the pictures the phone's player section shows (src/components/PhoneStage.astro) from the live window on the home
// page. Run it again whenever AppWindow.astro changes: see README.md. On a Mac with Chrome, for the system font.
//
// Writes src/assets/phone/{dark,light}-{on,off}.webp (appearance, Liquid Glass) and layout.json. Each picture has the
// window with no player, less what the phone never looks at, and the three players under it, cut out to move on their own.
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import sharp from 'sharp';
import { camera, frame, players, win } from '../src/data/phone.ts';

const url = process.argv[2] ?? 'http://localhost:4321/';
const out = new URL('../src/assets/phone/', import.meta.url).pathname;
const density = 2, quality = 72;

const profile = mkdtempSync(`${tmpdir()}/phone-pictures-`);
const chrome = spawn('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--hide-scrollbars', 'about:blank']);
try {
  const port = await new Promise((done, fail) => {
    let log = '';
    chrome.on('error', fail);
    chrome.stderr.on('data', (d) => { const m = (log += d).match(/127\.0\.0\.1:(\d+)/); if (m) done(m[1]); });
  });
  const page = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page');
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((done) => (ws.onopen = done));
  const replies = new Map();
  let failed = 0; // A cover that didn't load would be a hole in the picture.
  ws.onmessage = ({ data }) => { const m = JSON.parse(data); replies.get(m.id)?.(m); if (m.method === 'Network.loadingFailed') failed++; };
  const send = (method, params = {}) => new Promise((done, fail) => {
    const id = replies.size;
    replies.set(id, (m) => (m.error ? fail(new Error(`${method}: ${m.error.message}`)) : done(m.result)));
    ws.send(JSON.stringify({ id, method, params }));
  });
  const run = async (expression) => {
    const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description);
    return r.result.value;
  };
  const shoot = async ([x, y, width, height]) =>
    Buffer.from((await send('Page.captureScreenshot', { clip: { x, y, width, height, scale: 1 } })).data, 'base64');

  await send('Emulation.setDeviceMetricsOverride', { width: 1400, height: 1000, deviceScaleFactor: density, mobile: false });
  const appearance = (value) => send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value }, { name: 'prefers-reduced-motion', value: 'reduce' }] });
  await appearance('dark');
  await send('Network.enable');
  const nav = await send('Page.navigate', { url });
  if (nav.errorText) throw new Error(`${url}: ${nav.errorText}. Is \`pnpm preview\` running?`);
  // The window alone, 1280 px wide with its contents at 1400 px's size, a little larger so a phone can read them. What
  // moves (times, progress, the playing row's bars) is left out: PhoneStage.astro draws it. Square corners, rounded there.
  await run(`(async () => {
    if (document.readyState !== 'complete') await new Promise((done) => addEventListener('load', done));
    const w = document.getElementById('hero-window'), scene = w.parentElement;
    scene.className = 'scene'; scene.style.cssText = 'width:1400px;container-type:inline-size'; w.style.width = '${win.w}px';
    document.body.replaceChildren(scene); document.body.style.margin = 0; scrollTo(0, 0);
    document.head.insertAdjacentHTML('beforeend', '<style>[data-played],[data-pos],[data-rem],.thumb .eq i{visibility:hidden!important}</style>');
  })()`);
  if (failed) throw new Error(`${failed} of the page's files didn't load.`);
  const set = (key, value) => run(`new Promise((done) => { document.getElementById('hero-window').dataset.${key} = '${value}'; requestAnimationFrame(() => requestAnimationFrame(done)); })`);

  // Everything PhoneStage.astro places: each player's glass pieces with their track and times, the playing row's bars.
  const layout = await run(`(() => {
    const w = document.getElementById('hero-window');
    window.box = (e) => { const r = e.getBoundingClientRect(); return [r.x, r.y, r.width, r.height].map((n) => +n.toFixed(1)); };
    window.radius = (e) => parseFloat(getComputedStyle(e).borderRadius);
    return { radius: radius(w), text: parseFloat(getComputedStyle(w.querySelector('[data-pos]')).fontSize), eq: [...w.querySelectorAll('.thumb .eq')].map(box)[0], players: {} };
  })()`);
  for (const [name, q] of [['toolbar', '.p-toolbar'], ['bar', '.p-bar'], ['sidebar', '.p-side']]) {
    await set('style', name); // Only the player that's on is in its place.
    layout.players[name] = await run(`[...document.querySelectorAll('#hero-window ${q}')].map((e) => {
      const at = (q) => { const x = e.querySelector(q); return x ? box(x) : undefined; };
      return { box: box(e), radius: radius(e), track: at(':has(> [data-played])'), pos: at('[data-pos]'), rem: at('[data-rem]') };
    })`);
  }
  await run(`document.getElementById('hero-window').style.borderRadius = 0`);

  // What the camera sees on its way from the first player to the last.
  const seen = Array.from({ length: 81 }, (_, i) => camera(i / 40)).map(([x, y, s]) => [-x / s, -y / s, frame.w / s, frame.h / s]);
  const width = Math.ceil(Math.max(...seen.map(([x, , w]) => x + w))) + 2;
  // Each player's cut, and where it goes: the bar under the window, then the toolbar's with the sidebar's beside it.
  const cuts = Object.fromEntries(players.map((name) => {
    const b = layout.players[name].map((p) => p.box);
    const x = Math.floor(Math.min(...b.map((r) => r[0]))), y = Math.floor(Math.min(...b.map((r) => r[1])));
    return [name, [x, y, Math.ceil(Math.max(...b.map((r) => r[0] + r[2]))) - x, Math.ceil(Math.max(...b.map((r) => r[1] + r[3]))) - y]];
  }));
  const spots = { bar: [0, win.h], toolbar: [0, win.h + cuts.bar[3]], sidebar: [cuts.toolbar[2], win.h + cuts.bar[3]] };
  const size = [Math.max(width, cuts.bar[2], spots.sidebar[0] + cuts.sidebar[2]), spots.sidebar[1] + cuts.sidebar[3]];
  for (const name of players) for (const p of layout.players[name]) p.at = [0, 1].map((i) => +(spots[name][i] + p.box[i] - cuts[name][i]).toFixed(1));
  writeFileSync(`${out}layout.json`, `${JSON.stringify({ size, ...layout }, null, 1)}\n`);

  const mask = Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${width * density}" height="${win.h * density}" viewBox="0 0 ${width} ${win.h}">${seen.map(([x, y, w, h]) => `<rect x="${x - 2}" y="${y - 2}" width="${w + 4}" height="${h + 4}"/>`).join('')}</svg>`);
  for (const scheme of ['dark', 'light']) {
    await appearance(scheme);
    for (const glass of ['on', 'off']) {
      await set('glass', glass);
      await set('style', 'none');
      const layers = [{ input: await sharp(await shoot([0, 0, width, win.h])).composite([{ input: mask, blend: 'dest-in' }]).png().toBuffer(), left: 0, top: 0 }];
      for (const name of players) {
        await set('style', name);
        layers.push({ input: await shoot(cuts[name]), left: spots[name][0] * density, top: spots[name][1] * density });
      }
      const { size: bytes } = await sharp({ create: { width: size[0] * density, height: size[1] * density, channels: 3, background: scheme === 'dark' ? '#0f0f13' : '#f3f3f6' } })
        .composite(layers).webp({ quality, effort: 6, smartSubsample: true }).toFile(`${out}${scheme}-${glass}.webp`);
      console.log(`${scheme}-${glass}.webp  ${Math.round(bytes / 1024)} KB`);
    }
  }
  ws.close();
} finally {
  const gone = new Promise((done) => chrome.once('exit', done));
  if (chrome.kill()) await gone;
  rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
}
