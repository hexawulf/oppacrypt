'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const Model = require('../lib/Model.js');

test('utf8ByteLength handles ASCII, multibyte, surrogate pairs and nullish', () => {
  assert.equal(Model.utf8ByteLength(null), 0);
  assert.equal(Model.utf8ByteLength(undefined), 0);
  assert.equal(Model.utf8ByteLength('abc'), 3);
  assert.equal(Model.utf8ByteLength('äöü'), 6);
  assert.equal(Model.utf8ByteLength('中文'), 6);
  assert.equal(Model.utf8ByteLength('🔐'), 4);
  // Lone high surrogate falls back to 3 bytes
  assert.equal(Model.utf8ByteLength('\uD800a'), 4);
});

test('sanitizeText and neutralizeMarkup strip controls, bidi overrides and HTML', () => {
  assert.equal(Model.sanitizeText(null), '');
  assert.equal(Model.sanitizeText(undefined), '');
  assert.equal(Model.sanitizeText('  hello\x00\x07\n\tworld\x7f\u0085  '), 'hello world');
  assert.equal(Model.sanitizeText('vault\u202Eevil\u2066name\u200F'), 'vaultevilname');
  assert.equal(
    Model.neutralizeMarkup('<img src="https://example.invalid/x" alt=\'a\'> & \u202E<b>bold</b>'),
    '&lt;img src=&quot;https://example.invalid/x&quot; alt=&#39;a&#39;&gt; &amp; &lt;b&gt;bold&lt;/b&gt;'
  );
});

test('shortenPathMiddle keeps short paths and middle-ellipsizes long ones', () => {
  assert.equal(Model.shortenPathMiddle('/home/alex/keys.vc', 40), '/home/alex/keys.vc');
  const longPath = '/home/alex/Documents/very/deep/folder/structure/personal-vault.vc';
  const short = Model.shortenPathMiddle(longPath, 30);
  assert.equal(short.length, 30);
  assert.ok(short.includes('…'));
  assert.ok(short.endsWith('personal-vault.vc'));
  // Invalid maxChars falls back to 40
  assert.equal(Model.shortenPathMiddle(longPath, 5).length, 40);
});

test('deriveVaultName and isValidVaultName mirror oppacrypt-cli rules', () => {
  assert.equal(Model.isValidVaultName('Keys_1-a'), true);
  assert.equal(Model.isValidVaultName('-bad'), false);
  assert.equal(Model.isValidVaultName('a/b'), false);
  assert.equal(Model.isValidVaultName(123), false);

  assert.equal(Model.deriveVaultName('/home/alex/vaults/MyKeys.vc'), 'MyKeys');
  assert.equal(Model.deriveVaultName('/home/alex/vaults/MyKeys'), 'MyKeys');
  assert.equal(Model.deriveVaultName('/home/alex/vaults/MyKeys.vc/'), 'MyKeys');
  assert.equal(Model.deriveVaultName('/home/alex/vaults/.vc'), '');
  assert.equal(Model.deriveVaultName('/'), '');
  assert.equal(Model.deriveVaultName('..'), '');
  assert.equal(Model.deriveVaultName(''), '');
  assert.equal(Model.deriveVaultName(null), '');
  assert.equal(Model.deriveVaultName('/home/alex/bad name.vc'), '');
});

test('semver parsing, comparison and version output parsing', () => {
  assert.deepEqual(Model.parseSemver('0.6.0'), [0, 6, 0]);
  assert.deepEqual(Model.parseSemver('v1.2.3'), [1, 2, 3]);
  assert.equal(Model.parseSemver('bad'), null);
  assert.equal(Model.parseSemver(42), null);

  assert.equal(Model.compareSemver('0.5.0', '0.6.0'), -1);
  assert.equal(Model.compareSemver('0.6.0', '0.6.0'), 0);
  assert.equal(Model.compareSemver('0.6.1', '0.6.0'), 1);
  assert.equal(Model.compareSemver('1.0.0', '0.9.9'), 1);
  assert.ok(Number.isNaN(Model.compareSemver('bad', '0.6.0')));

  assert.equal(Model.parseVersionOutput('oppacrypt-cli 0.6.0\n'), '0.6.0');
  assert.equal(Model.parseVersionOutput('other 0.6.0'), '');
  assert.equal(Model.parseVersionOutput(null), '');
});

