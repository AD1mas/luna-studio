// Run with node test/update.cjs
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const source = fs.readFileSync('web/vault.js', 'utf8');
const storage = new Map();
let visible, reloads = 0;
function open(version) {
  let onChange;
  const worker = {addEventListener: (_, fn) => onChange = fn};
  const document = {
    querySelector: () => visible,
    createElement: () => ({
      buttons: [], append(b) { this.buttons.push(b); },
      setAttribute() {}, style: {}, remove() { visible = null; },
    }),
    body: { append(el) { visible = el; } },
  };
  vm.runInNewContext(source, {
    window: {lunaWorkerVersion: version}, document, URL,
    navigator: {serviceWorker: worker},
    sessionStorage: {getItem: k => storage.get(k), setItem: (k,v) => storage.set(k,v)},
    location: {reload() { reloads++; }},
  });
  return v => {
    worker.controller = {scriptURL: 'https://example.org/flutter_service_worker.js?v=' + v};
    onChange();
  };
}
const change = open('1');
change('1');
assert.ok(!visible);
change('2');
visible.buttons[1].onclick();
assert.equal(reloads, 1);
change('2');
assert.ok(!visible);
const after = open('2');
after('2');
assert.ok(!visible);
after('3');
visible.buttons[0].onclick();
after('3');
assert.ok(!visible);
after('4');
assert.ok(visible);
