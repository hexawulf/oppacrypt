'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const I18N_DIR = path.resolve(__dirname, '../i18n');

test('German and Traditional Chinese use Cryptomator terminology for lock and unlock', () => {
  const de = JSON.parse(fs.readFileSync(path.join(I18N_DIR, 'de.json'), 'utf8'));
  const zh = JSON.parse(fs.readFileSync(path.join(I18N_DIR, 'zh-TW.json'), 'utf8'));

  assert.equal(de['cryptomator.action.lock'], 'Sperren');
  assert.equal(de['cryptomator.action.unlock'], 'Entsperren');
  assert.equal(zh['cryptomator.action.lock'], '鎖定');
  assert.equal(zh['cryptomator.action.unlock'], '解鎖');
});