test('parseVaultsJson validates limits, schema, keys, paths and duplicates', () => {
  const good = JSON.stringify({
    version: 1,
    vaults: [
      { path: '/home/alex/vaults/keys.vc', label: 'Keys', readOnly: true },
      { path: '/home/alex/vaults/work.vc' }
    ]
  });
  const res = Model.parseVaultsJson(good);
  assert.equal(res.ok, true);
  assert.equal(res.vaults.length, 2);
  assert.equal(res.vaults[0].readOnly, true);
  assert.equal(res.vaults[1].label, '');
  assert.equal(res.vaults[1].readOnly, false);

  // Round-trip serialization
  const ser = Model.serializeVaultsJson([...res.vaults, null, { path: 'rel' }]);
  const res2 = Model.parseVaultsJson(ser);
  assert.equal(res2.ok, true);
  assert.equal(res2.vaults.length, 2);
  assert.equal(Model.serializeVaultsJson(null), '{\n  "version": 1,\n  "vaults": []\n}\n');

  // Rejection cases
  assert.equal(Model.parseVaultsJson(123).ok, false);
  assert.equal(Model.parseVaultsJson('x'.repeat(Model.MAX_VAULTS_BYTES + 1)).ok, false);
  assert.equal(Model.parseVaultsJson('{bad').ok, false);
  assert.equal(Model.parseVaultsJson('[]').ok, false);
  assert.equal(Model.parseVaultsJson('{"version":1,"vaults":[],"extra":1}').ok, false);
  assert.equal(Model.parseVaultsJson('{"version":2,"vaults":[]}').ok, false);
  assert.equal(Model.parseVaultsJson('{"version":1,"vaults":{}}').ok, false);

  // > 64 entries
  const many = Array.from({ length: 65 }, (_, i) => ({ path: `/home/alex/v${i}.vc` }));
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: many })).ok, false);

  // Bad entries
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: [null] })).ok, false);
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: [{ path: '/a.vc', password: 'nope' }] })).ok, false);
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: [{ path: 'rel.vc' }] })).ok, false);
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: [{ path: '/' + 'a'.repeat(4097) }] })).ok, false);
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: [{ path: '/a\nb.vc' }] })).ok, false);
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: [{ path: '/a.vc' }, { path: '/a.vc' }] })).ok, false);
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: [{ path: '/a.vc', label: 123 }] })).ok, false);
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: [{ path: '/a.vc', label: 'a'.repeat(65) }] })).ok, false);
  assert.equal(Model.parseVaultsJson(JSON.stringify({ version: 1, vaults: [{ path: '/a.vc', readOnly: 'yes' }] })).ok, false);
});

