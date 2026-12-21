import QtQuick
import QtTest
import Quickshell
import "../.." as Plugin
import "../../lib/Model.js" as Model

TestCase {
  id: tc
  name: "OppacryptService"

  Component {
    id: serviceComp
    Plugin.Service {}
  }

  function createService(opts) {
    Quickshell.reset()
    var o = opts || {}
    if (o.files) Quickshell.fileContents = o.files
    if (o.handler) Quickshell.processHandler = o.handler
    return createTemporaryObject(serviceComp, tc, {
      _uidOverride: o.uid !== undefined ? o.uid : 1000,
      _autoInit: false,
      _runDirOverride: "/nonexistent",
      settings: o.settings || {}
    })
  }

  function makeReadyHandler(extra) {
    return function(argv, stdin, proc) {
      if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
      // The status command is wrapped (timeout(1) + bash + head cap), so the
      // subcommand is somewhere in the argv, not at a fixed index.
      if (argv.indexOf("status") !== -1) {
        if (extra && extra.statusJson !== undefined) {
          return { exitCode: extra.statusExit || 0, stdout: extra.statusJson, stderr: extra.statusErr || "" }
        }
        return { exitCode: 0, stdout: '{"schema":1,"version":"0.6.2","open":[],"vaults":[]}\n' }
      }
      if (extra && typeof extra.onPriv === "function") {
        return extra.onPriv(argv, stdin, proc)
      }
      return { exitCode: 0, stdout: "" }
    }
  }

  // Every Timer in the service tree (the service, its backends and probes).
  function collectTimers(obj, out, seen) {
    if (!obj || seen.indexOf(obj) !== -1) return
    seen.push(obj)
    if (String(obj).indexOf("QQmlTimer") === 0) out.push(obj)
    var kids = obj.data || obj.resources || []
    for (var i = 0; i < kids.length; i++) collectTimers(kids[i], out, seen)
  }

  function test_idleStartsNoProcesses() {
    var svc = createService({ handler: makeReadyHandler() })
    compare(svc.panelOpen, false)
    compare(Quickshell.startedProcesses.length, 0)
    // AUDIT: also no running timer (the review planted an always-on timer
    // that only the e2e idle check caught).
    var timers = []
    collectTimers(svc, timers, [])
    verify(timers.length >= 3, "timer walk must see the service timers, saw " + timers.length)
    var running = []
    for (var i = 0; i < timers.length; i++) {
      if (timers[i].running) running.push(String(timers[i]) + " interval=" + timers[i].interval)
    }
    compare(running.length, 0, "timers running while idle: " + running.join(", "))
  }

  function test_probeSetupStates() {
    // Missing CLI
    var svc1 = createService({
      handler: function(argv) { return { exitCode: 127, stdout: "" } }
    })
    svc1.probeEnvironment()
    compare(svc1.probed, true)
    compare(svc1.setupInfo.reason, "missing-cli")

    // Outdated CLI
    var svc2 = createService({
      files: { "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open" },
      handler: function(argv) { return { exitCode: 0, stdout: "oppacrypt-cli 0.5.0\n" } }
    })
    svc2.probeEnvironment()
    compare(svc2.setupInfo.reason, "outdated-cli")

    // Missing policy
    var svc3 = createService({
      handler: function(argv) { return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" } }
    })
    svc3.probeEnvironment()
    compare(svc3.setupInfo.reason, "missing-policy")

    // Ready
    var svc4 = createService({
      files: { "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open" },
      handler: makeReadyHandler()
    })
    svc4.probeEnvironment()
    compare(svc4.setupInfo.needed, false)
  }

  function test_damagedAndOversizedVaultsJsonNotOverwritten() {
    // Malformed JSON
    var svc = createService({
      files: {
        "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open",
        "/home/alex/.config/oppacrypt/vaults.json": "{not valid json"
      },
      handler: makeReadyHandler()
    })
    svc.loadVaultsConfig()
    compare(svc.vaultsFileDamaged, true)
    var addRes = svc.addVault("/home/alex/vaults/a.vc", "A", false)
    compare(addRes.ok, false)
    compare(svc.removeVault("/home/alex/vaults/a.vc"), false)
    // No save may run against a damaged list. (The read-only size probe may
    // run; what must never appear is a save process.)
    var saves = Quickshell.startedProcesses.filter(function(p) {
      return p.command.indexOf("oppacrypt-save") !== -1
    })
    compare(saves.length, 0, "a save process ran against a damaged vaults.json")

    // Oversized JSON (> 64 KiB)
    var huge = '{"version":1,"vaults":[]}' + " ".repeat(70000)
    var svc2 = createService({
      files: { "/home/alex/.config/oppacrypt/vaults.json": huge },
      handler: makeReadyHandler()
    })
    svc2.loadVaultsConfig()
    compare(svc2.vaultsFileDamaged, true)
    compare(svc2.saveVaultsConfig([]), false)
  }

  function test_hostileStatusJsonRejected() {
    var svc = createService({
      files: { "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open" },
      handler: makeReadyHandler({ statusJson: '{"schema":99,"version":"0.6.2","open":[],"vaults":[]}' })
    })
    svc.probeEnvironment()
    verify(svc.statusError !== "")
    compare(svc.openVaults.length, 0)
  }

  function test_exitCodesAndPasswordHygiene() {
    var codes = [
      { code: 3, kind: "wrong-password", focusPw: true, neutral: false },
      { code: 126, kind: "dismissed", focusPw: false, neutral: true },
      { code: 127, kind: "not-authorized", focusPw: false, neutral: false },
      { code: 4, kind: "busy", focusPw: false, neutral: false },
      { code: 1, kind: "error", focusPw: false, neutral: false },
      { code: 0, kind: "ok", focusPw: false, neutral: true }
    ]

    for (var i = 0; i < codes.length; i++) {
      var c = codes[i]
      var seenArgv = null
      var seenStdin = ""
      var svc = createService({
        files: { "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open" },
        handler: makeReadyHandler({
          onPriv: function(argv, stdin) {
            seenArgv = argv
            seenStdin = stdin
            return { exitCode: c.code, stderr: "err-" + c.code }
          }
        })
      })
      svc.probeEnvironment()
      var ok = svc.openVault("/home/alex/vaults/keys.vc", "keys", "super-secret-pw", false)
      compare(ok, true)
      // Password MUST be on stdin, NEVER in argv, and _secret MUST be cleared immediately.
      compare(seenStdin, "super-secret-pw\n")
      verify(seenArgv.join(" ").indexOf("super-secret-pw") === -1)
      compare(seenArgv[0], "/usr/bin/pkexec")
      compare(seenArgv[1], "/usr/local/bin/oppacrypt-cli")
      compare(seenArgv[2], "open")
      compare(svc._secret, "")
      compare(svc.lastResult.kind, c.kind)
      compare(svc.lastResult.focusPassword, c.focusPw)
      compare(svc.lastResult.neutral, c.neutral)
      compare(svc.busy, false)
      compare(svc.awaitingPolkit, false)
    }
  }

  function test_onePrivilegedProcessAtATimeAndClearOnCloseOrLock() {
    var pendingProc = null
    var svc = createService({
      files: { "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open" },
      handler: makeReadyHandler({
        onPriv: function(argv, stdin, proc) {
          pendingProc = proc
          return { async: true }
        }
      })
    })
    svc.probeEnvironment()
    svc.panelOpen = true

    compare(svc.openVault("/home/alex/vaults/keys.vc", "keys", "pw1", false), true)
    compare(svc.busy, true)
    compare(svc.awaitingPolkit, true)
    compare(svc._secret, "")

    // Second request while busy must be refused, not queued.
    compare(svc.closeVault("keys"), false)
    compare(svc.lastResult.kind, "busy-op")
    compare(svc.openVault("/home/alex/vaults/other.vc", "other", "pw2", false), false)
    compare(svc._secret, "")

    // Panel close and session lock keep _secret empty.
    svc._secret = "should-be-cleared"
    svc.panelOpen = false
    compare(svc._secret, "")
    svc._secret = "should-be-cleared-lock"
    svc.handleSessionLockedChanged(true)
    compare(svc._secret, "")

    pendingProc.finish(0, "", "")
    compare(svc.busy, false)
    compare(svc.awaitingPolkit, false)
  }

  // W3.1: a status CLI that never exits must be stopped after the timeout, the
  // error must be shown, and close-on-lock must go on with the last known state.
  function test_statusTimeoutLetsCloseOnLockContinue() {
    var closed = []
    var statusCalls = 0
    var hungProc = null
    var svc = createService({
      files: { "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open" },
      settings: { closeOnLock: true },
      handler: function(argv, stdin, proc) {
        if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        if (argv.indexOf("status") !== -1) {
          statusCalls += 1
          if (statusCalls === 1) {
            return { exitCode: 0, stdout: JSON.stringify({ schema: 1, version: "0.6.2",
              open: [{ name: "a", vault: "/home/alex/a.vc", mountpoint: "/m/a", mapping: "m", fs: "exfat", read_only: false, uid: 1000 }],
              vaults: [] }) }
          }
          hungProc = proc
          return { async: true } // never exits on its own
        }
        if (argv[0] === "/usr/bin/pkexec") { closed.push(argv[argv.length - 1]); return { exitCode: 0 } }
        return { exitCode: 0, stdout: "" }
      }
    })
    svc._statusTimeoutMsOverride = 60
    svc.probeEnvironment()
    compare(svc.openCount, 1)
    compare(svc.statusTimedOut, false)

    var notes = []
    svc.notificationRequested.connect(function() { notes.push(svc.takeLockNotice() + "|" + svc.takeLockCheckFailed()) })
    // Lock while the second status hangs: the wait must end at the timeout.
    svc.handleSessionLockedChanged(true)
    compare(svc.refreshing, true)
    tryCompare(svc, "statusTimedOut", true, 3000)
    compare(svc.refreshing, false)
    verify(svc.statusError !== "")
    // Close-on-lock continued with the last known state and said the check failed.
    compare(closed, ["a"])
    compare(notes.length, 1)
    compare(notes[0], "|true")
    verify(hungProc !== null)
    verify(hungProc.signals.indexOf(15) !== -1, "the hung status process was not signalled")
  }

  // W3.1: exit 124/137 from the timeout(1) wrapper maps to the timeout error.
  function test_statusWrapperExitCodesMapToTimeout() {
    var svc = createService({
      files: { "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open" },
      handler: makeReadyHandler({ statusExit: 124, statusJson: "", statusErr: "" })
    })
    svc.probeEnvironment()
    compare(svc.statusTimedOut, true)
    verify(svc.statusError !== "")
  }

  // W3.2: status output over the limit is rejected; the wrapper caps the read
  // at MAX_STATUS_BYTES + 1 (asserted on the argv) and the service re-checks
  // the collected length before parsing.
  function test_statusOutputReadIsBounded() {
    var seenArgv = null
    var huge = '{"schema":1,"version":"0.6.2","open":[],"vaults":[]}' + " ".repeat(300000)
    var svc = createService({
      files: { "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open" },
      handler: function(argv, stdin, proc) {
        if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        if (argv.indexOf("status") !== -1) { seenArgv = argv.slice(0); return { exitCode: 0, stdout: huge } }
        return { exitCode: 0, stdout: "" }
      }
    })
    svc.probeEnvironment()
    verify(seenArgv !== null)
    compare(seenArgv[0], "/usr/bin/timeout")
    verify(seenArgv.indexOf("/usr/bin/bash") !== -1)
    var script = seenArgv[seenArgv.indexOf("-c") + 1]
    verify(script.indexOf("/usr/bin/head -c " + (Model.MAX_STATUS_BYTES + 1)) !== -1, "stdout cap missing from the wrapper script")
    verify(script.indexOf("pipefail") !== -1, "pipefail missing from the wrapper script")
    compare(svc.statusTimedOut, false)
    verify(svc.statusError.indexOf("256 KiB") !== -1, "oversized status output was not rejected: " + svc.statusError)
    compare(svc.openVaults.length, 0)
  }

  // W3.2: vaults.json is size-probed before the FileView reads it; a file over
  // the limit is never read in full.
  // The bounded reader's cap (maxBytes + 1) for the last read of path, or -1.
  function boundedReadCap(path) {
    var procs = Quickshell.startedProcesses
    for (var i = procs.length - 1; i >= 0; i--) {
      var c = procs[i].command
      var at = c.indexOf("oppacrypt-read")
      if (at !== -1 && c[at + 1] === path) return parseInt(c[at + 2], 10)
    }
    return -1
  }

  // GHSA-qj8r-xrhw-x4p7: the read itself is bounded, not a size check before
  // it. No FileView reads vaults.json; the bounded reader reads at most
  // MAX_VAULTS_BYTES + 1 bytes, so the parser reports the file too big.
  function test_vaultsJsonReadIsBounded() {
    var configPath = "/home/alex/.config/oppacrypt/vaults.json"
    var huge = '{"version":1,"vaults":[]}' + " ".repeat(70000)
    var files = {}
    files[configPath] = huge
    var svc = createService({
      files: files,
      handler: function(argv, stdin, proc) { return { exitCode: 0, stdout: "" } }
    })
    svc.loadVaultsConfig()
    compare(svc.vaultsFileDamaged, true)
    compare(svc.vaultsFileError, "file exceeds 64 KiB limit")
    compare(boundedReadCap(configPath), Model.MAX_VAULTS_BYTES + 1, "vaults.json was not read through the bounded reader")
    verify(Quickshell.fileLoads.indexOf(configPath) === -1, "the oversized file was read by a FileView")
    compare(svc.saveVaultsConfig([]), false)

    // Positive control: a small file is read normally, through the reader.
    var smallFiles = {}
    smallFiles[configPath] = '{"version":1,"vaults":[{"path":"/home/alex/a.vc","label":"A","readOnly":false}]}'
    var svc2 = createService({
      files: smallFiles,
      handler: function(argv, stdin, proc) { return { exitCode: 0, stdout: "" } }
    })
    svc2.loadVaultsConfig()
    compare(svc2.vaultsFileDamaged, false)
    compare(svc2.configuredVaults.length, 1)
    compare(boundedReadCap(configPath), Model.MAX_VAULTS_BYTES + 1, "the small file was not read through the bounded reader")
    verify(Quickshell.fileLoads.indexOf(configPath) === -1, "the small file was read by a FileView")
  }
}
