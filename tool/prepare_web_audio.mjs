import { createHash } from 'node:crypto';
import { mkdir, readFile, rename, writeFile } from 'node:fs/promises';
import { existsSync, readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';

const root = process.cwd();
const versions = {
  esbuild: '0.27.2',
  spessasynth_lib: '4.4.13',
  spessasynth_core: '4.4.16',
  'puppeteer-core': '26.3.0',
};
const revision = '684543d5e5efaef08d02be50dcda8d552478fa60';
const files = [
  {
    url: 'https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/' + revision + '/GeneralUser-GS.sf2',
    path: 'web/assets/soundfonts/generaluser-gs-2.0.3.sf2',
    sha256: '9575028c7a1f589f5770fccc8cff2734566af40cd26ed836944e9a5152688cfe',
  },
  {
    url: 'https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/' + revision + '/documentation/LICENSE.txt',
    path: 'web/assets/soundfonts/GENERALUSER-LICENSE.txt',
    sha256: '7b32efefdf95ce38a043799f0659853ddc00fbaa14d8c50f0aca16b9b8b405be',
  },
];

function run(command, args, label) {
  const result = spawnSync(command, args, {
    cwd: root,
    stdio: 'inherit',
    shell: process.platform === 'win32',
  });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(label + ' failed with exit code ' + result.status);
}

function installedDependenciesMatch() {
  for (const [name, expected] of Object.entries(versions)) {
    try {
      const installed = JSON.parse(readFileSync(resolve(root, 'node_modules', name, 'package.json'), 'utf8'));
      if (installed.version !== expected) return false;
    } catch {
      return false;
    }
  }
  return true;
}

async function ensureDependencies() {
  if (process.argv.includes('--clean-install') || !installedDependenciesMatch()) {
    console.log('[web-audio] Installing exact npm lockfile dependencies…');
    run('npm', ['ci', '--no-audit', '--no-fund'], 'npm ci');
  } else {
    console.log('[web-audio] Pinned npm dependencies are already installed.');
  }
  if (!installedDependenciesMatch()) {
    throw new Error('Installed JavaScript dependencies do not match the pinned package versions.');
  }
}

function sha256(bytes) {
  return createHash('sha256').update(bytes).digest('hex');
}

async function downloadVerified(file) {
  const destination = resolve(root, file.path);
  await mkdir(dirname(destination), { recursive: true });
  if (existsSync(destination)) {
    const existing = await readFile(destination);
    if (sha256(existing) === file.sha256) {
      console.log('[web-audio] Verified cached ' + file.path);
      return;
    }
  }

  let lastError;
  for (let attempt = 1; attempt <= 4; attempt++) {
    try {
      console.log('[web-audio] Downloading ' + file.path + ' (attempt ' + attempt + '/4)…');
      const response = await fetch(file.url, { signal: AbortSignal.timeout(120000) });
      if (!response.ok) throw new Error('HTTP ' + response.status + ' for ' + file.url);
      const bytes = Buffer.from(await response.arrayBuffer());
      const actual = sha256(bytes);
      if (actual !== file.sha256) throw new Error('SHA-256 mismatch for ' + file.path + ': ' + actual);
      const temporary = destination + '.tmp';
      await writeFile(temporary, bytes);
      await rename(temporary, destination);
      console.log('[web-audio] SHA-256 verified: ' + file.path + ' (' + bytes.length + ' bytes)');
      return;
    } catch (error) {
      lastError = error;
      if (attempt < 4) await new Promise(resolveDelay => setTimeout(resolveDelay, attempt * 1500));
    }
  }
  throw lastError;
}

await ensureDependencies();

const esbuild = resolve(root, 'node_modules/.bin/esbuild' + (process.platform === 'win32' ? '.cmd' : ''));
const bridge = resolve(root, 'tool/audio/spessa_bridge.js');
const bundle = resolve(root, 'web/assets/audio/spessa_bridge.js');
const processor = resolve(root, 'node_modules/spessasynth_lib/dist/spessasynth_processor.min.js');
const processorOutput = resolve(root, 'web/assets/audio/spessasynth_processor.min.js');
await mkdir(dirname(bundle), { recursive: true });
await mkdir(dirname(processorOutput), { recursive: true });
run(esbuild, [bridge, '--bundle', '--minify', '--format=esm', '--platform=browser', '--outfile=' + bundle], 'SpessaSynth bridge bundling');
await writeFile(processorOutput, await readFile(processor));
for (const file of files) await downloadVerified(file);

console.log('[web-audio] Ready: SpessaSynth ' + versions.spessasynth_lib + ', GeneralUser GS 2.0.3 (' + revision + ').');