test('parseStatusJson validates schema, bounds and hostile fields', () => {
  const valid = JSON.stringify({
    schema: 1,
    version: '0.6.2',
    open: [
      {
        name: 'keys',
        vault: '/home/alex/vaults/keys.vc',
        loop: '/dev/loop0',
        mapping: 'oppacrypt-keys',
        mountpoint: '/home/alex/Oppacrypt/keys',
        fs: 'exfat',
        read_only: false,
        created_mountpoint: true,
        opened: '2026-12-20T04:00:00Z',
        uid: 1000
      },
      {
        name: 'legacy',
        vault: '/home/alex/vaults/legacy.vc',
        mapping: 'oppacrypt-legacy',
        mountpoint: '/home/alex/Oppacrypt/legacy',
        fs: 'ext4',
        read_only: true
      }
    ],
    vaults: [
      { path: '/home/alex/vaults/keys.vc', state: 'open', name: 'keys' },
      { path: '/home/alex/vaults/bad.vc', state: 'missing', name: '../escape' }
    ]
  });
  const parsed = Model.parseStatusJson(valid);
  assert.equal(parsed.ok, true);
  assert.equal(parsed.data.open.length, 2);
  assert.equal(parsed.data.open[0].uid, 1000);
  assert.equal(parsed.data.open[1].uid, null);
  assert.equal(parsed.data.vaults[1].name, '');

  // Hostile/invalid status JSON
  assert.equal(Model.parseStatusJson(null).ok, false);
  assert.equal(Model.parseStatusJson('x'.repeat(Model.MAX_STATUS_BYTES + 1)).ok, false);
  assert.equal(Model.parseStatusJson('{bad').ok, false);
  assert.equal(Model.parseStatusJson('[]').ok, false);
  assert.equal(Model.parseStatusJson('{"schema":2,"version":"0.6.2","open":[],"vaults":[]}').ok, false);
  assert.equal(Model.parseStatusJson('{"schema":1,"version":"nope","open":[],"vaults":[]}').ok, false);
  assert.equal(Model.parseStatusJson('{"schema":1,"version":"0.6.2","open":{},"vaults":[]}').ok, false);
  assert.equal(Model.parseStatusJson(JSON.stringify({
    schema: 1, version: '0.6.2',
    open: Array.from({ length: 130 }, () => ({})),
    vaults: []
  })).ok, false);
  assert.equal(Model.parseStatusJson('{"schema":1,"version":"0.6.2","open":[null],"vaults":[]}').ok, false);
  assert.equal(Model.parseStatusJson('{"schema":1,"version":"0.6.2","open":[{"name":"../x","vault":"/a","mountpoint":"/m","mapping":"m","fs":"exfat","read_only":false}],"vaults":[]}').ok, false);
  assert.equal(Model.parseStatusJson('{"schema":1,"version":"0.6.2","open":[{"name":"ok","vault":"/a","mountpoint":"/m","mapping":"m","fs":"exfat","read_only":false,"uid":-1}],"vaults":[]}').ok, false);
  assert.equal(Model.parseStatusJson('{"schema":1,"version":"0.6.2","open":[],"vaults":[null]}').ok, false);
  assert.equal(Model.parseStatusJson('{"schema":1,"version":"0.6.2","open":[],"vaults":[{"path":"/a","state":"hacked","name":"a"}]}').ok, false);
});

test('argv builders enforce polkit argv1 contract and validate inputs', () => {
  const openArgv = Model.buildOpenArgv('/home/alex/vaults/keys.vc', '', false);
  assert.deepEqual(openArgv, [
    '/usr/bin/pkexec', '/usr/local/bin/oppacrypt-cli', 'open',
    '--password-fd', '0', '--name', 'keys', '/home/alex/vaults/keys.vc'
  ]);
  const openRoArgv = Model.buildOpenArgv('/home/alex/vaults/keys.vc', 'custom', true);
  assert.equal(openRoArgv[2], 'open');
  assert.ok(openRoArgv.includes('--read-only'));
  assert.throws(() => Model.buildOpenArgv('rel.vc', 'keys', false));
  assert.throws(() => Model.buildOpenArgv('/home/alex/.vc', '', false));

  assert.deepEqual(Model.buildCloseArgv('keys'), ['/usr/bin/pkexec', '/usr/local/bin/oppacrypt-cli', 'close', 'keys']);
  assert.deepEqual(Model.buildCloseArgv('/home/alex/keys.vc'), ['/usr/bin/pkexec', '/usr/local/bin/oppacrypt-cli', 'close', '/home/alex/keys.vc']);
  assert.throws(() => Model.buildCloseArgv(''));
  assert.throws(() => Model.buildCloseArgv('../escape'));

  assert.deepEqual(
    Model.buildCreateArgv('/home/alex/new.vc', '256M', 'exfat'),
    ['/usr/bin/pkexec', '/usr/local/bin/oppacrypt-cli', 'create', '--password-fd', '0', '--size', '256M', '--fs', 'exfat', '/home/alex/new.vc']
  );
  assert.throws(() => Model.buildCreateArgv('rel.vc', '256M', 'exfat'));
  assert.throws(() => Model.buildCreateArgv('/home/alex/new.vc', '256M', 'ntfs'));
  assert.throws(() => Model.buildCreateArgv('/home/alex/new.vc', 'bad', 'exfat'));

  assert.deepEqual(
    Model.buildStatusArgv(['/home/alex/a.vc', 'rel.vc']),
    ['/usr/local/bin/oppacrypt-cli', 'status', '--json', '/home/alex/a.vc']
  );
  assert.deepEqual(Model.buildStatusArgv(null), ['/usr/local/bin/oppacrypt-cli', 'status', '--json']);
});

