import QtQuick
import QtTest
import Quickshell
import "../.." as Plugin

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
      _runDirOverride: "/nonexistent"
    })
  }

  function makeReadyHandler(extra) {
    return function(argv, stdin, proc) {
      if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
      if (argv[1] === "status") {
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

  function test_idleStartsNoProcesses() {
    var svc = createService({ handler: makeReadyHandler() })
    compare(svc.panelOpen, false)
    compare(Quickshell.startedProcesses.length, 0)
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
    compare(Quickshell.startedProcesses.length, 0)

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
      compare(seenArgv[0], "pkexec")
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
}
