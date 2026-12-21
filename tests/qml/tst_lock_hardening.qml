import QtQuick
import QtTest
import Quickshell
import "../.." as Plugin

// Close-on-lock must not be held back by a hung status check, by a stream of
// IPC close requests, or by a CLI that is not ready (security audit 2026-12-21).
TestCase {
  id: tc
  name: "OppacryptLockHardening"

  Component {
    id: serviceComp
    Plugin.Service {}
  }

  property var current: null
  function cleanup() { current = null }

  readonly property var openA: ({ name: "a", vault: "/home/alex/a.vc", mountpoint: "/home/alex/Oppacrypt/a",
    mapping: "oppacrypt-a", fs: "exfat", read_only: false, uid: 1000 })

  function statusJson(open) {
    return JSON.stringify({ schema: 1, version: "0.6.2", open: open, vaults: [] })
  }

  function makeService(opts) {
    Quickshell.reset()
    Quickshell.fileContents = opts.noPolicy ? {} : {
      "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open"
    }
    Quickshell.processHandler = opts.handler
    return createTemporaryObject(serviceComp, tc, {
      settings: { closeOnLock: true },
      _uidOverride: 1000,
      _autoInit: false,
      _runDirOverride: "/nonexistent"
    })
  }

  function isClose(argv) {
    return argv.indexOf("close") !== -1 && argv.indexOf("status") === -1
  }

  function findTimer(obj, interval) {
    var kids = [].concat(obj.data || [], obj.resources || [])
    for (var i = 0; i < kids.length; i++) {
      var k = kids[i]
      if (k && String(k).indexOf("QQmlTimer") === 0 && k.interval === interval) return k
    }
    return null
  }

  // LOGIC-001: with the panel open, each status run that ends asks for the
  // next one. When every run hangs, close-on-lock used to wait forever.
  function test_lockClosesWhilePanelOpenAndStatusHangs() {
    var statusCalls = 0
    var closed = []
    var svc = makeService({
      handler: function(argv, stdin, proc) {
        if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        if (argv.indexOf("status") !== -1) {
          statusCalls += 1
          if (statusCalls === 1) return { exitCode: 0, stdout: tc.statusJson([tc.openA]) }
          // Hangs until the timeout's TERM, then exits like timeout(1) does.
          proc.onSignal = function(n) { if (n === 15) Qt.callLater(function() { proc.finish(143, "", "") }) }
          // While it hangs, the panel's 3-second timer asks for a refresh.
          Qt.callLater(function() { if (tc.current) tc.current.refreshStatus() })
          return { async: true }
        }
        if (tc.isClose(argv)) { closed.push(argv[argv.length - 1]); return { exitCode: 0 } }
        return { exitCode: 0, stdout: "" }
      }
    })
    svc._statusTimeoutMsOverride = 60
    tc.current = svc
    svc.probeEnvironment()
    compare(svc.openCount, 1)
    // Opening the panel starts a status run that hangs.
    svc.panelOpen = true
    compare(svc.refreshing, true)
    var notes = []
    svc.notificationRequested.connect(function() { notes.push(svc.takeLockNotice() + "|" + svc.takeLockCheckFailed()) })
    svc.handleSessionLockedChanged(true)
    // One timeout is enough: the close goes on with the last known state.
    tryVerify(function() { return closed.length === 1 }, 2000, "close-on-lock never ran")
    compare(closed, ["a"])
    tryVerify(function() { return notes.length === 1 }, 2000)
    compare(notes[0], "|true")
  }

  function test_panelRefreshTimerStopsWhileLocked() {
    var svc = makeService({
      handler: function(argv) {
        if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        if (argv.indexOf("status") !== -1) return { exitCode: 0, stdout: tc.statusJson([]) }
        return { exitCode: 0, stdout: "" }
      }
    })
    svc.probeEnvironment()
    svc.panelOpen = true
    var timer = findTimer(svc, 3000)
    verify(timer !== null, "panel refresh timer not found")
    compare(timer.running, true)
    svc.handleSessionLockedChanged(true)
    compare(timer.running, false)
    svc.handleSessionLockedChanged(false)
    compare(timer.running, true)
  }

  // AUTHZ-001: behind the lock screen a close request can only come over
  // IPC. It is refused, so it cannot keep the service busy.
  function test_ipcCloseRefusedWhileLocked() {
    var closed = []
    var svc = makeService({
      handler: function(argv) {
        if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        if (argv.indexOf("status") !== -1) return { exitCode: 0, stdout: tc.statusJson([tc.openA]) }
        if (tc.isClose(argv)) { closed.push(argv[argv.length - 1]); return { exitCode: 0 } }
        return { exitCode: 0, stdout: "" }
      }
    })
    svc.settings = { closeOnLock: false }
    svc.probeEnvironment()
    svc.handleSessionLockedChanged(true)
    compare(svc.closeVault("a"), false)
    compare(svc.closeAllOwnedVaults(false), false)
    compare(closed.length, 0)
    compare(svc.busy, false)
    // After unlock the same calls work again.
    svc.handleSessionLockedChanged(false)
    compare(svc.closeVault("a"), true)
    compare(closed, ["a"])
  }

  // LOGGING-002: when the CLI is installed but not ready (here: the polkit
  // policy is missing), nothing can be closed; the user must be told.
  function test_lockNoticeWhenCliNotReady() {
    var started = 0
    var svc = makeService({
      noPolicy: true,
      handler: function(argv) {
        if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        if (tc.isClose(argv)) started += 1
        return { exitCode: 0, stdout: "" }
      }
    })
    svc.probeEnvironment()
    verify(svc.needsSetup, "setup should be needed without the policy")
    var notes = []
    svc.notificationRequested.connect(function() { notes.push(svc.takeLockNotice() + "|" + svc.takeLockCheckFailed()) })
    svc.handleSessionLockedChanged(true)
    compare(started, 0)
    compare(notes, ["|true"])
  }

  // Without the CLI and with nothing seen open, a lock stays silent.
  function test_lockSilentWithoutCli() {
    var svc = makeService({
      handler: function(argv) {
        if (argv[1] === "version") return { exitCode: 127, stdout: "" }
        return { exitCode: 0, stdout: "" }
      }
    })
    svc.probeEnvironment()
    compare(svc.cliFound, false)
    var notes = 0
    svc.notificationRequested.connect(function() { notes += 1 })
    svc.handleSessionLockedChanged(true)
    compare(notes, 0)
  }
}
