import { createHash } from 'node:crypto';
import { readdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');

export function createServiceWorker(manifest) {
  const entries = Array.isArray(manifest) ? manifest : manifest?.entries ?? manifest?.files;
  if (!Array.isArray(entries) || entries.length === 0) {
    throw new Error('Luna precache manifest is missing or empty.');
  }

  const sourceEntries = entries
    .filter((entry) => typeof entry?.url === 'string' && entry.url.length > 0)
    .filter((entry) => !/\.(?:sf2|map|symbols)(?:$|\?)/i.test(entry.url))
    .filter((entry) => !/(?:^|\/)(?:precache_manifest|luna_service_worker|flutter_service_worker)\.js(?:$|\?)/i.test(entry.url))
    .map((entry) => ({ url: entry.url, hash: entry.hash ?? '' }));

  const required = [
    'index.html',
    'manifest.json',
    'flutter_bootstrap.js',
    'main.dart.js',
    'vault.js',
    'audio_loader.js',
  ];
  const urls = [...new Set([...sourceEntries.map((entry) => entry.url), ...required])];
  const versionInput = JSON.stringify(
    sourceEntries.slice().sort((a, b) => a.url.localeCompare(b.url)),
  );
  const version = createHash('sha256').update(versionInput).digest('hex').slice(0, 16);

  const source = `'use strict';

const VERSION = ${JSON.stringify(version)};
const CACHE_NAME = 'luna-shell-' + VERSION;
const CACHE_PREFIX = 'luna-shell-';
const ASSETS = ${JSON.stringify(urls)};

self.addEventListener('install', (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE_NAME);
    const requests = ASSETS.map((asset) => new URL(asset, self.registration.scope).href);
    await cache.addAll(requests);
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const names = await caches.keys();
    await Promise.all(
      names
        .filter((name) => name.startsWith(CACHE_PREFIX) && name !== CACHE_NAME)
        .map((name) => caches.delete(name)),
    );
    await self.clients.claim();
    const clients = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of clients) {
      client.postMessage({ type: 'LUNA_OFFLINE_READY', version: VERSION, files: ASSETS.length });
    }
  })());
});

self.addEventListener('message', (event) => {
  if (event.data?.type === 'LUNA_CHECK_OFFLINE_READY') {
    event.source?.postMessage({
      type: 'LUNA_OFFLINE_READY',
      version: VERSION,
      files: ASSETS.length,
    });
  }
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin || /\.sf2$/i.test(url.pathname)) return;

  event.respondWith((async () => {
    const cache = await caches.open(CACHE_NAME);
    const cached = await cache.match(request, { ignoreSearch: true });
    if (cached) return cached;

    try {
      return await fetch(request);
    } catch (error) {
      if (request.mode === 'navigate') {
        const shell = await cache.match(new URL('index.html', self.registration.scope).href);
        if (shell) return shell;
      }
      throw error;
    }
  })());
});
`;

  return { version, urls, source };
}

export async function collectEntries(directory, current = directory) {
  const entries = [];
  for (const item of await readdir(current, { withFileTypes: true })) {
    const file = path.join(current, item.name);
    if (item.isDirectory()) {
      entries.push(...await collectEntries(directory, file));
      continue;
    }
    if (!item.isFile()) continue;
    const url = path.relative(directory, file).split(path.sep).join('/');
    if (/\.(?:sf2|map|symbols)(?:$|\?)/i.test(url)) continue;
    if (/(?:^|\/)(?:precache_manifest|luna_service_worker|flutter_service_worker)\.js$/i.test(url)) continue;
    if (/\.info\.json$/i.test(url)) continue;
    const bytes = await readFile(file);
    entries.push({
      url,
      hash: createHash('sha256').update(bytes).digest('hex'),
      size: bytes.length,
      urlHashed: false,
    });
  }
  return entries;
}

async function main() {
  const build = path.join(root, 'build', 'web');
  const entries = (await collectEntries(build)).sort((a, b) => a.url.localeCompare(b.url));
  const manifest = { version: 1, entries };
  await writeFile(
    path.join(build, 'precache_manifest.json'),
    JSON.stringify(manifest, null, 2),
  );

  const { version, urls, source } = createServiceWorker(manifest);
  await writeFile(path.join(build, 'luna_service_worker.js'), source);

  const bootstrapPath = path.join(build, 'flutter_bootstrap.js');
  const bootstrap = await readFile(bootstrapPath, 'utf8');
  if (!bootstrap.includes('__LUNA_SW_VERSION__')) {
    throw new Error('flutter_bootstrap.js is missing the offline worker version placeholder.');
  }
  await writeFile(
    bootstrapPath,
    bootstrap.replaceAll('__LUNA_SW_VERSION__', version),
  );

  console.log(
    `Generated Luna offline worker ${version}: ${urls.length} files cached; SoundFont excluded for lazy download.`,
  );
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  await main();
}
