'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const CM = require('../lib/Cryptomator.js');

test('utf8ByteLength, sanitizeText, shortenPathMiddle, path helpers', () => {
  assert.equal(CM.utf8ByteLength(null), 0);
  assert.equal(CM.utf8ByteLength('abc'), 3);
  assert.equal(CM.utf8ByteLength('äöü'), 6);
  assert.equal(CM.utf8ByteLength('中文'), 6);
  assert.equal(CM.utf8ByteLength('🔐'), 4);
  assert.equal(CM.utf8ByteLength('\uD800a'), 4);

  assert.equal(CM.sanitizeText(null), '');
  assert.equal(CM.sanitizeText(undefined), '');
  assert.equal(CM.sanitizeText('  <b>a\x00\x07\n\t\x7f\u0085</b>\u202E\u2066\u200F  '), '<b>a </b>');

  assert.equal(CM.shortenPathMiddle('/home/alex/v', 40), '/home/alex/v');
  const longP = '/home/alex/Documents/very/deep/folder/structure/cryptomator-vault';
  assert.equal(CM.shortenPathMiddle(longP, 28).length, 28);
  assert.equal(CM.shortenPathMiddle(longP, 4).length, 40);

  assert.equal(CM.isValidAbsolutePath('/a'), true);
  assert.equal(CM.isValidAbsolutePath('/'), false);
  assert.equal(CM.isValidAbsolutePath('rel'), false);
  assert.equal(CM.isValidAbsolutePath('/a\nb'), false);
  assert.equal(CM.isValidAbsolutePath('/' + 'a'.repeat(4097)), false);
  assert.equal(CM.isValidAbsolutePath(null), false);

  assert.equal(CM.normalizePath('/home/alex///'), '/home/alex');
  assert.equal(CM.normalizePath('///'), '/');
  assert.equal(CM.normalizePath(''), '');

  assert.equal(CM.hasTraversalSegment('/home/alex/../etc'), true);
  assert.equal(CM.hasTraversalSegment('/home/alex/..hidden'), false);
  assert.equal(CM.hasTraversalSegment(null), true);

  assert.equal(CM.lastPathSegment('/home/alex/vault/'), 'vault');
  assert.equal(CM.lastPathSegment('///'), '');
  assert.equal(CM.lastPathSegment('bare'), 'bare');
  assert.equal(CM.lastPathSegment(''), '');

  assert.deepEqual(CM.settingsPathsForHome('/home/alex/'), [
    '/home/alex/.config/Cryptomator/settings.json',
    '/home/alex/.Cryptomator/settings.json'
  ]);
  assert.deepEqual(CM.settingsPathsForHome('rel'), []);
  assert.deepEqual(CM.settingsPathsForHome(null), []);

  assert.equal(CM.labelsPathForEnv('/home/alex/.xdg/', '/home/alex'), '/home/alex/.xdg/oppacrypt/cryptomator.json');
  assert.equal(CM.labelsPathForEnv('', '/home/alex/'), '/home/alex/.config/oppacrypt/cryptomator.json');
  assert.equal(CM.labelsPathForEnv('', ''), '');
});

test('computeMountName and expectedMountPoint handle odd, blank, traversal and custom paths', () => {
  // Verified against real Cryptomator 1.19.7
  assert.equal(CM.computeMountName('<b>a & b:</b>  "x"/y', '/home/alex/v'), '_b_a & b_b_ _x_y');
  assert.equal(CM.computeMountName('octest-one', '/home/alex/octest-one'), 'octest-one');
  assert.equal(CM.computeMountName('octest two', '/home/alex/octest two'), 'octest two');
  assert.equal(CM.computeMountName('', '/home/alex/vaults/fallback-name/'), 'fallback-name');
  assert.equal(CM.computeMountName('   ', '/home/alex/v'), '_');
  assert.equal(CM.computeMountName('.', '/home/alex/v'), '_');
  assert.equal(CM.computeMountName('..', '/home/alex/v'), '_');
  assert.equal(CM.computeMountName('\t\n  ', '/home/alex/v'), '_');
  assert.equal(CM.computeMountName('a\x00\x1fb', '/home/alex/v'), 'a_b');
  assert.equal(CM.computeMountName('a\t\n  b', '/home/alex/v'), 'a b');

  // Default mountPoint inside HOME
  assert.equal(
    CM.expectedMountPoint({ displayName: 'octest two', path: '/home/alex/octest two', mountPoint: '' }, '/home/alex'),
    '/home/alex/.local/share/Cryptomator/mnt/octest two'
  );
  // Explicit custom mountPoint (including outside home)
  assert.equal(
    CM.expectedMountPoint({ displayName: 'work', path: '/home/alex/work', mountPoint: '/mnt/custom-vault/' }, '/home/alex'),
    '/mnt/custom-vault'
  );
  // Hostile mountPoint with traversal or root rejected
  assert.equal(
    CM.expectedMountPoint({ displayName: 'work', path: '/home/alex/work', mountPoint: '/home/alex/../../etc' }, '/home/alex'),
    ''
  );
  assert.equal(
    CM.expectedMountPoint({ displayName: 'work', path: '/home/alex/work', mountPoint: '/' }, '/home/alex'),
    ''
  );
  assert.equal(CM.expectedMountPoint(null, '/home/alex'), '');
  assert.equal(CM.expectedMountPoint({ displayName: 'w', path: '/home/alex/w', mountPoint: '' }, ''), '');
});

