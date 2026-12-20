import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const prepare = spawn(process.execPath, [resolve(root, 'tool/prepare_web_audio.mjs')], {
  cwd: root,
  stdio: 'inherit',
});
const prepareCode = await new Promise((resolveCode, reject) => {
  prepare.once('error', reject);
  prepare.once('exit', code => resolveCode(code ?? 1));
});
if (prepareCode !== 0) process.exit(prepareCode);

const args = process.argv.slice(2);
if (args.length === 0) {
  console.error('Usage: npm run web -- run -d chrome');
  console.error('   or: npm run web -- build --release');
  process.exit(2);
}
const flutter = spawn('flutter', args, {
  cwd: root,
  stdio: 'inherit',
  shell: process.platform === 'win32',
});
flutter.once('error', error => {
  console.error('Could not start Flutter. Make sure Flutter is on PATH.', error);
  process.exitCode = 1;
});
flutter.once('exit', code => {
  process.exitCode = code ?? 1;
});
