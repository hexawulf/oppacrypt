"use strict";
// Runs the real bounded-read command (timeout + bash + head) against real
// files: what the plugin does for vaults.json, cryptomator.json and
// Cryptomator's settings.
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");
const M = require("../lib/Model.js");

const dir = fs.mkdtempSync(path.join(os.tmpdir(), "oppacrypt-read-"));
test.after(() => fs.rmSync(dir, { recursive: true, force: true }));

function read(p, cap, timeoutMs) {
  const argv = M.buildBoundedReadArgv(p, cap, timeoutMs);
  const started = Date.now();
  const r = spawnSync(argv[0], argv.slice(1), { encoding: "buffer", timeout: 20000 });
  return { code: r.status, out: r.stdout, ms: Date.now() - started, status: M.boundedReadStatus(r.status) };
}

test("bounded read: argv uses absolute programs and passes the path as a parameter", () => {
  const argv = M.buildBoundedReadArgv("/a b/$(touch x)", 100);
  assert.deepEqual(argv.slice(0, 8), ["/usr/bin/timeout", "-s", "TERM", "-k", "1", "5", "/usr/bin/bash", "-c"]);
  assert.deepEqual(argv.slice(9), ["oppacrypt-read", "/a b/$(touch x)", "101"]);
  assert.ok(!argv[8].includes("/a b"), "path must not be part of the script");
  assert.equal(M.buildBoundedReadArgv("/x", 100, 2500)[5], "3");
});

test("bounded read: a small regular file is read whole", () => {
  const p = path.join(dir, "small.json");
  fs.writeFileSync(p, '{"vaults":[]}\n');
  const r = read(p, M.MAX_VAULTS_BYTES);
  assert.equal(r.status, "ok");
  assert.equal(r.out.toString(), '{"vaults":[]}\n');
});

test("bounded read: a file over the cap yields exactly cap + 1 bytes", () => {
  const p = path.join(dir, "big.json");
  fs.writeFileSync(p, Buffer.alloc(3 * 1024 * 1024, 0x61));
  const r = read(p, M.MAX_VAULTS_BYTES);
  assert.equal(r.status, "ok");
  assert.equal(r.out.length, M.MAX_VAULTS_BYTES + 1);
  assert.equal(M.parseVaultsJson(r.out.toString()).error, M.ERR_VAULTS_TOO_BIG);
});

test("bounded read: a FIFO is refused at once, never opened", () => {
  const p = path.join(dir, "fifo");
  spawnSync("/usr/bin/mkfifo", [p]);
  const r = read(p, 100);
  assert.equal(r.code, M.READ_EXIT_NOT_REGULAR);
  assert.equal(r.status, "unreadable");
  assert.ok(r.ms < 3000, "a FIFO must not block the reader: " + r.ms + " ms");
});

test("bounded read: /dev/zero, a link to it and a directory are not read", () => {
  const link = path.join(dir, "zero-link");
  fs.symlinkSync("/dev/zero", link);
  for (const p of ["/dev/zero", link, dir]) {
    const r = read(p, 100);
    assert.equal(r.code, M.READ_EXIT_NOT_REGULAR, p);
    assert.equal(r.out.length, 0, p);
  }
});

test("bounded read: a link to a regular file reads the target, capped", () => {
  const target = path.join(dir, "target.json");
  fs.writeFileSync(target, "x".repeat(500));
  const link = path.join(dir, "target-link");
  fs.symlinkSync(target, link);
  const r = read(link, 100);
  assert.equal(r.status, "ok");
  assert.equal(r.out.length, 101);
});

test("bounded read: missing, dangling link and unreadable files are told apart", () => {
  assert.equal(read(path.join(dir, "nope.json"), 100).status, "missing");
  const dangling = path.join(dir, "dangling");
  fs.symlinkSync(path.join(dir, "gone"), dangling);
  assert.equal(read(dangling, 100).status, "unreadable");
  if (typeof process.getuid === "function" && process.getuid() !== 0) {
    const locked = path.join(dir, "locked.json");
    fs.writeFileSync(locked, "{}");
    fs.chmodSync(locked, 0o000);
    const r = read(locked, 100);
    assert.equal(r.code, M.READ_EXIT_UNREADABLE);
    assert.equal(r.status, "unreadable");
  }
});

test("bounded read: odd path characters stay data", () => {
  const p = path.join(dir, "a b'\"$(x);.json");
  fs.writeFileSync(p, "ok");
  const r = read(p, 100);
  assert.equal(r.status, "ok");
  assert.equal(r.out.toString(), "ok");
});

test("bounded read: exit codes map to ok / missing / unreadable", () => {
  assert.equal(M.boundedReadStatus(0), "ok");
  assert.equal(M.boundedReadStatus(M.READ_EXIT_MISSING), "missing");
  for (const c of [M.READ_EXIT_UNREADABLE, M.READ_EXIT_NOT_REGULAR, 124, 137, -1, 1, null]) {
    assert.equal(M.boundedReadStatus(c), "unreadable", String(c));
  }
});

test("bounded read: the opened descriptor is what bash checks (-f /dev/fd/3)", () => {
  const regular = path.join(dir, "fd-check.json");
  fs.writeFileSync(regular, "{}");
  const check = (target) => {
    const fd = fs.openSync(target, "r");
    try {
      return spawnSync(M.BASH_BIN, ["-c", "[ -f /dev/fd/3 ]"], { stdio: ["ignore", "ignore", "ignore", fd] }).status;
    } finally {
      fs.closeSync(fd);
    }
  };
  assert.equal(check(regular), 0);
  assert.equal(check("/dev/zero"), 1);
  assert.equal(check(dir), 1);
});

test("bounded read: timeout(1) ends a stuck reader and that counts as unreadable", () => {
  const argv = M.buildBoundedReadArgv("/unused", 10, 1000);
  // The same timeout(1) prefix around a command that never ends.
  const stuck = argv.slice(0, 7).concat(["-c", "exec /usr/bin/sleep 30"]);
  const started = Date.now();
  const r = spawnSync(stuck[0], stuck.slice(1), { timeout: 20000 });
  assert.ok(Date.now() - started < 5000, "the reader was not stopped");
  assert.equal(r.status, 124);
  assert.equal(M.boundedReadStatus(r.status), "unreadable");
  assert.equal(M.boundedReadStatus(0, true), "unreadable", "a crashed reader is never ok");
  // A reader that ignores TERM is killed one second later. The KILL goes to
  // timeout(1)'s whole process group, timeout itself included, so there is
  // no exit code, only the signal: the reader must treat that as unreadable.
  const deaf = argv.slice(0, 7).concat(["-c", "trap '' TERM; exec /usr/bin/sleep 30"]);
  const t2 = Date.now();
  const r2 = spawnSync(deaf[0], deaf.slice(1), { timeout: 20000 });
  assert.ok(Date.now() - t2 < 6000, "the TERM-ignoring reader was not killed");
  assert.equal(r2.signal, "SIGKILL");
  assert.equal(M.boundedReadStatus(r2.status, r2.signal !== null), "unreadable");
});