test('parseSettingsJson accepts valid entries, ignores unknown keys and skips hostile/duplicate entries', () => {
  const settings = JSON.stringify({
    showTrayIcon: true,
    useKeychain: false,
    futureField: { nested: [1, 2, 3] },
    directories: [
      {
        id: 'aaaa_1111-zz',
        path: '/home/alex/vaults/personal/',
        displayName: 'Personal',
        actionAfterUnlock: 'IGNORE',
        mountFlags: '--ro'
      },
      // Duplicate id -> skipped
      { id: 'aaaa_1111-zz', path: '/home/alex/vaults/dup-id', displayName: 'DupId' },
      // Duplicate path -> skipped
      { id: 'bbbbbbbbbbbb', path: '/home/alex/vaults/personal', displayName: 'DupPath' },
      // Missing displayName -> derived from path
      { id: 'cccccccccccc', path: '/home/alex/vaults/derived-name' },
      // Custom mountPoint outside home -> accepted (still gated by fuse.fuse-nio-adapter at open time)
      { id: 'dddddddddddd', path: '/home/alex/vaults/ext', displayName: 'Ext', mountPoint: '/mnt/ext-vault' },
      // Bad entries skipped without aborting good ones
      null,
      [],
      { id: '../evil', path: '/home/alex/vaults/x' },
      { id: 'e'.repeat(65), path: '/home/alex/vaults/x' },
      { id: 'badpath1', path: 'relative/path' },
      { id: 'badpath2', path: '/home/alex/../etc/passwd' },
      { id: 'badpath3', path: '/' },
      { id: 'badname1', path: '/home/alex/vaults/bn1', displayName: 123 },
      { id: 'badname2', path: '/home/alex/vaults/bn2', displayName: 'x'.repeat(256) },
      { id: 'badmp1', path: '/home/alex/vaults/bmp1', mountPoint: 42 },
      { id: 'badmp2', path: '/home/alex/vaults/bmp2', mountPoint: 'rel/mp' },
      { id: 'badmp3', path: '/home/alex/vaults/bmp3', mountPoint: '/home/alex/../../etc' },
      { id: 'badmp4', path: '/home/alex/vaults/bmp4', mountPoint: '/' },
      // Hostile markup + bidi + control chars in displayName: kept verbatim in menuName, sanitized in mergeRows
      { id: 'hostile01', path: '/home/alex/vaults/hostile', displayName: '<b>a & b:</b>\u202E "x"/y' }
    ]
  });

  const res = CM.parseSettingsJson(settings);
  assert.equal(res.ok, true);
  assert.equal(res.reason, '');
  assert.equal(res.vaults.length, 4);
  assert.equal(res.vaults[0].id, 'aaaa_1111-zz');
  assert.equal(res.vaults[0].path, '/home/alex/vaults/personal');
  assert.equal(res.vaults[0].menuName, 'Personal');
  assert.equal(res.vaults[1].menuName, 'derived-name');
  assert.equal(res.vaults[2].mountPoint, '/mnt/ext-vault');
  assert.equal(res.vaults[3].menuName, '<b>a & b:</b>\u202E "x"/y');

  // Cap at 64 vaults
  const many = Array.from({ length: 70 }, (_, i) => ({
    id: `v_${i}`,
    path: `/home/alex/vaults/v${i}`,
    displayName: `Vault ${i}`
  }));
  const capRes = CM.parseSettingsJson(JSON.stringify({ directories: many }));
  assert.equal(capRes.ok, true);
  assert.equal(capRes.vaults.length, 64);

  // Broken / oversized / malformed inputs never throw
  assert.equal(CM.parseSettingsJson(null).ok, false);
  assert.equal(CM.parseSettingsJson('x'.repeat(CM.MAX_SETTINGS_BYTES + 1)).ok, false);
  assert.equal(CM.parseSettingsJson('{bad json').ok, false);
  assert.equal(CM.parseSettingsJson('[]').ok, false);
  assert.equal(CM.parseSettingsJson('{"directories":"nope"}').ok, false);
});

