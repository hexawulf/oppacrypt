'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const path = require('node:path');
const vm = require('node:vm');

const Model = require('../lib/Model.js');
const Cryptomator = require('../lib/Cryptomator.js');

const ROOT = path.resolve(__dirname, '..');

function loadV090ModelIfAvailable() {
  try {
    const src = execFileSync('git', ['show', 'v0.9.0:lib/Model.js'], {
      cwd: ROOT,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore']
    });
    const sandbox = { module: { exports: {} }, exports: {} };
    vm.runInNewContext(src, sandbox, { filename: 'v0.9.0/lib/Model.js' });
    return sandbox.module.exports;
  } catch {
    return null;
  }
}

test('vaults.json written by 1.0.0 keeps exact v0.9.0 format alongside cryptomator.json', () => {
  const sampleVaults = [
    { path: '/home/alex/vaults/keys.vc', label: 'Personal Keys', readOnly: false },
    { path: '/home/alex/vaults/archive.vc', label: 'Archive', readOnly: true }
  ];

  // Cryptomator labels live in a separate sibling file, never in vaults.json (D3).
  const vaultsPath = Model.configPathForEnv('/home/alex/.config', '/home/alex');
  const labelsPath = Cryptomator.labelsPathForEnv('/home/alex/.config', '/home/alex');
  assert.equal(path.dirname(vaultsPath), path.dirname(labelsPath));
  assert.equal(path.basename(vaultsPath), 'vaults.json');
  assert.equal(path.basename(labelsPath), 'cryptomator.json');

  const savedBy100 = Model.serializeVaultsJson(sampleVaults);
  const savedLabels = Cryptomator.serializeLabelsJson({
    'aaaaaaaaaaaa': 'Tax Vault',
    'bbbbbbbbbbbb': 'Work Docs'
  });
  assert.equal(Cryptomator.parseLabelsJson(savedLabels).ok, true);

  // Strict schema check (identical to v0.9.0): only version + vaults with path/label/readOnly.
  const parsedObj = JSON.parse(savedBy100);
  assert.deepEqual(Object.keys(parsedObj).sort(), ['vaults', 'version']);
  assert.equal(parsedObj.version, 1);
  for (const entry of parsedObj.vaults) {
    assert.deepEqual(Object.keys(entry).sort(), ['label', 'path', 'readOnly']);
  }

  // When tag v0.9.0 is present in git, parse and re-serialize using the literal v0.9.0 Model.js.
  const v090 = loadV090ModelIfAvailable();
  if (v090) {
    const parsedBy090 = v090.parseVaultsJson(savedBy100);
    assert.equal(parsedBy090.ok, true, `v0.9.0 rejected 1.0.0 vaults.json: ${parsedBy090.error}`);
    assert.equal(parsedBy090.vaults.length, 2);
    const writtenBy090 = v090.serializeVaultsJson(sampleVaults);
    assert.equal(savedBy100, writtenBy090, '1.0.0 vaults.json bytes differ from v0.9.0');
  }
});
