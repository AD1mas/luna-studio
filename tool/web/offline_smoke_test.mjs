import { createServer } from 'node:http';
import { createReadStream, existsSync, readdirSync } from 'node:fs';
import { stat } from 'node:fs/promises';
import { extname, resolve, sep } from 'node:path';
import puppeteer from 'puppeteer-core';

const root = resolve('build/web');
const required = [
  'index.html',
  'luna_service_worker.js',
  'precache_manifest.json',
];
if (!readdirSync(root).some((file) => /^main\\.dart\\.[a-f0-9]{8}\\.js$/.test(file))) {
  throw new Error('Missing content-hashed Dart entrypoint in offline build.');
}
for (const file of required) {
  if (!existsSync(resolve(root, file))) throw new Error('Missing offline build asset: ' + file);
}

const mimeTypes = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.wasm': 'application/wasm',
  '.otf': 'font/otf',
  '.ttf': 'font/ttf',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.sf2': 'application/octet-stream',
};

const server = createServer(async (request, response) => {
  const pathname = new URL(request.url || '/', 'http://127.0.0.1').pathname;
  const decodedPath = decodeURIComponent(pathname);
  const relativePath = decodedPath === '/' ? 'index.html' : decodedPath.slice(1);
  let filePath = resolve(root, relativePath);
  if (filePath !== root && !filePath.startsWith(root + sep)) {
    response.writeHead(403);
    response.end('Forbidden');
    return;
  }
  let info = await stat(filePath).catch(() => null);
  if (!info?.isFile() && request.headers.accept?.includes('text/html')) {
    filePath = resolve(root, 'index.html');
    info = await stat(filePath).catch(() => null);
  }
  if (!info?.isFile()) {
    response.writeHead(404);
    response.end('Not found');
    return;
  }
  response.writeHead(200, {
    'content-type': mimeTypes[extname(filePath)] || 'application/octet-stream',
    'content-length': info.size,
    'cache-control': 'no-store',
  });
  createReadStream(filePath).pipe(response);
});

await new Promise((resolveListen, rejectListen) => {
  server.once('error', rejectListen);
  server.listen(0, '127.0.0.1', resolveListen);
});
const address = server.address();
const origin = 'http://127.0.0.1:' + address.port;
const candidates = [
  process.env.CHROME_PATH,
  '/usr/bin/google-chrome',
  '/usr/bin/google-chrome-stable',
  '/usr/bin/chromium',
  '/usr/bin/chromium-browser',
].filter(Boolean);
const executablePath = candidates.find(existsSync);
if (!executablePath) {
  server.close();
  throw new Error('Chrome/Chromium executable was not found on the CI runner.');
}

let browser;
try {
  browser = await puppeteer.launch({
    executablePath,
    headless: true,
    args: ['--no-sandbox', '--disable-dev-shm-usage'],
  });
  const page = await browser.newPage();
  page.setDefaultTimeout(120000);
  await page.evaluateOnNewDocument(() => {
    window.addEventListener('flutter-first-frame', () => {
      window.__lunaFirstFrame = true;
    });
  });

  console.log('[offline-smoke] First online launch and full app-shell cache.');
  await page.goto(origin, { waitUntil: 'load', timeout: 60000 });
  await page.waitForFunction(
    () => document.querySelector('#offline-status')?.textContent?.includes('Офлайн-копія готова'),
    { timeout: 90000 },
  );
  await page.waitForFunction(() => window.__lunaFirstFrame === true);

  const cached = await page.evaluate(async () => {
    const names = await caches.keys();
    const name = names.find((item) => item.startsWith('luna-shell-'));
    if (!name) return { name: null, count: 0 };
    const cache = await caches.open(name);
    return { name, count: (await cache.keys()).length };
  });
  if (!cached.name || cached.count < 6) {
    throw new Error('The offline app shell was not fully cached: ' + JSON.stringify(cached));
  }

  console.log('[offline-smoke] Disabling network and cold-reloading the page.');
  await page.setOfflineMode(true);
  await page.reload({ waitUntil: 'load', timeout: 60000 });
  await page.waitForFunction(() => window.__lunaFirstFrame === true, { timeout: 90000 });
  const offline = await page.evaluate(() => ({
    controlled: Boolean(navigator.serviceWorker?.controller),
    status: document.querySelector('#offline-status')?.textContent || '',
    bootRemoved: !document.querySelector('#boot'),
  }));
  if (!offline.controlled || !offline.bootRemoved || !offline.status.includes('Без інтернету')) {
    throw new Error('Luna did not cold-start offline: ' + JSON.stringify(offline));
  }

  console.log('[offline-smoke] PASS ' + JSON.stringify({
    browser: await browser.version(),
    cachedFiles: cached.count,
    offline,
  }));
} finally {
  if (browser) await browser.close();
  await new Promise((resolveClose) => server.close(resolveClose));
}
