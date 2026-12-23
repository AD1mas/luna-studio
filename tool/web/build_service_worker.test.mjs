import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { collectEntries, createServiceWorker } from './build_service_worker.mjs';

test('pre-caches the Flutter app shell and excludes the large SoundFont', () => {
  const result = createServiceWorker({
    version: 1,
    entries: [
      { url: 'index.html', hash: 'a' },
      { url: 'main.dart.js', hash: 'b' },
      { url: 'assets/fonts/MaterialIcons-Regular.otf', hash: 'c' },
      { url: 'assets/soundfonts/generaluser-gs-2.0.3.sf2', hash: 'd' },
      { url: 'main.dart.js.map', hash: 'e' },
    ],
  });

  assert.ok(result.urls.includes('index.html'));
  assert.ok(result.urls.includes('main.dart.js'));
  assert.ok(result.urls.includes('vault.js'));
  assert.ok(result.urls.includes('audio_loader.js'));
  assert.ok(result.urls.includes('assets/fonts/MaterialIcons-Regular.otf'));
  assert.ok(!result.urls.some((url) => url.endsWith('.sf2')));
  assert.ok(!result.urls.some((url) => url.endsWith('.map')));
  assert.match(result.source, /LUNA_OFFLINE_READY/);
  assert.match(result.source, /request\.mode === 'navigate'/);
});

test('worker version changes when a cached asset changes', () => {
  const first = createServiceWorker([{ url: 'main.dart.js', hash: 'one' }]);
  const second = createServiceWorker([{ url: 'main.dart.js', hash: 'two' }]);
  assert.notEqual(first.version, second.version);
});

test('filesystem manifest hashes app files but excludes SoundFont and generated files', async () => {
  const root = await mkdtemp(path.join(tmpdir(), 'luna-offline-'));
  try {
    await mkdir(path.join(root, 'assets', 'soundfonts'), { recursive: true });
    await mkdir(path.join(root, 'assets', 'images'), { recursive: true });
    await writeFile(path.join(root, 'index.html'), '<!doctype html>');
    await writeFile(path.join(root, 'main.dart.js'), 'bundle');
    await writeFile(path.join(root, 'assets', 'images', 'cover.png'), Buffer.from([1, 2, 3]));
    await writeFile(path.join(root, 'assets', 'soundfonts', 'bank.sf2'), 'large-bank');
    await writeFile(path.join(root, 'old.map'), 'source-map');
    await writeFile(path.join(root, 'flutter_service_worker.js'), 'legacy stub');

    const entries = await collectEntries(root);
    const urls = entries.map((entry) => entry.url);
    assert.ok(urls.includes('index.html'));
    assert.ok(urls.includes('main.dart.js'));
    assert.ok(urls.includes('assets/images/cover.png'));
    assert.ok(!urls.some((url) => url.endsWith('.sf2')));
    assert.ok(!urls.some((url) => url.endsWith('.map')));
    assert.ok(!urls.includes('flutter_service_worker.js'));
    assert.ok(entries.every((entry) => entry.hash.length === 64 && entry.size > 0));
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test('rejects an absent or empty precache manifest', () => {
  assert.throws(() => createServiceWorker(null), /missing or empty/);
  assert.throws(() => createServiceWorker({ entries: [] }), /missing or empty/);
});

test('offline readiness notice is temporary and stays clear of mobile controls', async () => {
  const bootstrap = await readFile(
    new URL('../../web/flutter_bootstrap.js', import.meta.url),
    'utf8',
  );
  const html = await readFile(
    new URL('../../web/index.html', import.meta.url),
    'utf8',
  );

  assert.match(bootstrap, /window\.clearTimeout\(statusTimer\)/);
  assert.match(bootstrap, /statusTimer = window\.setTimeout/);
  assert.match(bootstrap, /status\.hidden = true/);
  assert.match(bootstrap, /Офлайн-копія готова/);
  assert.doesNotMatch(bootstrap, /Офлайн-копія готова · \$\{count\} файлів/);
  assert.match(html, /top:max\(12px,env\(safe-area-inset-top\)\)/);
  assert.match(html, /pointer-events:none/);
});