test('parseMountInfo decodes octal escapes and accepts only fuse.fuse-nio-adapter', () => {
  assert.equal(CM.decodeMountInfoPath(null), '');
  assert.equal(CM.decodeMountInfoPath('/mnt/a\\040b\\011c\\012d\\134e'), '/mnt/a b\tc\nd\\e');
  // Literal \040 is encoded as \134040 in mountinfo; must decode in one pass to \040, NOT space!
  assert.equal(CM.decodeMountInfoPath('/mnt/lit\\134040end'), '/mnt/lit\\040end');

  const mountinfo = [
    '29 1 0:25 / / rw,relatime shared:1 - ext4 /dev/nvme0n1p2 rw',
    '88 29 0:48 / /home/alex/.local/share/Cryptomator/mnt/octest\\040two rw,nosuid,nodev shared:42 - fuse.fuse-nio-adapter /dev/fuse rw',
    '89 29 0:49 / /home/alex/.local/share/Cryptomator/mnt/octest\\040two rw,nosuid,nodev - fuse.fuse-nio-adapter /dev/fuse rw',
    '90 29 0:50 / /home/alex/.local/share/Cryptomator/mnt/other rw - fuse.gvfsd-fuse gvfsd-fuse rw',
    '91 29 0:51 / /mnt/custom\\040vault rw,nosuid - fuse.fuse-nio-adapter /dev/fuse rw',
    '92 29 0:52 / / rw - fuse.fuse-nio-adapter /dev/fuse rw',
    '93 29 0:53 / /mnt/bad\\012newline rw - fuse.fuse-nio-adapter /dev/fuse rw',
    '94 29 0:54 / /etc rw - ext4 /dev/sda1 rw',
    'short line',
    '1 2 3 4 /mnt/nodash rw fuse.fuse-nio-adapter /dev/fuse',
    ''
  ].join('\n');

  const mounts = CM.parseMountInfo(mountinfo);
  assert.deepEqual(mounts, [
    '/home/alex/.local/share/Cryptomator/mnt/octest two',
    '/mnt/custom vault'
  ]);
  assert.deepEqual(CM.parseMountInfo(''), []);
  assert.deepEqual(CM.parseMountInfo(null), []);
});

