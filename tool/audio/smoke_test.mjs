import { createServer } from 'node:http';
import { createReadStream, existsSync } from 'node:fs';
import { stat } from 'node:fs/promises';
import { extname, resolve, sep } from 'node:path';
import puppeteer from 'puppeteer-core';

const root = resolve('build/web');
const soundFontPath = resolve(root, 'assets/soundfonts/generaluser-gs-2.0.3.sf2');
if (!existsSync(soundFontPath)) throw new Error('Built SoundFont is missing: ' + soundFontPath);
const smokeHtml = [
  '<!doctype html><meta charset="utf-8"><base href="/">',
  '<script>',
  'globalThis.LumaSpessaReady = new Promise((resolve, reject) => {',
  '  globalThis.__lumaSpessaReadyResolve = resolve;',
  '  globalThis.__lumaSpessaReadyReject = reject;',
  '});',
  '</script>',
  '<script type="module" src="/audio_loader.js"></script>',
].join('');

const mimeTypes = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.sf2': 'application/octet-stream',
  '.txt': 'text/plain; charset=utf-8',
};

const server = createServer(async (request, response) => {
  const pathname = new URL(request.url || '/', 'http://127.0.0.1').pathname;
  if (pathname === '/__audio_smoke.html') {
    response.writeHead(200, { 'content-type': mimeTypes['.html'], 'cache-control': 'no-store' });
    response.end(smokeHtml);
    return;
  }

  const decodedPath = decodeURIComponent(pathname);
  const relativePath = decodedPath.startsWith('/') ? decodedPath.slice(1) : decodedPath;
  const filePath = resolve(root, relativePath);
  if (filePath !== root && !filePath.startsWith(root + sep)) {
    response.writeHead(403);
    response.end('Forbidden');
    return;
  }
  const info = await stat(filePath).catch(() => null);
  if (!info?.isFile()) {
    console.error('[audio-smoke] 404', pathname, filePath);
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
console.log('[audio-smoke] Serving built web output from ' + root);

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
    args: [
      '--no-sandbox',
      '--disable-dev-shm-usage',
      '--autoplay-policy=no-user-gesture-required',
      '--disable-background-timer-throttling',
      '--mute-audio',
    ],
  });
  const page = await browser.newPage();
  page.setDefaultTimeout(120000);
  const pageErrors = [];
  page.on('pageerror', error => pageErrors.push(String(error)));

  await page.goto(origin + '/__audio_smoke.html', { waitUntil: 'load', timeout: 30000 });
  await page.waitForFunction(
    () => Boolean(window.LumaSpessa && window.LumaSpessaReady),
    { timeout: 30000 },
  );
  await page.evaluate(async () => await window.LumaSpessaReady);

  const report = await page.evaluate(async () => {
    const invoke = async (action, payload = {}) => {
      const raw = await window.LumaSpessa.invoke(action, JSON.stringify(payload));
      if (typeof raw !== 'string') {
        throw new Error('Bridge must return a JSON string; received ' + typeof raw);
      }
      const result = JSON.parse(raw);
      if (result?.ok !== true) {
        throw new Error(result?.error || ('SpessaSynth action failed: ' + action));
      }
      return result;
    };

    let bankPresetCount = 0;
    let auditionProgram = null;
    let midiDuration = 0;
    let playing;
    let paused;
    let resumed;
    let stopped;
    try {
      await invoke('prepare');
      await invoke('resume');
      const bank = await invoke('loadDefaultSoundFont', {
        url: 'assets/soundfonts/generaluser-gs-2.0.3.sf2',
      });
      bankPresetCount = bank.presets?.length || 0;
      await invoke('audition', { midi: 64, volume: 0.75, program: 24, bankMSB: 0, bankLSB: 0 });
      auditionProgram = JSON.parse(window.LumaSpessa.state()).lastAuditionProgram;
      await invoke('stopAudition');

      const track = [
        0x00, 0xff, 0x51, 0x03, 0x07, 0xa1, 0x20,
        0x00, 0xff, 0x58, 0x04, 0x04, 0x02, 0x18, 0x08,
        0x00, 0xff, 0x21, 0x01, 0x00,
        0x00, 0xc0, 0x00,
        0x00, 0x90, 0x3c, 0x64,
        0x83, 0x60, 0x80, 0x3c, 0x00,
        0x00, 0xff, 0x2f, 0x00,
      ];
      const midi = new Uint8Array([
        0x4d, 0x54, 0x68, 0x64, 0x00, 0x00, 0x00, 0x06,
        0x00, 0x00, 0x00, 0x01, 0x03, 0xc0,
        0x4d, 0x54, 0x72, 0x6b,
        (track.length >>> 24) & 0xff,
        (track.length >>> 16) & 0xff,
        (track.length >>> 8) & 0xff,
        track.length & 0xff,
        ...track,
      ]);
      const midiBase64 = btoa(String.fromCharCode(...midi));
      const loaded = await invoke('loadMidi', {
        midiBase64,
        looping: true,
        startSeconds: 0,
      });
      midiDuration = loaded.state?.duration || 0;

      await invoke('play');
      await new Promise(resolve => setTimeout(resolve, 140));
      playing = JSON.parse(window.LumaSpessa.state());

      await invoke('pause');
      paused = JSON.parse(window.LumaSpessa.state());

      await invoke('resume');
      await invoke('play');
      await new Promise(resolve => setTimeout(resolve, 100));
      resumed = JSON.parse(window.LumaSpessa.state());

      await invoke('stop');
      for (let attempt = 0; attempt < 20; attempt++) {
        await new Promise(resolve => setTimeout(resolve, 50));
        stopped = JSON.parse(window.LumaSpessa.state());
        if (stopped.voiceCount === 0) break;
      }
    } finally {
      try {
        await invoke('destroy');
      } catch (_) {}
    }

    return { bankPresetCount, auditionProgram, midiDuration, playing, paused, resumed, stopped };
  });

  if (report.auditionProgram !== 24) {
    throw new Error('Fretboard audition did not select the expected GM Nylon Guitar program: ' + report.auditionProgram);
  }
  if (report.bankPresetCount < 100) {
    throw new Error('GeneralUser GS preset list is unexpectedly small: ' + report.bankPresetCount);
  }
  if (!(report.midiDuration > 0)) throw new Error('The smoke MIDI sequence has no duration.');
  if (report.playing?.contextState !== 'running') {
    throw new Error('AudioContext did not enter the running state: ' + JSON.stringify(report.playing));
  }
  if (report.playing?.playing !== true || !(report.playing?.eventCounts?.noteOn > 0)) {
    throw new Error('The sequencer did not emit a note-on event: ' + JSON.stringify(report.playing));
  }
  if (!(report.playing?.voiceCount > 0)) {
    throw new Error('SpessaSynth did not report an active voice: ' + JSON.stringify(report.playing));
  }
  if (report.paused?.paused !== true) {
    throw new Error('Sequencer pause did not take effect: ' + JSON.stringify(report.paused));
  }
  if (report.resumed?.playing !== true) {
    throw new Error('Sequencer did not resume after pause: ' + JSON.stringify(report.resumed));
  }
  if (report.stopped?.voiceCount !== 0) {
    throw new Error('Stop left active synth voices: ' + JSON.stringify(report.stopped));
  }
  if (pageErrors.length) throw new Error('Browser page errors: ' + pageErrors.join('\n'));

  console.log('[SpessaSynth browser smoke test] ' + JSON.stringify({
    browser: await browser.version(),
    bankPresetCount: report.bankPresetCount,
    fretboardProgram: report.auditionProgram,
    midiDuration: report.midiDuration,
    contextState: report.playing.contextState,
    noteOnEvents: report.playing.eventCounts.noteOn,
    activeVoices: report.playing.voiceCount,
    pauseResume: report.paused.paused && report.resumed.playing,
    stoppedVoices: report.stopped.voiceCount,
  }));
} finally {
  if (browser) await browser.close();
  await new Promise(resolveClose => server.close(resolveClose));
}
