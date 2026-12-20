import QtQuick
import QtTest
import Quickshell
import "../.." as Plugin
import "../../components" as Components
import "../../lib/Model.js" as Model

Item {
  id: host
  width: 440
  height: 600

  TestCase {
    id: tc
    name: "OppacryptPanel"
    when: windowShown

  Component {
    id: fakeServiceComp
    QtObject {
      property bool probed: true
      property bool cliFound: true
      property string cliVersion: "0.6.2"
      property bool policyFound: true
      property var setupInfo: Model.setupState(cliFound, cliVersion, policyFound)
      property bool needsSetup: probed && setupInfo.needed
      property bool vaultsFileDamaged: false
      property string vaultsFileError: ""
      property var configuredVaults: []
      property var openVaults: []
      property var rows: []
      property int openCount: openVaults.length
      property bool busy: false
      property string activeOp: ""
      property string activeTarget: ""
      property bool awaitingPolkit: false
      property var lastResult: null
    property string statusError: ""

      property var calls: []
      signal operationFinished(string action, int exitCode, string kind, bool focusPassword)
    signal wipeRequested()

      function clearLastResult() { lastResult = null }
      function probeAndRefresh() { calls = calls.concat([["refresh"]]) }
      function openVault(path, name, pw, ro) {
        calls = calls.concat([["open", path, name, pw, ro]])
        return true
      }
      function closeVault(target) {
        calls = calls.concat([["close", target]])
        return true
      }
      function closeAllOwnedVaults(forLock) {
        calls = calls.concat([["close-all", forLock]])
        return true
      }
      function addVault(path, label, ro) {
        calls = calls.concat([["add", path, label, ro]])
        return { ok: true, errorKey: "" }
      }
      function removeVault(path) {
        calls = calls.concat([["remove", path]])
        return true
      }
      function openFolderFor(mp) {
        calls = calls.concat([["folder", mp]])
        return true
      }
    }
  }

  Component {
    id: contentComp
    Components.VaultPanelContent {
      anchors.fill: parent
    }
  }

  Component {
    id: panelComp
    Plugin.Panel {}
  }

  Component {
    id: iconComp
    Components.OppacryptIcon {}
  }

  function sampleRows() {
    var cfg = [
      { path: "/home/alex/vaults/keys.vc", label: "Personal Keys", readOnly: false },
      { path: "/home/alex/vaults/work.vc", label: "Work Vault", readOnly: false },
      { path: "/home/alex/vaults/elsewhere.vc", label: "VeraCrypt Vault", readOnly: false },
      { path: "/home/alex/vaults/missing.vc", label: "Old Archive", readOnly: false }
    ]
    var status = {
      open: [
        { name: "keys", vault: "/home/alex/vaults/keys.vc", mountpoint: "/home/alex/Oppacrypt/keys", fs: "exfat", readOnly: false, uid: 1000 },
        { name: "untracked", vault: "/home/alex/vaults/untracked.vc", mountpoint: "/home/alex/Oppacrypt/untracked", fs: "ext4", readOnly: true, uid: 1000 }
      ],
      vaults: [
        { path: "/home/alex/vaults/keys.vc", state: "open", name: "keys" },
        { path: "/home/alex/vaults/work.vc", state: "closed", name: "work" },
        { path: "/home/alex/vaults/elsewhere.vc", state: "open-elsewhere", name: "elsewhere" },
        { path: "/home/alex/vaults/missing.vc", state: "missing", name: "missing" }
      ]
    }
    return Model.mergeRows(cfg, status, 1000)
  }

  function test_setupStatesAndCopyCommand() {
    var reasons = [
      { cliFound: false, cliVersion: "", policyFound: false, want: "missing-cli", command: Model.INSTALL_COMMAND },
      { cliFound: true, cliVersion: "0.5.0", policyFound: true, want: "outdated-cli", command: Model.INSTALL_COMMAND },
      { cliFound: true, cliVersion: "0.6.2", policyFound: false, want: "missing-policy", command: Model.POLICY_COMMAND }
    ]
    for (var i = 0; i < reasons.length; i++) {
      var svc = createTemporaryObject(fakeServiceComp, tc, {
        cliFound: reasons[i].cliFound,
        cliVersion: reasons[i].cliVersion,
        policyFound: reasons[i].policyFound
      })
      var copiedCmd = ""
      var view = createTemporaryObject(contentComp, host, {
        service: svc,
        copyCallback: function(cmd) { copiedCmd = cmd }
      })
      compare(svc.setupInfo.reason, reasons[i].want)
      var setupCard = findChild(view, "setupCard")
      compare(setupCard.visible, true)
      var copyBtn = findChild(view, "setupCopyButton")
      copyBtn.clicked()
      compare(copiedCmd, reasons[i].command)
    }
  }

  function test_emptyStateShowsAddAndCreate() {
    var svc = createTemporaryObject(fakeServiceComp, tc, { rows: [] })
    var view = createTemporaryObject(contentComp, host, { service: svc })
    var empty = findChild(view, "emptyState")
    compare(empty.visible, true)
    var addBtn = findChild(view, "emptyAddButton")
    var createBtn = findChild(view, "emptyCreateButton")
    compare(addBtn.visible, true)
    compare(createBtn.visible, true)
  }

  function test_keyboardNavigationAndPasswordPrompt() {
    var svc = createTemporaryObject(fakeServiceComp, tc, {
      rows: sampleRows(),
      openVaults: [{ name: "keys", uid: 1000 }, { name: "untracked", uid: 1000 }]
    })
    var closedPanelCount = 0
    var view = createTemporaryObject(contentComp, host, { service: svc })
    view.closePanelRequested.connect(function() { closedPanelCount++ })

    view.keyTarget.forceActiveFocus()
    wait(10)
    compare(view.selectedIndex, 0)

    // Move down with Down arrow and j, up with k.
    keyClick(Qt.Key_Down)
    compare(view.selectedIndex, 1)
    keyClick(Qt.Key_J)
    compare(view.selectedIndex, 2)
    keyClick(Qt.Key_K)
    compare(view.selectedIndex, 1)

    // Row 1 is closed ("work"): Enter opens password prompt.
    keyClick(Qt.Key_Return)
    compare(view.mode, "password")
    compare(view.unlockName, "work")

    // Type password and submit; password field must clear immediately.
    var pwInput = findChild(view, "passwordInput")
    var revealBtn = findChild(view, "passwordRevealButton")
    compare(pwInput.revealed, false)
    revealBtn.clicked()
    compare(pwInput.revealed, true)

    pwInput.text = "vault-pw-123"
    var submitBtn = findChild(view, "passwordSubmitButton")
    submitBtn.clicked()
    compare(pwInput.text, "")
    compare(svc.calls.length, 1)
    compare(svc.calls[0][0], "open")
    compare(svc.calls[0][2], "work")
    compare(svc.calls[0][3], "vault-pw-123")

    // Wrong password (exit 3) keeps password mode, clears field and focuses it.
    svc.lastResult = Model.mapExitCode("open", 3, "wrong")
    svc.operationFinished("open", 3, "wrong-password", true)
    wait(10)
    compare(view.mode, "password")
    compare(pwInput.text, "")

    // Escape goes back one level (password -> list), second Escape closes panel.
    view.handleEscape()
    compare(view.mode, "list")
    compare(closedPanelCount, 0)
    view.keyTarget.forceActiveFocus()
    wait(10)
    keyClick(Qt.Key_Escape)
    compare(closedPanelCount, 1)

    // Row 0 is open ("keys"): Enter closes it.
    view.selectedIndex = 0
    view.keyTarget.forceActiveFocus()
    wait(10)
    keyClick(Qt.Key_Return)
    compare(svc.calls[svc.calls.length - 1][0], "close")
    compare(svc.calls[svc.calls.length - 1][1], "keys")

    // 'a' enters add mode, 'n' enters create mode.
    keyClick(Qt.Key_A)
    compare(view.mode, "add")
    view.resetToList()
    wait(10)
    keyClick(Qt.Key_N)
    compare(view.mode, "create")
  }

  function test_workingAndResultStates() {
    var svc = createTemporaryObject(fakeServiceComp, tc, {
      rows: sampleRows(),
      busy: true,
      activeOp: "open",
      activeTarget: "/home/alex/vaults/work.vc",
      awaitingPolkit: true
    })
    var view = createTemporaryObject(contentComp, host, { service: svc })
    var workingCard = findChild(view, "workingCard")
    compare(workingCard.visible, true)

    // Dismissed (126) is neutral, not an error.
    svc.busy = false
    svc.awaitingPolkit = false
    svc.lastResult = Model.mapExitCode("open", 126, "")
    var banner = findChild(view, "resultBanner")
    compare(banner.visible, true)
    compare(svc.lastResult.neutral, true)
  }

  // On a transparent bar the wallpaper can swallow the teal.
  function test_iconCanUseTheBarsTextColor() {
    Quickshell.reset()
    var bar = createTemporaryQmlObject("import QtQuick; QtObject { property var shell: null; property bool sessionLocked: false; property color barForeground: '#123456' }", tc)
    var panel = createTemporaryObject(panelComp, tc, { bar: bar })
    var icon = findChild(panel, "barIcon")
    compare(String(icon.color).toUpperCase(), "#008F8B")
    panel.settings = { matchBar: "true" }
    compare(String(icon.color).toUpperCase(), "#008F8B")
    panel.settings = { matchBar: true }
    compare(String(icon.color), "#123456")
    bar.barForeground = "#abcdef"
    compare(String(icon.color), "#abcdef")
  }

  function test_barButtonClickAndIconTeal() {
    Quickshell.reset()
    var panel = createTemporaryObject(panelComp, tc)
    var barBtn = findChild(panel, "barButton")
    compare(panel.opened, false)
    // Right click does nothing.
    barBtn.pressed(Qt.RightButton)
    compare(panel.opened, false)
    // Left click toggles panel.
    barBtn.pressed(Qt.LeftButton)
    compare(panel.opened, true)
    barBtn.pressed(Qt.LeftButton)
    compare(panel.opened, false)

    // Bar icon constant teal and distinct open/closed properties across sizes.
    var sizes = [12, 14, 16, 24]
    for (var i = 0; i < sizes.length; i++) {
      var ic = createTemporaryObject(iconComp, tc, { iconSize: sizes[i], open: i % 2 === 1 })
      compare(ic.width, sizes[i])
      compare(ic.height, sizes[i])
      compare(String(ic.tealColor).toUpperCase(), "#008F8B")
    }
  }
}
}