test('menu matching handles "* x" beside "x", duplicate names, states and click safety', () => {
  const vaults = [
    { id: 'v_x', path: '/home/alex/x', displayName: 'x', menuName: 'x', mountPoint: '' },
    { id: 'v_star_x', path: '/home/alex/star-x', displayName: '* x', menuName: '* x', mountPoint: '' }
  ];

  // Case 1: both locked
  const menuBothLocked = [
    { text: 'Show', children: [] },
    { text: 'Preferences', children: [] },
    { text: '', isSeparator: true, children: [] },
    { text: 'x', hasChildren: true, children: ['Unlock'] },
    { text: '* x', hasChildren: true, children: ['Unlock'] },
    { text: '', isSeparator: true, children: [] },
    { text: 'Lock All', children: [] },
    { text: 'Quit', children: [] }
  ];
  let rows = CM.mergeRows(vaults, {}, menuBothLocked, true, [], '/home/alex');
  assert.equal(rows[0].state, 'locked');
  assert.equal(rows[1].state, 'locked');
  assert.deepEqual(CM.findMenuAction(menuBothLocked, 'x', 'unlock', false), { ok: true, entryIndex: 3, childIndex: 0 });
  assert.deepEqual(CM.findMenuAction(menuBothLocked, '* x', 'unlock', false), { ok: true, entryIndex: 4, childIndex: 0 });
  assert.equal(CM.findMenuAction(menuBothLocked, 'x', 'lock', false).ok, false);

  // Case 2: "x" unlocked, "* x" locked — BOTH have text "* x", distinguished by child count (2 vs 1)!
  const menuXOpen = [
    { text: 'Show', children: [] },
    { text: '', isSeparator: true, children: [] },
    { text: '* x', hasChildren: true, children: ['Lock', 'Reveal'] },
    { text: '* x', hasChildren: true, children: ['Unlock'] },
    { text: '', isSeparator: true, children: [] },
    { text: 'Quit', children: [] }
  ];
  rows = CM.mergeRows(vaults, {}, menuXOpen, true, ['/home/alex/.local/share/Cryptomator/mnt/x'], '/home/alex');
  assert.equal(rows[0].state, 'open');
  assert.equal(rows[0].canClose, true);
  assert.equal(rows[0].canOpenFolder, true);
  assert.equal(rows[1].state, 'locked');
  assert.equal(rows[1].canOpen, true);
  assert.deepEqual(CM.findMenuAction(menuXOpen, 'x', 'lock', false), { ok: true, entryIndex: 2, childIndex: 0 });
  assert.deepEqual(CM.findMenuAction(menuXOpen, '* x', 'unlock', false), { ok: true, entryIndex: 3, childIndex: 0 });

  // Case 3: "x" locked, "* x" unlocked -> "* * x" (2 children)
  const menuStarOpen = [
    { text: 'x', hasChildren: true, children: ['Unlock'] },
    { text: '* * x', hasChildren: true, children: ['Lock', 'Reveal'] }
  ];
  rows = CM.mergeRows(vaults, {}, menuStarOpen, true, [], '/home/alex');
  assert.equal(rows[0].state, 'locked');
  assert.equal(rows[1].state, 'open');
  assert.equal(rows[1].canOpenFolder, false); // WebDAV or not mounted as fuse.fuse-nio-adapter
  assert.deepEqual(CM.findMenuAction(menuStarOpen, '* x', 'lock', false), { ok: true, entryIndex: 1, childIndex: 0 });

  // Case 4: both unlocked
  const menuBothOpen = [
    { text: '* x', hasChildren: true, children: ['Lock', 'Reveal'] },
    { text: '* * x', hasChildren: true, children: ['Lock', 'Reveal'] }
  ];
  rows = CM.mergeRows(vaults, {}, menuBothOpen, true, [], '/home/alex');
  assert.equal(rows[0].state, 'open');
  assert.equal(rows[1].state, 'open');

  // Case 5: attention (0 children) — never clickable via findMenuAction
  const menuAttention = [
    { text: 'x', hasChildren: false, children: [] },
    { text: '* x', hasChildren: false, children: [] }
  ];
  rows = CM.mergeRows(vaults, {}, menuAttention, true, [], '/home/alex');
  assert.equal(rows[0].state, 'attention');
  assert.equal(rows[0].canShowInApp, true);
  assert.equal(rows[1].state, 'attention');
  assert.equal(CM.findMenuAction(menuAttention, 'x', 'unlock', false).ok, false);
  assert.equal(CM.findMenuAction(menuAttention, 'x', 'lock', false).ok, false);

  // Case 6: top-level entries (Show, Preferences, Lock All, Quit) never return an action
  assert.equal(CM.findMenuAction(menuBothLocked, 'Quit', 'unlock', false).ok, false);
  assert.equal(CM.findMenuAction(menuBothLocked, 'Lock All', 'lock', false).ok, false);
  assert.equal(CM.findMenuAction([], 'x', 'unlock', false).ok, false);
  assert.equal(CM.findMenuAction(menuBothLocked, 'x', 'unlock', true).ok, false);
  assert.deepEqual(CM.findMenuCandidates(null, 'x'), []);
  assert.deepEqual(CM.findMenuCandidates(menuBothLocked, ''), []);
});