test('buildStatusCmdArgv wraps status in timeout(1) + bash + head cap, argv array only', () => {
  const argv = Model.buildStatusCmdArgv(['/home/alex/a.vc'], '/usr/local/bin/oppacrypt-cli');
  // Outermost is timeout(1): it forwards signals to the whole process group and
  // kills the group on expiry, so a hung CLI never orphans a process.
  assert.equal(argv[0], '/usr/bin/timeout');
  assert.deepEqual(argv.slice(1, 6), ['-s', 'TERM', '-k', '5', '15']);
  assert.equal(argv[6], '/usr/bin/bash');
  assert.equal(argv[7], '-c');
  const script = argv[8];
  // The read itself is bounded: head caps stdout at MAX_STATUS_BYTES + 1 and
  // stderr at the small error-detail cap. pipefail keeps the CLI's exit code.
  assert.ok(script.includes('set -o pipefail'), 'pipefail missing');
  // The wrapper waits for the CLI on TERM so timeout(1) can still escalate to KILL.
  assert.ok(script.startsWith('trap : TERM; '), 'TERM trap missing');
  assert.ok(script.includes('/usr/bin/head -c ' + (Model.MAX_STATUS_BYTES + 1)), 'stdout cap missing');
  assert.ok(script.includes('/usr/bin/head -c ' + Model.STATUS_STDERR_CAP_BYTES), 'stderr cap missing');
  // No untrusted data is interpolated into the script string; paths travel as
  // positional parameters after it.
  assert.ok(!script.includes('/home/alex'), 'untrusted path leaked into the script string');
  assert.equal(argv[9], 'oppacrypt-status');
  assert.deepEqual(argv.slice(10), ['/usr/local/bin/oppacrypt-cli', 'status', '--json', '/home/alex/a.vc']);

  // Default deadline is STATUS_TIMEOUT_MS; a custom one shifts the backstop.
  const def = Model.buildStatusCmdArgv([], '/usr/local/bin/oppacrypt-cli');
  assert.equal(def[5], String(Math.ceil(Model.STATUS_TIMEOUT_MS / 1000) + 5));
  const custom = Model.buildStatusCmdArgv([], '/usr/local/bin/oppacrypt-cli', 60000);
  assert.equal(custom[5], '65');
  const tiny = Model.buildStatusCmdArgv([], '/usr/local/bin/oppacrypt-cli', 1);
  assert.equal(tiny[5], '6');
});

