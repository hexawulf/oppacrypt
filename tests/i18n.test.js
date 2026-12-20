'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const I18N_DIR = path.resolve(__dirname, '../i18n');

function placeholders(str) {
  return (String(str).match(/%\d+/g) || []).sort();
}

test('i18n catalogs (en, de, zh-TW) share exact keys and placeholders', () => {
  const en = JSON.parse(fs.readFileSync(path.join(I18N_DIR, 'en.json'), 'utf8'));
  const enKeys = Object.keys(en).sort();

  for (const locale of ['de', 'zh-TW']) {
    const file = path.join(I18N_DIR, `${locale}.json`);
    const cat = JSON.parse(fs.readFileSync(file, 'utf8'));
    const keys = Object.keys(cat).sort();
    assert.deepEqual(keys, enKeys, `${locale}.json key set differs from en.json`);

    for (const k of enKeys) {
      const enVal = en[k];
      const locVal = cat[k];
      if (typeof enVal === 'string') {
        assert.equal(typeof locVal, 'string', `${locale}.${k} must be a string`);
        assert.ok(locVal.trim().length > 0, `${locale}.${k} must be non-empty`);
        assert.deepEqual(
          placeholders(locVal),
          placeholders(enVal),
          `${locale}.${k} placeholder mismatch`
        );
      } else {
        assert.equal(typeof locVal, 'object', `${locale}.${k} must be a plural object`);
        assert.ok(locVal && typeof locVal.other === 'string', `${locale}.${k} must define "other"`);
        for (const form of Object.keys(locVal)) {
          assert.deepEqual(
            placeholders(locVal[form]),
            placeholders(enVal.other),
            `${locale}.${k}.${form} placeholder mismatch`
          );
        }
      }
    }
  }
});
