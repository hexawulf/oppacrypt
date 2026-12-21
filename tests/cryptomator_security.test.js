'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..');

const NEW_CRYPTOMATOR_FILES = [
  'CryptomatorBackend.qml',
  'lib/Cryptomator.js',
  'components/CryptomatorRow.qml',
  'components/LabelForm.qml'
];

test('Cryptomator files contain no password field, no secret, and no forbidden binaries', () => {
  for (const rel of NEW_CRYPTOMATOR_FILES) {
    const src = fs.readFileSync(path.join(ROOT, rel), 'utf8');
    // Strip comments for identifier checks.
    const code = src.replace(/\/\/[^\n]*/g, '');

    // Since 1.3.0 the labels save payload travels on stdin (it was visible in
    // the process list as an argv element). That is confined to saveLabelsProc
    // in CryptomatorBackend.qml; every other Cryptomator file stays stdin-free,
    // and no password or secret may ever touch that pipe (labels are plain
    // display names, validated by validateLabelInput).
    if (rel !== 'CryptomatorBackend.qml') {
      assert.equal(/\bstdin\b|stdinEnabled/i.test(code), false, `stdin referenced in ${rel}`);
    }
    assert.equal(/\bpassword\b|\b_secret\b/i.test(code), false, `password/secret referenced in ${rel}`);
    assert.equal(/cryptomator-cli|fusermount|\bpkexec\b|\bsudo\b/i.test(code), false, `forbidden tool referenced in ${rel}`);
    if (rel.endsWith('.qml')) {
      const rawText = src.match(/(^|[^A-Za-z0-9_])Text\s*\{/gm);
      assert.equal(rawText, null, `raw Text element found in ${rel}; use PlainText instead`);
    }
  }

  // In CryptomatorBackend.qml, stdin may appear only inside the saveLabelsProc
  // Job block. Job blocks are indented with two spaces, so the block runs from
  // the "  Job {" line before "id: saveLabelsProc" to the next "  }" line.
  const lines = fs.readFileSync(path.join(ROOT, 'CryptomatorBackend.qml'), 'utf8')
    .replace(/\/\/[^\n]*/g, '').split('\n');
  const idLine = lines.findIndex(l => l.includes('id: saveLabelsProc'));
  assert.ok(idLine !== -1, 'saveLabelsProc block not found');
  let startLine = -1;
  for (let i = idLine; i >= 0; i--) {
    if (lines[i] === '  Job {') { startLine = i; break; }
  }
  assert.ok(startLine !== -1, 'saveLabelsProc Job block start not found');
  let endLine = -1;
  for (let i = idLine; i < lines.length; i++) {
    if (lines[i] === '  }') { endLine = i; break; }
  }
  assert.ok(endLine !== -1, 'saveLabelsProc Job block end not found');
  const outside = lines.slice(0, startLine).concat(lines.slice(endLine + 1)).join('\n');
  assert.equal(/\bstdin\b|stdinEnabled/i.test(outside), false, 'stdin used outside the labels save in CryptomatorBackend.qml');
});
