import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "../.." as Plugin
import "../../components" as Components

// Regressions from the audit before the first release. Each one failed on the code it was written for.
Item {
  id: host
  width: 440
  height: 700

  TestCase {
    id: tc
    name: "OppacryptAudit"
    when: windowShown

    readonly property string policy: "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy"
    readonly property string config: "/home/alex/.config/oppacrypt/vaults.json"

    Component { id: serviceComp; Plugin.Service {} }
    Component { id: contentComp; Components.VaultPanelContent { anchors.fill: parent } }

    function openEntry(name, uid) {
      return { name: name, vault: "/home/alex/" + name + ".vc", mountpoint: "/home/alex/Oppacrypt/" + name,
               mapping: "oppacrypt-" + name, fs: "exfat", read_only: false, uid: uid === undefined ? 1000 : uid }
    }

    // ctx.open is what status reports; ctx.priv answers open, close and create.
    function makeService(ctx, settings) {
      Quickshell.reset()
      var files = {}
      files[policy] = "dev.0xwulf.oppacrypt.open"
      Quickshell.fileContents = files
      Quickshell.processHandler = function(argv, stdin, proc) {
        if (argv[1] === "version") return ctx.version || { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        if (argv.indexOf("status") !== -1) {
          if (ctx.status) return ctx.status
          return { exitCode: 0, stdout: JSON.stringify({ schema: 1, version: "0.6.2", open: ctx.open || [], vaults: [] }) }
        }
        if (argv[0] === "/usr/bin/pkexec") return ctx.priv ? ctx.priv(argv, proc) : { exitCode: 0 }
        if (argv[0] === "/usr/bin/test") return { exitCode: 1 }
        return ctx.other ? ctx.other(argv) : { exitCode: 0 }
      }
      return createTemporaryObject(serviceComp, tc, {
        _uidOverride: 1000, _runDirOverride: ctx.runDir || "/nonexistent", settings: settings || {}
      })
    }

    function test_missingCliShowsSetup() {
      var svc = makeService({})
      Quickshell.missingPrograms = ["/usr/local/bin/oppacrypt-cli"]
      svc.panelOpen = true
      compare(svc.probed, true)
      compare(svc.needsSetup, true)
      compare(svc.setupInfo.reason, "missing-cli")
    }

    function test_missingPkexecDoesNotLockTheUi() {
      var svc = makeService({})
      Quickshell.missingPrograms = ["/usr/bin/pkexec"]
      svc.panelOpen = true
      svc.openVault("/home/alex/keys.vc", "keys", "pw", false)
      compare(svc.busy, false)
      compare(svc._secret, "")
      compare(svc.lastResult.kind, "not-authorized")
    }

    function test_knowsOpenVaultsBeforeThePanelOpens() {
      var svc = makeService({ open: [openEntry("keys")] })
      tryCompare(svc, "openCount", 1)
    }

    function test_unreadableVaultListIsNeverOverwritten() {
      var svc = makeService({})
      var errs = {}
      errs[config] = FileViewError.PermissionDenied
      Quickshell.fileErrors = errs
      svc.panelOpen = true
      compare(svc.vaultsFileDamaged, true)
      compare(svc.addVault("/home/alex/a.vc", "A", false).ok, false)
    }

    function test_failedSaveIsReportedAndUndone() {
      var svc = makeService({ other: function() { return { exitCode: 1 } } })
      svc.panelOpen = true
      svc.addVault("/home/alex/a.vc", "A", false)
      compare(svc.configuredVaults.length, 0)
      compare(svc.lastResult.messageKey, "vaults.saveFailed")
    }

    function test_closeAllReportsEveryFailure() {
      var svc = makeService({ open: [openEntry("a"), openEntry("b")],
        priv: function(argv) { return { exitCode: argv[3] === "a" ? 127 : 0 } } })
      svc.panelOpen = true
      svc.closeAllOwnedVaults(false)
      compare(svc.lastResult.kind, "not-authorized")
    }

    function test_lockReportsVaultsItCouldNotClose() {
      var notes = []
      var svc = makeService({ open: [openEntry("a")], priv: function() { return { exitCode: 1 } } }, { closeOnLock: true })
      svc.panelOpen = true
      svc.notificationRequested.connect(function() { notes.push(svc.takeLockNotice()) })
      svc.handleSessionLockedChanged(true)
      compare(notes.length, 1)
      compare(notes[0], "a")
      compare(svc.takeLockNotice(), "")
    }

    function test_lockClosesVaultsOpenedInATerminal() {
      var closed = []
      var ctx = { open: [], priv: function(argv) { closed.push(argv[3]); ctx.open = []; return { exitCode: 0 } } }
      var svc = makeService(ctx, { closeOnLock: true })
      svc.panelOpen = true
      svc.panelOpen = false
      ctx.open = [openEntry("term")]
      svc.handleSessionLockedChanged(true)
      compare(closed, ["term"])
    }

    function test_lockDuringAnOperationClosesAfterIt() {
      var closed = [], pending = null
      var ctx = { open: [openEntry("a")], priv: function(argv, proc) {
        if (argv[2] === "open") { pending = proc; return { async: true } }
        closed.push(argv[3]); ctx.open = []; return { exitCode: 0 }
      } }
      var svc = makeService(ctx, { closeOnLock: true })
      svc.panelOpen = true
      svc.openVault("/home/alex/b.vc", "b", "pw", false)
      svc.handleSessionLockedChanged(true)
      compare(closed.length, 0)
      pending.finish(0, "", "")
      compare(closed, ["a"])
    }

    // pkexec waits for the admin password as long as nobody answers. Until it
    // runs as root it can be ended, and the open vault must not wait for it.
    function test_lockDoesNotWaitForAPasswordPrompt() {
      var closed = []
      var ctx = { open: [openEntry("a")], priv: function(argv, proc) {
        if (argv[2] === "open") {
          proc.onSignal = function() { proc.onSignal = null; proc.finish(143, "", "") }
          return { async: true }
        }
        closed.push(argv[3]); ctx.open = []; return { exitCode: 0 }
      } }
      var svc = makeService(ctx, { closeOnLock: true })
      svc.panelOpen = true
      svc.openVault("/home/alex/b.vc", "b", "pw", false)
      svc.handleSessionLockedChanged(true)
      compare(closed, ["a"])
    }

    function test_promptStaysWithoutCloseOnLock() {
      var signalled = 0
      var svc = makeService({ priv: function(argv, proc) { proc.onSignal = function() { signalled += 1 }; return { async: true } } })
      svc.panelOpen = true
      svc.openVault("/home/alex/b.vc", "b", "pw", false)
      svc.handleSessionLockedChanged(true)
      compare(signalled, 0)
    }

    function test_lockSaysSoWhenItCannotCheck() {
      var checks = []
      var ctx = { open: [] }
      var svc = makeService(ctx, { closeOnLock: true })
      svc.panelOpen = true
      svc.notificationRequested.connect(function() { checks.push(svc.takeLockNotice() + "|" + svc.takeLockCheckFailed()) })
      ctx.status = { exitCode: 1, stderr: "broken" }
      svc.handleSessionLockedChanged(true)
      compare(checks, ["|true"])
      compare(svc.takeLockCheckFailed(), false)

      // Known vaults are still closed, and both things are said.
      checks = []
      svc.handleSessionLockedChanged(false)
      ctx.status = null
      ctx.open = [openEntry("a")]
      ctx.priv = function() { return { exitCode: 4 } }
      svc.refreshStatus()
      ctx.status = { exitCode: 1, stderr: "broken" }
      svc.handleSessionLockedChanged(true)
      compare(checks, ["a|true"])
    }

    function test_typedPasswordIsWiped_data() {
      return [{ tag: "panel close", lock: false }, { tag: "screen lock", lock: true }]
    }
    function test_typedPasswordIsWiped(data) {
      var svc = makeService({})
      svc.panelOpen = true
      var view = createTemporaryObject(contentComp, host, { service: svc })
      view.beginUnlock({ path: "/home/alex/keys.vc", name: "keys", label: "keys" }, false)
      var input = findChild(view, "passwordInput")
      input.text = "half-typed"
      if (data.lock) svc.handleSessionLockedChanged(true)
      else svc.panelOpen = false
      compare(input.text, "")

      svc.panelOpen = true
      svc.handleSessionLockedChanged(false)
      view.openCreateMode()
      findChild(view, "createPassword1").text = "half"
      findChild(view, "createPassword2").text = "half"
      if (data.lock) svc.handleSessionLockedChanged(true)
      else svc.panelOpen = false
      compare(findChild(view, "createPassword1").text, "")
      compare(findChild(view, "createPassword2").text, "")
    }

    function test_failedCreateSaysWhy() {
      var svc = makeService({ priv: function() { return { exitCode: 1, stderr: "no such folder" } } })
      svc.panelOpen = true
      var view = createTemporaryObject(contentComp, host, { service: svc })
      view.openCreateMode()
      findChild(view, "createPathInput").text = "/home/alex/nope/new.vc"
      findChild(view, "createPassword1").text = "long-enough-password"
      findChild(view, "createPassword2").text = "long-enough-password"
      findChild(view, "createSubmitButton").clicked()
      compare(view.mode, "create")
      compare(findChild(view, "resultBanner").visible, true)
    }

    function test_statusFailureIsShown() {
      var svc = makeService({ status: { exitCode: 1, stderr: "boom" } })
      svc.panelOpen = true
      var view = createTemporaryObject(contentComp, host, { service: svc })
      compare(findChild(view, "statusErrorBanner").visible, true)
    }

    function test_focusReturnsToThePasswordField() {
      var svc = makeService({ priv: function() { return { exitCode: 3 } } })
      svc.panelOpen = true
      var view = createTemporaryObject(contentComp, host, { service: svc })
      view.beginUnlock({ path: "/home/alex/keys.vc", name: "keys", label: "keys" }, false)
      findChild(view, "passwordInput").text = "wrong"
      findChild(view, "passwordSubmitButton").clicked()
      // KeyboardPanel does this when polkit's window is gone.
      view.keyTarget.forceActiveFocus()
      compare(findChild(view, "passwordInput").activeFocus, true)
    }

    // What Omarchy really gives a bar widget: the lock state is on bar, and
    // bar.shell.sessionLocked stays false for anything but a whole bar.
    Component {
      id: barComp
      QtObject {
        property bool sessionLocked: false
        property color barForeground: "#ffffff"
        property var shell: QtObject {
          property bool sessionLocked: false
          property var svc: null
          function serviceFor(id) { return id === "hexawulf.oppacrypt" ? svc : null }
        }
      }
    }
    Component { id: panelComp; Plugin.Panel {} }

    function makeMonitors(svc) {
      var out = []
      for (var i = 0; i < 2; i++) {
        var bar = createTemporaryObject(barComp, tc)
        bar.shell.svc = svc
        out.push(createTemporaryObject(panelComp, host, { bar: bar, settings: { closeOnLock: true } }))
      }
      return out
    }

    function test_lockReachesTheServiceOnceFromTwoMonitors() {
      var closed = []
      var ctx = { open: [openEntry("a")], priv: function(argv) { closed.push(argv[3]); return { exitCode: 4 } } }
      var svc = makeService(ctx)
      var panels = makeMonitors(svc)
      for (var i = 0; i < 2; i++) panels[i].bar.sessionLocked = true
      compare(closed, ["a"])
      compare(Quickshell.detachedCalls.length, 1)
      // LOGGING-001: critical, so the card waits behind the lock screen.
      compare(Quickshell.detachedCalls[0].slice(0, 3), ["omarchy-notification-send", "-u", "critical"])
      verify(Quickshell.detachedCalls[0][4].indexOf("a") !== -1)
    }

    function test_secondMonitorDoesNotCloseTheFirstPanel() {
      var svc = makeService({})
      var panels = makeMonitors(svc)
      panels[0].open()
      compare(svc.panelOpen, true)
      panels[1].settings = { closeOnLock: false }
      compare(svc.panelOpen, true)
      panels[0].close()
      compare(svc.panelOpen, false)
    }

    function test_openOfAVaultInUseExplainsItself() {
      var svc = makeService({ priv: function() { return { exitCode: 4 } } })
      svc.panelOpen = true
      svc.openVault("/home/alex/keys.vc", "keys", "pw", false)
      compare(svc.lastResult.messageKey, "result.busyOpen")
    }
  }
}