test('mapExitCode handles 0, 3, 4, 126, 127 and generic errors', () => {
  assert.equal(Model.mapExitCode('open', 0, '').kind, 'ok');
  const wrong = Model.mapExitCode('open', 3, 'wrong password');
  assert.equal(wrong.kind, 'wrong-password');
  assert.equal(wrong.focusPassword, true);

  const busy = Model.mapExitCode('close', 4, 'in use');
  assert.equal(busy.kind, 'busy');

  const dismissed = Model.mapExitCode('open', 126, 'cancelled');
  assert.equal(dismissed.kind, 'dismissed');
  assert.equal(dismissed.neutral, true);

  const denied = Model.mapExitCode('open', 127, 'not authorized');
  assert.equal(denied.kind, 'not-authorized');

  const other = Model.mapExitCode('open', 1, 'boom\u202E\n');
  assert.equal(other.kind, 'error');
  assert.equal(other.detail, 'boom');

  const emptyOther = Model.mapExitCode('open', 2, '');
  assert.equal(emptyOther.detail, 'exit 2');
});

test('setupState handles missing CLI, outdated CLI, missing policy and ready', () => {
  assert.equal(Model.setupState(false, '', false).reason, 'missing-cli');
  assert.equal(Model.setupState(true, '0.5.0', true).reason, 'outdated-cli');
  assert.equal(Model.setupState(true, '', true).reason, 'outdated-cli');
  assert.equal(Model.setupState(true, '0.6.2', false).reason, 'missing-policy');
  const ready = Model.setupState(true, '0.6.2', true);
  assert.equal(ready.needed, false);
  assert.equal(ready.reason, 'ready');
});

test('mergeRows covers open, closed, missing, unreadable, open-elsewhere, untracked and other-uid', () => {
  const configured = [
    { path: '/home/alex/vaults/keys.vc', label: 'Personal', readOnly: false },
    { path: '/home/alex/vaults/work.vc', label: '', readOnly: true },
    { path: '/home/alex/vaults/elsewhere.vc', label: 'VC', readOnly: false },
    { path: '/home/alex/vaults/gone.vc', label: 'Gone', readOnly: false },
    { path: '/home/alex/vaults/locked.vc', label: 'NoPerm', readOnly: false },
    { path: '/home/alex/vaults/.bad', label: '', readOnly: false }
  ];
  const statusData = {
    open: [
      { name: 'keys', vault: '/home/alex/vaults/keys.vc', mountpoint: '/home/alex/Oppacrypt/keys', fs: 'exfat', readOnly: false, uid: 1000 },
      { name: 'extra', vault: '/home/alex/vaults/extra.vc', mountpoint: '/home/alex/Oppacrypt/extra', fs: 'ext4', readOnly: true, uid: 1000 },
      { name: 'other', vault: '/home/bob/vaults/other.vc', mountpoint: '/home/bob/Oppacrypt/other', fs: 'exfat', readOnly: false, uid: 2000 }
    ],
    vaults: [
      { path: '/home/alex/vaults/keys.vc', state: 'open', name: 'keys' },
      { path: '/home/alex/vaults/work.vc', state: 'closed', name: 'work' },
      { path: '/home/alex/vaults/elsewhere.vc', state: 'open-elsewhere', name: 'elsewhere' },
      { path: '/home/alex/vaults/gone.vc', state: 'missing', name: 'gone' },
      { path: '/home/alex/vaults/locked.vc', state: 'unreadable', name: 'locked' }
    ]
  };
  const rows = Model.mergeRows(configured, statusData, 1000);
  assert.equal(rows.length, 8);

  assert.equal(rows[0].canClose, true);
  assert.equal(rows[0].canOpenFolder, true);
  assert.equal(rows[1].canOpen, true);
  assert.equal(rows[1].label, 'work');
  assert.equal(rows[2].openElsewhere, true);
  assert.equal(rows[2].canClose, false);
  assert.equal(rows[3].missing, true);
  assert.equal(rows[3].canRemove, true);
  assert.equal(rows[4].unreadable, true);
  assert.equal(rows[5].canOpen, false);

  // Untracked owned vault
  assert.equal(rows[6].tracked, false);
  assert.equal(rows[6].canClose, true);
  assert.equal(rows[6].canAdd, true);

  // Untracked other-user vault
  assert.equal(rows[7].tracked, false);
  assert.equal(rows[7].ownedByOther, true);
  assert.equal(rows[7].canClose, false);

  // Empty / null inputs and unknown currentUid
  assert.deepEqual(Model.mergeRows(null, null, -1), []);
  const noUidRows = Model.mergeRows([{ path: '/home/alex/vaults/keys.vc', label: 'K', readOnly: false }], statusData, -1);
  assert.equal(noUidRows[0].ownedByOther, false);
});

