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
    path.join(ROOT, 'Service.qml'),
    path.join(ROOT, 'Job.qml'),
    path.join(ROOT, 'FileSizeProbe.qml'),
    path.join(ROOT, 'FilePicker.qml')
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

// The Omarchy plugin marketplace reads the README and the shipped code and
// refuses downloads that run without a check.
test('install commands never run an unchecked download', () => {
  const readme = fs.readFileSync(path.join(ROOT, 'README.md'), 'utf8');
  const model = fs.readFileSync(path.join(ROOT, 'lib/Model.js'), 'utf8');
  for (const text of [readme, model]) {
    assert.equal(/(curl|wget)[^\n]*\|\s*(sudo\s+|env\s+|\w+=\S+\s+)*(\/\S*\/)?(ba|da|z)?sh\b/.test(text), false);
  }
  const cmd = Model.INSTALL_COMMAND;
  assert.match(cmd, /oppacrypt-cli\/[0-9a-f]{40}\/install\.sh && echo "[0-9a-f]{64} {2}install\.sh" \| sha256sum -c - && /);
  // SHA256SUMS lies in the same release as the binary, so it proves nothing
  // about a changed release: the command must name the binaries itself.
  const pins = cmd.match(/ sh install\.sh --version \d+\.\d+\.\d+ --sha256-amd64 ([0-9a-f]{64}) --sha256-arm64 ([0-9a-f]{64})\)$/);
  assert.ok(pins, 'the command does not fix the checksum of the binary for each CPU');
  assert.notEqual(pins[1], pins[2]);
  const version = cmd.match(/--version (\d+\.\d+\.\d+)/)[1];
  assert.ok(Model.compareSemver(version, Model.MIN_CLI_VERSION) >= 0);
  assert.ok(readme.includes(cmd), 'README and setup card show different commands');
});

test('a missing policy is installed from the CLI on disk, without a download', () => {
  const cmd = Model.setupState(true, '9.9.9', false).command;
  assert.equal(/curl|wget|https?:/.test(cmd), false);
  assert.ok(cmd.startsWith(Model.CLI_PATH + ' polkit-policy | sudo install '));
  assert.ok(cmd.endsWith(' /dev/stdin ' + Model.POLICY_PATH + ' && sudo systemctl reload polkit'));
});

// The shell loads service and widget at the same time. An inline component in
// the file they share then breaks the widget (tests/e2e/real-shell.sh).
test('Service.qml declares no inline component', () => {
  const src = fs.readFileSync(path.join(ROOT, 'Service.qml'), 'utf8');
  assert.equal(/^\s*component\s+\w+\s*:/m.test(src), false);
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

// W3.3: saves must not use predictable temp names (".tmp.$$" was guessable and
// allowed symlink attacks in a shared directory) and must use mktemp instead.
test('saves use mktemp, never the predictable .tmp.$$ name', () => {
  for (const rel of ['Service.qml', 'CryptomatorBackend.qml']) {
    const src = fs.readFileSync(path.join(ROOT, rel), 'utf8');
    assert.equal(src.includes('.tmp.$$'), false, `predictable temp name left in ${rel}`);
    assert.equal(src.includes('$$'), false, `PID-based temp name left in ${rel}`);
    assert.ok(src.includes('mktemp'), `mktemp missing in ${rel}`);
  }
});

// W3.3: the Cryptomator labels payload must travel on stdin, not in argv
// (argv is visible in the process list to every user on the machine).
test('labels save payload is not passed as an argv element', () => {
  const src = fs.readFileSync(path.join(ROOT, 'CryptomatorBackend.qml'), 'utf8');
  const m = src.match(/saveLabelsProc\.command\s*=\s*\[([\s\S]*?)\]/);
  assert.ok(m, 'saveLabelsProc.command assignment not found');
  const argvBlock = m[1];
  assert.ok(!/payload/.test(argvBlock), 'payload still referenced in the save argv');
});
