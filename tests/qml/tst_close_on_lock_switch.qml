import QtQuick
import QtTest
import Quickshell
import "../.." as Plugin
import "../../components" as Components
import "../../lib/Model.js" as Model

// The panel's close-on-lock switch: the service saves through
// `omarchy bar set`, and the value comes back through settings.
Item {
  id: host
  width: 440
  height: 600

  TestCase {
    id: tc
    name: "OppacryptCloseOnLockSwitch"
    when: windowShown

    Component {
      id: serviceComp
      Plugin.Service {}
    }

    Component {
      id: fakeServiceComp
      QtObject {
        property bool needsSetup: false
        property var rows: []
        property var cryptomatorRows: []
        property bool cryptomatorInstalled: false
        property int openCount: 0
        property bool busy: false
        property var lastResult: null
        property bool closeOnLockShown: false
        property bool closeOnLockSaving: false
        property var calls: []
        signal operationFinished(string action, int exitCode, string kind, bool focusPassword)
        signal wipeRequested()
        function clearLastResult() { lastResult = null }
        function setCloseOnLock(on) {
          calls = calls.concat([on])
          return true
        }
      }
    }

    // A service as the panel tests use it, without the switch API.
    Component {
      id: oldFakeServiceComp
      QtObject {
        property bool needsSetup: false
        property var rows: []
        property int openCount: 0
        property bool busy: false
        property var lastResult: null
        signal operationFinished(string action, int exitCode, string kind, bool focusPassword)
        signal wipeRequested()
        function clearLastResult() { lastResult = null }
      }
    }

    Component {
      id: contentComp
      Components.VaultPanelContent {
        anchors.fill: parent
      }
    }

    property var saveHandler: null

    function makeService(settingsObj, openList) {
      Quickshell.reset()
      Quickshell.fileContents = {
        "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open"
      }
      Quickshell.processHandler = function(argv, stdin, proc) {
        if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        if (argv.indexOf("status") !== -1) {
          return { exitCode: 0, stdout: JSON.stringify({ schema: 1, version: "0.6.2", open: openList || [], vaults: [] }) }
        }
        if (argv.indexOf(Model.OMARCHY_BAR_BIN) !== -1 && typeof tc.saveHandler === "function") {
          return tc.saveHandler(argv, proc)
        }
        return { exitCode: 0, stdout: "" }
      }
      var svc = createTemporaryObject(serviceComp, tc, {
        settings: settingsObj || {},
        _uidOverride: 1000,
        _autoInit: false,
        _runDirOverride: "/nonexistent"
      })
      svc.probeEnvironment()
      return svc
    }

    function saveCalls() {
      var out = []
      for (var i = 0; i < Quickshell.startedProcesses.length; i++) {
        var argv = Quickshell.startedProcesses[i].command
        if (argv.indexOf(Model.OMARCHY_BAR_BIN) !== -1) out.push(argv)
      }
      return out
    }

    function cleanup() {
      saveHandler = null
    }

    function test_saveRunsOmarchyBarSetWithFixedArgv() {
      var svc = null
      saveHandler = function(argv, proc) {
        // Omarchy hands the new settings back before the command ends.
        svc.settings = { closeOnLock: argv[10] === "true" }
        return { exitCode: 0 }
      }
      svc = makeService({})
      compare(svc.closeOnLockShown, false)
      verify(svc.setCloseOnLock(true))
      var calls = saveCalls()
      compare(calls.length, 1)
      compare(calls[0], ["/usr/bin/timeout", "-s", "TERM", "-k", "1", "10",
        "/usr/bin/omarchy-bar", "set", "hexawulf.oppacrypt", "closeOnLock", "true", "--json"])
      compare(svc.closeOnLock, true)
      compare(svc.closeOnLockShown, true)
      compare(svc.closeOnLockSaving, false)
      compare(svc._closeOnLockPending, false)
      compare(svc.lastResult, null)

      verify(svc.setCloseOnLock(false))
      compare(saveCalls()[1][10], "false")
      compare(svc.closeOnLock, false)
      compare(svc.closeOnLockShown, false)
    }

    function test_switchShowsTheAskedValueUntilSettingsArrive() {
      var pending = null
      saveHandler = function(argv, proc) { pending = proc; return { async: true } }
      var svc = makeService({ closeOnLock: false })
      verify(svc.setCloseOnLock(true))
      compare(svc.closeOnLockSaving, true)
      compare(svc.closeOnLockShown, true)
      compare(svc.closeOnLock, false)

      // A second press while saving starts nothing.
      verify(!svc.setCloseOnLock(false))
      compare(saveCalls().length, 1)

      // The command ends before Omarchy hands the settings back.
      pending.finish(0, "", "")
      compare(svc.closeOnLockSaving, false)
      compare(svc.closeOnLockShown, true)
      compare(svc.lastResult, null)

      svc.settings = { closeOnLock: true }
      compare(svc.closeOnLock, true)
      compare(svc._closeOnLockPending, false)
      // A later hand edit of shell.json shows at once.
      svc.settings = { closeOnLock: false }
      compare(svc.closeOnLockShown, false)
    }

    function test_lockFollowsTheSavedSettingNotTheSwitch() {
      var closes = []
      var pending = null
      saveHandler = function(argv, proc) { pending = proc; return { async: true } }
      var open = [{ name: "keys", vault: "/home/alex/keys.vc", mountpoint: "/home/alex/Oppacrypt/keys", mapping: "oppacrypt-keys", fs: "exfat", read_only: false, uid: 1000 }]
      var svc = makeService({ closeOnLock: false }, open)
      var before = Quickshell.startedProcesses.length
      verify(svc.setCloseOnLock(true))
      compare(svc.closeOnLockShown, true)
      svc.handleSessionLockedChanged(true)
      for (var i = before; i < Quickshell.startedProcesses.length; i++) {
        if (Quickshell.startedProcesses[i].command.indexOf("close") !== -1) closes.push(i)
      }
      compare(closes.length, 0)
      pending.finish(0, "", "")
    }

    function test_failedSaveRevertsAndExplains() {
      var cases = [
        { name: "exit 1", res: { exitCode: 1 } },
        { name: "timeout 124", res: { exitCode: 124 } }
      ]
      for (var i = 0; i < cases.length; i++) {
        var r = cases[i].res
        saveHandler = function(argv, proc) { return r }
        var svc = makeService({ closeOnLock: false })
        verify(svc.setCloseOnLock(true), cases[i].name)
        compare(svc.closeOnLockSaving, false, cases[i].name)
        compare(svc.closeOnLockShown, false, cases[i].name)
        compare(svc.closeOnLock, false, cases[i].name)
        compare(svc.lastResult.messageKey, "settings.saveFailed", cases[i].name)
        compare(svc.lastResult.neutral, false, cases[i].name)
      }
    }

    function test_killedSaveCountsAsFailed() {
      var pending = null
      saveHandler = function(argv, proc) { pending = proc; return { async: true } }
      var svc = makeService({ closeOnLock: true })
      verify(svc.setCloseOnLock(false))
      compare(svc.closeOnLockShown, false)
      pending.finish(9, "", "", true)
      compare(svc.closeOnLockShown, true)
      compare(svc.lastResult.messageKey, "settings.saveFailed")
    }

    function test_missingTimeoutCountsAsFailedAndRetryClearsTheMessage() {
      var svc = makeService({ closeOnLock: false })
      Quickshell.missingPrograms = ["/usr/bin/timeout"]
      verify(svc.setCloseOnLock(true))
      compare(svc.closeOnLockSaving, false)
      compare(svc.closeOnLockShown, false)
      compare(svc.lastResult.messageKey, "settings.saveFailed")

      Quickshell.missingPrograms = []
      saveHandler = function(argv, proc) { svc.settings = { closeOnLock: true }; return { exitCode: 0 } }
      verify(svc.setCloseOnLock(true))
      compare(svc.lastResult, null)
      compare(svc.closeOnLockShown, true)
    }

    function test_panelSwitchClickLabelAndKey() {
      var svc = createTemporaryObject(fakeServiceComp, tc, {})
      var view = createTemporaryObject(contentComp, host, { service: svc })
      var row = findChild(view, "closeOnLockRow")
      var sw = findChild(view, "closeOnLockSwitch")
      var label = findChild(view, "closeOnLockLabel")
      verify(row && sw && label)
      compare(row.visible, true)
      compare(sw.checked, false)
      compare(label.text, "Close vaults when the screen locks")

      mouseClick(sw)
      compare(svc.calls, [true])
      svc.closeOnLockShown = true
      compare(sw.checked, true)
      mouseClick(label)
      compare(svc.calls, [true, false])

      view.keyTarget.forceActiveFocus()
      wait(10)
      keyClick(Qt.Key_C)
      compare(svc.calls, [true, false, false])

      // Busy saving: clicks, taps and the key do nothing.
      svc.closeOnLockSaving = true
      compare(sw.busy, true)
      mouseClick(sw)
      mouseClick(label)
      keyClick(Qt.Key_C)
      compare(svc.calls.length, 3)
    }

    function test_panelSwitchOnlyInTheListWithAVaultKind() {
      var svc = createTemporaryObject(fakeServiceComp, tc, {})
      var view = createTemporaryObject(contentComp, host, { service: svc })
      var row = findChild(view, "closeOnLockRow")
      compare(row.visible, true)

      view.openAddMode()
      compare(view.mode, "add")
      compare(row.visible, false)
      view.toggleCloseOnLock()
      view.resetToList()
      compare(row.visible, true)

      svc.busy = true
      compare(row.visible, false)
      svc.busy = false

      // Neither oppacrypt-cli nor a Cryptomator vault: nothing to close.
      svc.needsSetup = true
      compare(row.visible, false)
      view.keyTarget.forceActiveFocus()
      wait(10)
      keyClick(Qt.Key_C)
      svc.cryptomatorRows = [{ id: "c1", name: "Docs", label: "Docs", path: "/home/alex/Docs", state: "locked", canClose: false }]
      compare(row.visible, true)
      // The add-mode call above went nowhere either.
      compare(svc.calls.length, 0)
    }

    function test_panelWithoutTheSwitchApiStaysQuiet() {
      var svc = createTemporaryObject(oldFakeServiceComp, tc, {})
      var view = createTemporaryObject(contentComp, host, { service: svc })
      var sw = findChild(view, "closeOnLockSwitch")
      compare(sw.checked, false)
      mouseClick(sw)
      view.keyTarget.forceActiveFocus()
      wait(10)
      keyClick(Qt.Key_C)
      compare(sw.checked, false)
    }
  }
}
