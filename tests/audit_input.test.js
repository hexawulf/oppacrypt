'use strict';

// Regression tests for the security audit of 2026-12-21: hostile names and
// paths from settings.json, vaults.json and CLI status output.

const test = require('node:test');
const assert = require('node:assert/strict');

const Model = require('../lib/Model.js');
const CM = require('../lib/Cryptomator.js');

// INJECTION-002: /\/+$/ backtracks on a long run of "/" that is not at the
// end. A crafted settings.json within every cap froze the shell ~1.3 s.
test('path helpers stay linear on long runs of slashes', () => {
  const hostile = '/home/alex/' + '/'.repeat(20000) + 'x';
  const t0 = process.hrtime.bigint();
  for (let i = 0; i < 5; i++) {
    CM.normalizePath(hostile);
    CM.lastPathSegment(hostile);
    Model.deriveVaultName(hostile);
  }
  const ms = Number(process.hrtime.bigint() - t0) / 1e6;
  // The regex took seconds here; the loop takes a few milliseconds.
  assert.ok(ms < 500, 'path helpers took ' + ms.toFixed(0) + ' ms');
});

test('path helpers still trim trailing slashes', () => {
  assert.equal(CM.normalizePath('/a/b///'), '/a/b');
  assert.equal(CM.normalizePath('///'), '/');
  assert.equal(CM.normalizePath(''), '');
  assert.equal(CM.lastPathSegment('/a/vault//'), 'vault');
  assert.equal(CM.lastPathSegment('//'), '');
  assert.equal(Model.deriveVaultName('/home/alex/keys.vc/'), 'keys');
  assert.equal(Model.deriveVaultName('/'), '');
  assert.equal(Model.configPathForEnv('/x/cfg//', '/home/alex'), '/x/cfg/oppacrypt/vaults.json');
  assert.equal(Model.configPathForEnv('', '/home/alex//'), '/home/alex/.config/oppacrypt/vaults.json');
});

const OBJECT_KEYS = ['constructor', 'toString', 'valueOf', 'hasOwnProperty', '__proto__'];

function openVault(name) {
  return { name: name, vault: '/home/alex/' + name + '.vc', mountpoint: '/home/alex/Oppacrypt/' + name,
    mapping: 'oppacrypt-' + name, fs: 'exfat', readOnly: false, uid: 1000 };
}

// INJECTION-003: names were keys of plain {} maps, so "constructor" matched
// Object.prototype.constructor.
test('mergeRows: a closed vault named like an Object key keeps its own name', () => {
  for (const key of OBJECT_KEYS) {
    if (key === '__proto__') continue; // not a valid vault name stem
    const vaultPath = '/home/alex/' + key + '.hc';
    // The CLI reports the closed vault by name; nothing is open.
    const rows = Model.mergeRows([{ path: vaultPath, label: '', readOnly: false }],
      { open: [], vaults: [{ path: vaultPath, state: 'closed', name: key }] }, 1000);
    assert.equal(rows.length, 1);
    assert.equal(rows[0].name, key, key + ' became ' + rows[0].name);
    assert.equal(rows[0].state, 'closed');
    assert.equal(rows[0].canOpen, true);
  }
});

test('mergeRows: an open untracked vault named like an Object key is listed', () => {
  for (const key of ['constructor', 'toString', 'valueOf', 'hasOwnProperty']) {
    const rows = Model.mergeRows([], { open: [openVault(key)], vaults: [] }, 1000);
    assert.equal(rows.length, 1, key + ' was hidden');
    assert.equal(rows[0].name, key);
    assert.equal(rows[0].state, 'open');
  }
});

test('parseSettingsJson: duplicate "__proto__" ids are de-duplicated', () => {
  const settings = JSON.stringify({ directories: [
    { id: '__proto__', path: '/home/alex/one', displayName: 'One' },
    { id: '__proto__', path: '/home/alex/two', displayName: 'Two' },
    { id: 'constructor', path: '/home/alex/three', displayName: 'Three' }
  ] });
  const res = CM.parseSettingsJson(settings);
  assert.equal(res.ok, true);
  assert.deepEqual(res.vaults.map((v) => v.id), ['__proto__', 'constructor']);
});

test('Cryptomator mergeRows: an Object key as vault id gets no inherited label', () => {
  const parsed = CM.parseSettingsJson(JSON.stringify({ directories: [
    { id: 'constructor', path: '/home/alex/vaultc', displayName: 'Vault C' }
  ] }));
  assert.equal(parsed.ok, true);
  const rows = CM.mergeRows(parsed.vaults, {}, [], false, [], '/home/alex');
  assert.equal(rows.length, 1);
  assert.equal(typeof rows[0].label, 'string');
  assert.equal(rows[0].label, 'Vault C');
});