test('duplicate names, missing menu entries, unusable tray and mountPoint outside home', () => {
  const dupVaults = [
    { id: 'd1', path: '/home/alex/a/Shared', displayName: 'Shared', menuName: 'Shared', mountPoint: '' },
    { id: 'd2', path: '/home/alex/b/Shared', displayName: 'Shared', menuName: 'Shared', mountPoint: '' },
    { id: 'm1', path: '/home/alex/MissingFromMenu', displayName: 'MissingFromMenu', menuName: 'MissingFromMenu', mountPoint: '' },
    { id: 'ext1', path: '/home/alex/ExtVault', displayName: 'ExtVault', menuName: 'ExtVault', mountPoint: '/etc' }
  ];
  const menu = [
    { text: 'Shared', hasChildren: true, children: ['Unlock'] },
    { text: '* Shared', hasChildren: true, children: ['Lock', 'Reveal'] },
    { text: '* ExtVault', hasChildren: true, children: ['Lock', 'Reveal'] }
  ];

  // With usable tray
  const rows = CM.mergeRows(dupVaults, { ext1: 'Custom Ext' }, menu, true, ['/home/alex/.local/share/Cryptomator/mnt/other'], '/home/alex');
  assert.equal(rows[0].state, 'unknown');
  assert.equal(rows[0].duplicateName, true);
  assert.equal(rows[0].unknownReason, 'duplicate');
  assert.equal(rows[1].state, 'unknown');
  assert.equal(rows[1].duplicateName, true);
  assert.equal(rows[2].state, 'unknown');
  assert.equal(rows[2].unknownReason, 'missing');
  // ExtVault has mountPoint /etc, which is NOT in fuse.fuse-nio-adapter mounts -> canOpenFolder MUST be false!
  assert.equal(rows[3].state, 'open');
  assert.equal(rows[3].label, 'Custom Ext');
  assert.equal(rows[3].canOpenFolder, false);
  assert.equal(rows[3].mountpoint, '');

  // Menu has two entries for one vault in settings -> unknown duplicate
  const singleVault = [{ id: 's1', path: '/home/alex/s1', displayName: 'TwoInMenu', menuName: 'TwoInMenu', mountPoint: '' }];
  const dupMenu = [
    { text: 'TwoInMenu', hasChildren: true, children: ['Unlock'] },
    { text: '* TwoInMenu', hasChildren: true, children: ['Lock', 'Reveal'] }
  ];
  const dupMenuRows = CM.mergeRows(singleVault, {}, dupMenu, true, [], '/home/alex');
  assert.equal(dupMenuRows[0].state, 'unknown');
  assert.equal(dupMenuRows[0].duplicateName, true);
  assert.equal(CM.findMenuAction(dupMenu, 'TwoInMenu', 'lock', false).ok, false);

  // Unusable tray (no item / two items / empty menu) -> mount table decides open-nolock vs locked
  const noTrayRows = CM.mergeRows(
    [
      { id: 'v1', path: '/home/alex/v1', displayName: 'One', menuName: 'One', mountPoint: '' },
      { id: 'v2', path: '/home/alex/v2', displayName: 'Two', menuName: 'Two', mountPoint: '' }
    ],
    {},
    [],
    false,
    ['/home/alex/.local/share/Cryptomator/mnt/One'],
    '/home/alex'
  );
  assert.equal(noTrayRows[0].state, 'open-nolock');
  assert.equal(noTrayRows[0].isOpen, true);
  assert.equal(noTrayRows[0].canClose, false);
  assert.equal(noTrayRows[0].canShowInApp, true);
  assert.equal(noTrayRows[0].canOpenFolder, true);
  assert.equal(noTrayRows[1].state, 'locked');
  assert.equal(noTrayRows[1].isOpen, false);
  assert.equal(noTrayRows[1].canOpen, true);

  // Invalid inputs to mergeRows
  assert.deepEqual(CM.mergeRows(null, null, null, false, null, ''), []);
  assert.deepEqual(CM.mergeRows([null, { id: '../bad', path: '/a' }], {}, [], false, [], '/home/alex'), []);
});

