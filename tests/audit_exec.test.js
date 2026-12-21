'use strict';

// DEPS-001 (security audit 2026-12-21): every program the plugin starts is
// named by absolute path. The shell's PATH can hold user-writable folders
// before /usr/bin, and pkexec receives the vault password on stdin.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const Model = require('../lib/Model.js');
const CM = require('../lib/Cryptomator.js');

const ROOT = path.resolve(__dirname, '..');

// Omarchy's notifier is the one exception: it carries no secret (vault names
// only), and pinning its path would silently drop the lock-time warning on
// an install that keeps it elsewhere.
const BARE_ALLOWED = new Set(['omarchy-notification-send']);

function sourceFiles() {
  const out = [];
  for (const dir of ['.', 'components', 'lib']) {
    for (const f of fs.readdirSync(path.join(ROOT, dir))) {
      if (f.endsWith('.qml') || f.endsWith('.js')) out.push(path.join(dir, f));
    }
  }
  return out;
}

test('every started program is an absolute path or a constant', () => {
  const start = /(?:\bcommand\s*[:=]\s*\[|execDetached\(\[|_launchDetached\(\[)\s*\n?\s*"([^"]*)"/g;
  let checked = 0;
  for (const rel of sourceFiles()) {
    const src = fs.readFileSync(path.join(ROOT, rel), 'utf8');
    let m;
    while ((m = start.exec(src)) !== null) {
      checked += 1;
      const prog = m[1];
      assert.ok(prog.startsWith('/') || BARE_ALLOWED.has(prog),
        `${rel}: "${prog}" is looked up in PATH`);
    }
  }
  assert.ok(checked > 0, 'no literal argv found; the pattern no longer matches the code');
});

test('inline save scripts call their tools by absolute path', () => {
  let scripts = 0;
  for (const rel of ['Service.qml', 'CryptomatorBackend.qml']) {
    const src = fs.readFileSync(path.join(ROOT, rel), 'utf8');
    for (const line of src.split('\n')) {
      if (line.indexOf("'umask 077") === -1) continue;
      scripts += 1;
      const bare = line.match(/(?:'|&&|\|\||\{|\$\()\s*(mkdir|cat|chmod|mv|rm|mktemp)\b/);
      assert.equal(bare, null, `${rel}: bare "${bare && bare[1]}" in the save script`);
    }
  }
  assert.equal(scripts, 2);
});

test('program constants are absolute', () => {
  for (const k of ['PKEXEC_BIN', 'SH_BIN', 'TEST_BIN', 'ID_BIN', 'XDG_OPEN_BIN', 'WL_COPY_BIN', 'TIMEOUT_BIN', 'BASH_BIN', 'HEAD_BIN', 'STAT_BIN']) {
    assert.match(Model[k], /^\/usr\/bin\/[a-z-]+$/, k);
  }
  for (const k of ['SH_BIN', 'TEST_BIN', 'XDG_OPEN_BIN', 'APP_BINARY']) {
    assert.match(CM[k], /^\/usr\/bin\/[a-z-]+$/, k);
  }
  assert.equal(Model.buildCloseArgv('keys')[0], '/usr/bin/pkexec');
  assert.equal(Model.buildOpenArgv('/home/alex/keys.vc', 'keys', false)[0], '/usr/bin/pkexec');
  assert.equal(Model.buildCreateArgv('/home/alex/n.vc', '16M', 'exfat')[0], '/usr/bin/pkexec');
});

test('the close-on-lock switch saves only through omarchy bar set', () => {
  assert.equal(Model.OMARCHY_BAR_BIN, '/usr/bin/omarchy-bar');
  assert.deepEqual(Model.SWITCHABLE_SETTINGS, ['closeOnLock']);
  assert.deepEqual(Model.buildSetSettingArgv('closeOnLock', true),
    ['/usr/bin/timeout', '-s', 'TERM', '-k', '1', '10', '/usr/bin/omarchy-bar', 'set', 'hexawulf.oppacrypt', 'closeOnLock', 'true', '--json']);
  assert.equal(Model.buildSetSettingArgv('closeOnLock', 'yes')[10], 'false');
  for (const k of ['openFolder', 'matchBar', 'id', '', 'closeOnLock --json', '__proto__']) {
    assert.equal(Model.buildSetSettingArgv(k, true), null, k);
  }
});