test('validateAddForm, parseSizeInput, validateCreateForm and configPathForEnv', () => {
  const existing = [{ path: '/home/alex/vaults/keys.vc', label: 'Keys', readOnly: false }];
  assert.equal(Model.validateAddForm('rel.vc', 'L', existing).errorKey, 'validation.pathAbsolute');
  assert.equal(Model.validateAddForm('/' + 'a'.repeat(4097), 'L', existing).errorKey, 'validation.pathTooLong');
  assert.equal(Model.validateAddForm('/home/alex/.vc', 'L', existing).errorKey, 'validation.pathInvalidName');
  assert.equal(Model.validateAddForm('/home/alex/a.vc', 'x'.repeat(65), existing).errorKey, 'validation.labelTooLong');
  assert.equal(Model.validateAddForm('/home/alex/vaults/keys.vc', 'Dup', existing).errorKey, 'validation.pathDuplicate');
  const okAdd = Model.validateAddForm('/home/alex/vaults/new.vc', 'New', existing);
  assert.equal(okAdd.ok, true);
  assert.equal(okAdd.name, 'new');
  assert.equal(Model.validateAddForm('/home/alex/vaults/new2.vc', '', null).ok, true);

  assert.deepEqual(Model.parseSizeInput('256', 'MiB'), { ok: true, sizeArg: '256M', mib: 256 });
  assert.deepEqual(Model.parseSizeInput('2', 'GiB'), { ok: true, sizeArg: '2G', mib: 2048 });
  assert.equal(Model.parseSizeInput('3', 'MiB').ok, false);
  assert.equal(Model.parseSizeInput('abc', 'MiB').ok, false);
  assert.equal(Model.parseSizeInput('0', 'MiB').ok, false);
  assert.equal(Model.parseSizeInput('10', 'TiB').ok, false);

  assert.equal(Model.validateCreateForm({}).errorKey, 'validation.pathAbsolute');
  assert.equal(Model.validateCreateForm({ path: '/' + 'a'.repeat(4097) }).errorKey, 'validation.pathTooLong');
  assert.equal(Model.validateCreateForm({ path: '/home/alex/.vc' }).errorKey, 'validation.pathInvalidName');
  assert.equal(Model.validateCreateForm({ path: '/home/alex/' }).errorKey, 'validation.pathNeedsFileName');
  assert.equal(Model.validateCreateForm({ path: '/home/alex/a.vc', exists: true }).errorKey, 'validation.pathExists');
  assert.equal(Model.validateCreateForm({ path: '/home/alex/a.vc', exists: false, sizeNum: '2', sizeUnit: 'MiB' }).errorKey, 'validation.sizeInvalid');
  assert.equal(Model.validateCreateForm({ path: '/home/alex/a.vc', exists: false, sizeNum: '16', sizeUnit: 'MiB', fsType: 'ntfs' }).errorKey, 'validation.fsInvalid');
  assert.equal(Model.validateCreateForm({ path: '/home/alex/a.vc', exists: false, sizeNum: '16', sizeUnit: 'MiB', fsType: 'exfat', password: '', confirm: '' }).errorKey, 'validation.passwordEmpty');
  assert.equal(Model.validateCreateForm({ path: '/home/alex/a.vc', exists: false, sizeNum: '16', sizeUnit: 'MiB', fsType: 'exfat', password: 'a'.repeat(129), confirm: 'a'.repeat(129) }).errorKey, 'validation.passwordTooLong');
  assert.equal(Model.validateCreateForm({ path: '/home/alex/a.vc', exists: false, sizeNum: '16', sizeUnit: 'MiB', fsType: 'exfat', password: 'abc', confirm: 'xyz' }).errorKey, 'validation.passwordMismatch');

  const shortOk = Model.validateCreateForm({
    path: '/home/alex/a.vc', exists: false, sizeNum: '16', sizeUnit: 'MiB',
    fsType: 'exfat', password: 'short', confirm: 'short'
  });
  assert.equal(shortOk.ok, true);
  assert.equal(shortOk.weakPassword, true);

  const strongOk = Model.validateCreateForm({
    path: '/home/alex/a.vc', exists: false, sizeNum: '1', sizeUnit: 'GiB',
    fsType: 'ext4', password: 'a-very-strong-passphrase', confirm: 'a-very-strong-passphrase'
  });
  assert.equal(strongOk.ok, true);
  assert.equal(strongOk.weakPassword, false);
  assert.equal(strongOk.sizeArg, '1G');

  assert.equal(Model.configPathForEnv('/home/alex/.xdg/', '/home/alex'), '/home/alex/.xdg/oppacrypt/vaults.json');
  assert.equal(Model.configPathForEnv('', '/home/alex/'), '/home/alex/.config/oppacrypt/vaults.json');
  assert.equal(Model.configPathForEnv('', ''), '');
});

