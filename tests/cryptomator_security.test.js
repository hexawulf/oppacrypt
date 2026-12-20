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

test('Cryptomator files contain no password field, no stdin, no secret, and no forbidden binaries', () => {
  for (const rel of NEW_CRYPTOMATOR_FILES) {
    const src = fs.readFileSync(path.join(ROOT, rel), 'utf8');
    // Strip comments for identifier checks.
    const code = src.replace(/\/\/[^\n]*/g, '');

    assert.equal(/\bstdin\b|stdinEnabled/i.test(code), false, `stdin referenced in ${rel}`);
    assert.equal(/\bpassword\b|\b_secret\b/i.test(code), false, `password/secret referenced in ${rel}`);
    assert.equal(/cryptomator-cli|fusermount|\bpkexec\b|\bsudo\b/i.test(code), false, `forbidden tool referenced in ${rel}`);
    if (rel.endsWith('.qml')) {
      const rawText = src.match(/(^|[^A-Za-z0-9_])Text\s*\{/gm);
      assert.equal(rawText, null, `raw Text element found in ${rel}; use PlainText instead`);
    }
  }
});
