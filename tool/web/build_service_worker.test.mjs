import test from 'node:test';
import assert from 'node:assert/strict';
import { createServiceWorker } from './build_service_worker.mjs';

test('pre-caches the Flutter app shell and excludes the large SoundFont', () => {
  const result = createServiceWorker({
    entries: [
      { url: 'index.html', hash: 'a' },
      { url: 'main.dart.f215ce97.js', hash: 'f215ce97', urlHashed: true },
      { url: 'assets/fonts/MaterialIcons-Regular.otf', hash: 'c' },
      { url: 'assets/soundfonts/generaluser-gs-2.0.3.sf2', hash: 'd' },
      { url: 'main.dart.js.map', hash: 'e' },
    ],
  });

  assert.ok(result.urls.includes('index.html'));
  assert.ok(result.urls.includes('main.dart.f215ce97.js'));
  assert.ok(result.urls.includes('vault.js'));
  assert.ok(result.urls.includes('audio_loader.js'));
  assert.ok(result.urls.includes('assets/fonts/MaterialIcons-Regular.otf'));
  assert.ok(!result.urls.some((url) => url.endsWith('.sf2')));
  assert.ok(!result.urls.some((url) => url.endsWith('.map')));
  assert.match(result.source, /LUNA_OFFLINE_READY/);
  assert.match(result.source, /request\.mode === 'navigate'/);
});

test('worker version changes when a cached asset changes', () => {
  const first = createServiceWorker([{ url: 'main.dart.a1111111.js', hash: 'one' }]);
  const second = createServiceWorker([{ url: 'main.dart.b2222222.js', hash: 'two' }]);
  assert.notEqual(first.version, second.version);
});

test('rejects an absent or empty precache manifest', () => {
  assert.throws(() => createServiceWorker(null), /missing or empty/);
  assert.throws(() => createServiceWorker({ files: [] }), /missing or empty/);
});