test('fileUrlToPath converts file URLs and rejects hostile input', () => {
  // Happy paths.
  assert.deepEqual(Model.fileUrlToPath('file:///home/alex/vaults/keys.vc'),
    { ok: true, path: '/home/alex/vaults/keys.vc', errorKey: '' });
  assert.deepEqual(Model.fileUrlToPath('file://localhost/home/alex/a.vc'),
    { ok: true, path: '/home/alex/a.vc', errorKey: '' });
  assert.deepEqual(Model.fileUrlToPath('FILE:///home/alex/b.vc'),
    { ok: true, path: '/home/alex/b.vc', errorKey: '' });
  assert.deepEqual(Model.fileUrlToPath('file:///home/alex/my%20vault.vc'),
    { ok: true, path: '/home/alex/my vault.vc', errorKey: '' });
  assert.deepEqual(Model.fileUrlToPath('file:///home/alex/%C3%A4%20x.vc'),
    { ok: true, path: '/home/alex/ä x.vc', errorKey: '' });
  assert.deepEqual(Model.fileUrlToPath('  file:///home/alex/c.vc  '),
    { ok: true, path: '/home/alex/c.vc', errorKey: '' });

  // Wrong scheme, wrong host, relative, not a URL at all.
  for (const bad of [
    'http://example.com/x.vc', 'https:///x.vc', 'ftp://host/x.vc',
    'file://evil.example/x.vc', 'file://localhost:80/x.vc', 'file://user@/x.vc',
    '/home/alex/x.vc', 'relative.vc', 'file:/home/x.vc', 'file://', 'file:///',
    '',
  ]) {
    const r = Model.fileUrlToPath(bad);
    assert.equal(r.ok, false, bad);
    assert.equal(r.errorKey, 'picker.error.invalid', bad);
    assert.equal(r.path, '', bad);
  }

  // Malformed percent escapes are errors, never a crash.
  for (const bad of [
    'file:///home/x%zz.vc', 'file:///home/x%2.vc', 'file:///home/x%.vc',
    'file:///home/x%', 'file:///home/%E0%A4%A.vc', 'file:///home/%C3.vc',
  ]) {
    const r = Model.fileUrlToPath(bad);
    assert.equal(r.ok, false, bad);
    assert.equal(r.errorKey, 'picker.error.invalid', bad);
  }

  // Control characters (NUL, newline, tab, DEL, C1) and bidi controls.
  for (const bad of [
    'file:///home/x%00.vc', 'file:///home/x%0A.vc', 'file:///home/x%0D.vc',
    'file:///home/x%09.vc', 'file:///home/x%1F.vc', 'file:///home/x%7F.vc',
    'file:///home/x%C2%80.vc', 'file:///home/%E2%80%AE.vc',
    'file:///home/%E2%81%A6.vc', 'file:///home/%E2%81%A9.vc', 'file:///home/%D8%9C.vc',
  ]) {
    const r = Model.fileUrlToPath(bad);
    assert.equal(r.ok, false, bad);
    assert.equal(r.errorKey, 'picker.error.invalid', bad);
  }

  // Over-long paths (limit is MAX_PATH_BYTES).
  assert.equal(Model.fileUrlToPath('file:///' + 'a'.repeat(5000)).ok, false);
  assert.equal(Model.fileUrlToPath('file:///' + 'a'.repeat(4000)).ok, true);

  // Document portal paths: root under pkexec cannot read those.
  for (const bad of [
    'file:///run/user/1000/doc/abc123/vault.vc',
    'file:///run/user/0/doc/vault.vc',
    'file:///run/flatpak/doc/abc123/vault.vc',
  ]) {
    const r = Model.fileUrlToPath(bad);
    assert.equal(r.ok, false, bad);
    assert.equal(r.errorKey, 'picker.error.documentPortal', bad);
  }
  // Similar but legitimate paths must not be rejected.
  assert.equal(Model.fileUrlToPath('file:///run/user/1000/documents/v.vc').ok, true);
  assert.equal(Model.fileUrlToPath('file:///home/alex/run/user/1000/doc/v.vc').ok, true);

  // Non-strings never crash.
  for (const bad of [null, undefined, 42, {}, []]) {
    assert.equal(Model.fileUrlToPath(bad).ok, false);
  }
});

