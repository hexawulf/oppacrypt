'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Model = require('../lib/Model.js');

const ROOT = path.resolve(__dirname, '..');

function shippedQmlFiles() {
  const files = [
    path.join(ROOT, 'Panel.qml'),
    path.join(ROOT, 'Service.qml')
  ];
  const compDir = path.join(ROOT, 'components');
  for (const name of fs.readdirSync(compDir)) {
    if (name.endsWith('.qml')) files.push(path.join(compDir, name));
  }
  return files;
}

test('shipped QML never uses raw Text without PlainText', () => {
  for (const file of shippedQmlFiles()) {
    const base = path.basename(file);
    if (base === 'PlainText.qml') continue;
    const src = fs.readFileSync(file, 'utf8');
    // Match standalone QML element `Text {` (not PlainText { or RichText).
    const matches = src.match(/(^|[^A-Za-z0-9_])Text\s*\{/gm);
    assert.equal(matches, null, `raw Text element found in ${base}; use PlainText instead`);
  }
});

test('shipped QML keeps CLI/policy paths readonly and never calls sudo or test-launcher', () => {
  const serviceSrc = fs.readFileSync(path.join(ROOT, 'Service.qml'), 'utf8');
  assert.match(serviceSrc, /readonly property string cliPath:\s*Model\.CLI_PATH/);
  assert.match(serviceSrc, /readonly property string policyPath:\s*Model\.POLICY_PATH/);

  for (const file of shippedQmlFiles()) {
    const src = fs.readFileSync(file, 'utf8');
    assert.equal(src.includes('test-launcher'), false, `test-launcher referenced in ${file}`);
    assert.equal(/["']sudo["']/.test(src), false, `sudo invoked in ${file}`);
  }
});

test('ShellIpc never exposes password, openVault, or createVault', () => {
  const panelSrc = fs.readFileSync(path.join(ROOT, 'Panel.qml'), 'utf8');
  const ipcIdx = panelSrc.indexOf('ShellIpc');
  assert.ok(ipcIdx >= 0, 'ShellIpc block expected in Panel.qml');
  const ipcBlock = panelSrc.slice(ipcIdx);
  assert.equal(/function\s+(openVault|createVault|unlock)\b/.test(ipcBlock), false);
  assert.equal(/password/i.test(ipcBlock.replace(/\/\/[^\n]*/g, '')), false);
});

test('markup, control chars and bidi overrides are neutralized in labels, paths and stderr', () => {
  const hostileLabel = '<img src="https://example.invalid/t.png">\u202E<b>Vault</b>\x00\x07\n';
  const hostilePath = '/home/alex/vaults/\u202E<script>alert(1)</script>.vc';
  const hostileStderr = 'oppacrypt-cli: \u2066<a href="https://example.invalid">click</a>\x1b[31mfail';

  const cleanLabel = Model.sanitizeText(hostileLabel);
  assert.equal(/[\u0000-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]/.test(cleanLabel), false);

  const safeLabel = Model.neutralizeMarkup(hostileLabel);
  assert.equal(safeLabel.includes('<'), false);
  assert.equal(safeLabel.includes('>'), false);
  assert.ok(safeLabel.includes('&lt;img'));

  const safePath = Model.neutralizeMarkup(hostilePath);
  assert.equal(safePath.includes('<script>'), false);
  assert.equal(safePath.includes('\u202E'), false);

  const mapped = Model.mapExitCode('open', 1, hostileStderr);
  assert.equal(mapped.detail.includes('\u2066'), false);
  assert.equal(mapped.detail.includes('\x1b'), false);
  const safeErr = Model.neutralizeMarkup(mapped.detail);
  assert.equal(safeErr.includes('<a '), false);
});