test('parseLabelsJson, serializeLabelsJson and validateLabelInput enforce §2.3 bounds', () => {
  const valid = JSON.stringify({
    version: 1,
    labels: {
      'aaaaaaaaaaaa': 'Personal\u202E Vault',
      'bbbbbbbbbbbb': '   '
    }
  });
  const parsed = CM.parseLabelsJson(valid);
  assert.equal(parsed.ok, true);
  assert.deepEqual(parsed.labels, { 'aaaaaaaaaaaa': 'Personal Vault' });

  const ser = CM.serializeLabelsJson({
    'bbbbbbbbbbbb': 'Work',
    'aaaaaaaaaaaa': 'Home',
    '../bad': 'Ignored',
    'cccccccccccc': 123,
    'dddddddddddd': '   '
  });
  const parsed2 = CM.parseLabelsJson(ser);
  assert.equal(parsed2.ok, true);
  assert.deepEqual(parsed2.labels, { 'aaaaaaaaaaaa': 'Home', 'bbbbbbbbbbbb': 'Work' });
  assert.equal(CM.serializeLabelsJson(null), '{\n  "version": 1,\n  "labels": {}\n}\n');

  // Rejection cases
  assert.equal(CM.parseLabelsJson(123).ok, false);
  assert.equal(CM.parseLabelsJson('x'.repeat(CM.MAX_LABELS_BYTES + 1)).ok, false);
  assert.equal(CM.parseLabelsJson('{bad').ok, false);
  assert.equal(CM.parseLabelsJson('[]').ok, false);
  assert.equal(CM.parseLabelsJson('{"version":1,"labels":{},"extra":1}').ok, false);
  assert.equal(CM.parseLabelsJson('{"version":2,"labels":{}}').ok, false);
  assert.equal(CM.parseLabelsJson('{"version":1,"labels":[]}').ok, false);
  assert.equal(CM.parseLabelsJson('{"version":1,"labels":{"../bad":"x"}}').ok, false);
  assert.equal(CM.parseLabelsJson('{"version":1,"labels":{"ok":123}}').ok, false);
  assert.equal(CM.parseLabelsJson(JSON.stringify({ version: 1, labels: { ok: 'a'.repeat(65) } })).ok, false);
  const tooMany = {};
  for (let i = 0; i < 65; i++) tooMany[`v_${i}`] = `L${i}`;
  assert.equal(CM.parseLabelsJson(JSON.stringify({ version: 1, labels: tooMany })).ok, false);

  // validateLabelInput
  assert.deepEqual(CM.validateLabelInput('  My\u202E Vault  '), { ok: true, errorKey: '', label: 'My Vault' });
  assert.deepEqual(CM.validateLabelInput(''), { ok: true, errorKey: '', label: '' });
  assert.deepEqual(CM.validateLabelInput(null), { ok: true, errorKey: '', label: '' });
  assert.equal(CM.validateLabelInput('a'.repeat(65)).errorKey, 'validation.labelTooLong');
});

test('computeMountName treats every Unicode space as Cryptomator does', () => {
  // The list comes from CharMatcher.whitespace() in the Guava that Cryptomator 1.19.7 ships.
  const spaces = '\u0009\u000a\u000b\u000c\u000d\u0020\u0085\u00a0\u1680\u2000\u2001\u2002\u2003\u2004' +
    '\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000';
  for (const ch of spaces) {
    assert.equal(CM.computeMountName(`a${ch}${ch}b`, '/v'), 'a b', ch.codePointAt(0).toString(16));
  }
  assert.equal(CM.computeMountName('報稅\u3000資料', '/v'), '報稅 資料');
  assert.equal(CM.computeMountName('a\ufeffb', '/v'), 'a\ufeffb');
});

test('describeMenuEntry copies a live entry and survives half-built ones', () => {
  const entry = { modelData: { text: '* a', hasChildren: true }, sub: { children: { values: [{ text: 'Lock' }, null, {}] } } };
  assert.deepEqual(CM.describeMenuEntry(entry), { text: '* a', isSeparator: false, hasChildren: true, children: ['Lock', '', ''] });
  assert.deepEqual(CM.describeMenuEntry({ modelData: { isSeparator: true } }), { text: '', isSeparator: true, hasChildren: false, children: [] });
  assert.equal(CM.describeMenuEntry({ modelData: null }), null);
  assert.equal(CM.describeMenuEntry(null), null);
});

test('a name that appears twice in the menu is never clicked', () => {
  const menu = [
    { text: '* a', isSeparator: false, hasChildren: true, children: ['Lock', 'Reveal'] },
    { text: 'a', isSeparator: false, hasChildren: true, children: ['Unlock'] },
  ];
  assert.equal(CM.findMenuAction(menu, 'a', 'lock', false).ok, false);
  assert.equal(CM.findMenuAction(menu.slice().reverse(), 'a', 'unlock', false).ok, false);
  assert.equal(CM.findMenuAction(menu.slice(0, 1), 'a', 'lock', false).ok, true);
});

test('valid settings above the size limit are refused', () => {
  const json = JSON.stringify({ directories: [{ id: 'a', path: '/home/alex/a', displayName: 'a' }] });
  assert.equal(CM.parseSettingsJson(json).ok, true);
  const res = CM.parseSettingsJson(json + ' '.repeat(CM.MAX_SETTINGS_BYTES));
  assert.equal(res.ok, false);
  assert.match(res.reason, /limit/);
});