test('isCryptomatorVaultPath accepts only absolute local .cryptomator paths', () => {
  // Happy paths.
  assert.equal(Model.isCryptomatorVaultPath('/home/alex/vaults/personal.cryptomator'), true);
  assert.equal(Model.isCryptomatorVaultPath('/home/alex/.local/share/Cryptomator/vaults/Work.cryptomator'), true);
  // Wrong suffix (A3).
  assert.equal(Model.isCryptomatorVaultPath('/home/alex/vaults/keys.vc'), false);
  assert.equal(Model.isCryptomatorVaultPath('/home/alex/vaults/personal.cryptomator/'), false);
  assert.equal(Model.isCryptomatorVaultPath('/home/alex/vaults/personal'), false);
  // Relative paths (A3).
  assert.equal(Model.isCryptomatorVaultPath('vaults/personal.cryptomator'), false);
  assert.equal(Model.isCryptomatorVaultPath('personal.cryptomator'), false);
  assert.equal(Model.isCryptomatorVaultPath(''), false);
  // URLs are not paths (A3): the picker converts first, this is a backstop.
  assert.equal(Model.isCryptomatorVaultPath('file:///home/alex/v.cryptomator'), false);
  assert.equal(Model.isCryptomatorVaultPath('https://example.com/v.cryptomator'), false);
  // Document-portal FUSE paths (A3): root under pkexec cannot read them.
  assert.equal(Model.isCryptomatorVaultPath('/run/user/1000/doc/abc/v.cryptomator'), false);
  assert.equal(Model.isCryptomatorVaultPath('/run/flatpak/doc/abc/v.cryptomator'), false);
  // Control characters and non-strings never crash (A3).
  assert.equal(Model.isCryptomatorVaultPath('/home/alex/v\u0000.cryptomator'), false);
  assert.equal(Model.isCryptomatorVaultPath('/home/alex/v\n.cryptomator'), false);
  for (const bad of [null, undefined, 42, {}, []]) {
    assert.equal(Model.isCryptomatorVaultPath(bad), false);
  }
});
