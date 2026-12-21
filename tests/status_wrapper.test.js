'use strict';

// Runs the real status wrapper (timeout(1) + bash + head) with stub CLIs, so
// the claims in Model.buildStatusCmdArgv are checked against real processes:
// the output caps hold, the exit code passes through, and a CLI that ignores
// SIGTERM is still killed with its whole process group.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');
const Model = require('../lib/Model.js');

const haveTools = [Model.TIMEOUT_BIN, Model.BASH_BIN, Model.HEAD_BIN].every((p) => fs.existsSync(p));
const skip = haveTools ? false : 'timeout, bash or head not at the expected path';

function makeStub(dir, name, body) {
  const file = path.join(dir, name);
  fs.writeFileSync(file, '#!/usr/bin/env bash\n' + body + '\n', { mode: 0o700 });
  return file;
}

function alive(pid) {
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    return false;
  }
}

// Spawns the wrapper. termAfterMs > 0 sends SIGTERM to timeout(1) like the
// service does when its own deadline fires.
function runWrapper(stub, termAfterMs) {
  return new Promise((resolve) => {
    const argv = Model.buildStatusCmdArgv(['/nonexistent/a.vc'], stub, 1000);
    const child = spawn(argv[0], argv.slice(1), { stdio: ['ignore', 'pipe', 'pipe'] });
    let out = 0;
    let err = 0;
    child.stdout.on('data', (b) => { out += b.length; });
    child.stderr.on('data', (b) => { err += b.length; });
    let timer = null;
    if (termAfterMs > 0) timer = setTimeout(() => child.kill('SIGTERM'), termAfterMs);
    child.on('close', (code, signal) => {
      if (timer) clearTimeout(timer);
      resolve({ code, signal, out, err });
    });
  });
}

test('status wrapper passes the exit code and output of a normal run through', { skip }, async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'oppacrypt-wrap-'));
  try {
    const stub = makeStub(dir, 'ok.sh', 'echo \'{"schema":1}\'; echo warn >&2; exit 3');
    const r = await runWrapper(stub, 0);
    assert.equal(r.code, 3);
    assert.equal(r.out, '{"schema":1}\n'.length);
    assert.equal(r.err, 'warn\n'.length);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('status wrapper caps stdout at MAX_STATUS_BYTES + 1 and stderr at the error cap', { skip }, async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'oppacrypt-wrap-'));
  try {
    const flood = makeStub(dir, 'flood.sh', 'yes AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');
    const r1 = await runWrapper(flood, 0);
    assert.equal(r1.out, Model.MAX_STATUS_BYTES + 1);
    const errFlood = makeStub(dir, 'errflood.sh', 'yes EEEEEEEEEEEEEEEE >&2');
    const r2 = await runWrapper(errFlood, 0);
    assert.equal(r2.err, Model.STATUS_STDERR_CAP_BYTES);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

// A CLI that ignores SIGTERM (and a child it started) must not outlive the
// wrapper. Before the fix, the wrapper bash died on the forwarded TERM,
// timeout(1) saw its child exit and returned without the KILL escalation, and
// the stub stayed behind for good.
test('status wrapper kills a CLI that ignores SIGTERM, with its children', { skip, timeout: 30000 }, async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'oppacrypt-wrap-'));
  const pidFile = path.join(dir, 'pids');
  const stub = makeStub(dir, 'hang.sh',
    "trap '' TERM\nsleep 600 &\necho \"$$ $!\" > '" + pidFile + "'\nwait");
  let pids = [];
  try {
    const r = await runWrapper(stub, 500);
    pids = fs.readFileSync(pidFile, 'utf8').trim().split(/\s+/).map(Number);
    assert.equal(pids.length, 2);
    // Exit or kill can take a moment to be reaped by init.
    for (let i = 0; i < 20 && pids.some(alive); i++) {
      await new Promise((res) => setTimeout(res, 50));
    }
    assert.deepEqual(pids.filter(alive), [], 'stub processes outlived the wrapper');
    // timeout(1) ends by the KILL it sends to its own process group.
    assert.equal(r.signal, 'SIGKILL');
  } finally {
    for (const pid of pids) {
      if (alive(pid)) process.kill(pid, 'SIGKILL');
    }
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
