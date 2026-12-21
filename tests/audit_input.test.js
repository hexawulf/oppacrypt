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
