import QtQuick
import QtTest
import Quickshell
import Quickshell.Services.SystemTray
import "../.." as Plugin
import "../../components" as Components
import "../../lib/Model.js" as Model
import "../../lib/Cryptomator.js" as Cryptomator

Item {
  id: host
  width: 440
  height: 760

  TestCase {
    id: tc
    name: "CryptomatorPanel"
    when: windowShown

    Component {
      id: fakeSvcComp
      QtObject {
        property var settings: ({})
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
        property var cryptomatorRows: []
        property bool cryptomatorPresent: cryptomatorRows.length > 0
        property bool cryptomatorLabelsDamaged: false
        property string cryptomatorLabelsError: ""
        property int openCount: {
          let n = openVaults.length
          for (let i = 0; i < cryptomatorRows.length; i++) {
            if (cryptomatorRows[i] && cryptomatorRows[i].isOpen) n += 1
          }
          return n
        }
        property bool busy: false
        property string activeOp: ""
        property string activeTarget: ""
        property bool awaitingPolkit: false
        property var lastResult: null
        property string statusError: ""
        property var calls: []

        signal operationFinished(string action, int exitCode, string kind, bool focusPassword)
        signal wipeRequested()
        signal notificationRequested()

        function clearLastResult() { lastResult = null }
        function probeAndRefresh() { calls = calls.concat([["refresh"]]) }
        function openVault(p, n, pw, ro) { calls = calls.concat([["open", n]]); return true }
        function closeVault(t) { calls = calls.concat([["close", t]]); return true }
        function closeAllOwnedVaults(fl) { calls = calls.concat([["close-all", fl]]); return true }
        function addVault() { return { ok: true, errorKey: "" } }
        function removeVault() { return true }
        function openFolderFor(mp) { calls = calls.concat([["folder", mp]]); return true }
        function unlockCryptomator(id) { calls = calls.concat([["cm-unlock", id]]); return { ok: true, action: "tray-unlock", messageKey: "" } }
        function lockCryptomator(id) { calls = calls.concat([["cm-lock", id]]); return { ok: true, messageKey: "" } }
        function showCryptomatorInApp(id) { calls = calls.concat([["cm-show", id]]); return { ok: true, messageKey: "" } }
        function openCryptomatorFolder(id) { calls = calls.concat([["cm-folder", id]]); return true }
        function setCryptomatorLabel(id, lbl) { calls = calls.concat([["cm-label", id, lbl]]); return { ok: true, errorKey: "" } }
        function takeLockNotice() { return "" }
      }
    }

    Component {
      id: contentComp
      Components.VaultPanelContent { anchors.fill: parent }
    }

    Component {
      id: barComp
      QtObject {
        property bool sessionLocked: false
        property color barForeground: "#ffffff"
        property var shell: QtObject {
          property var svc: null
          function serviceFor(id) { return id === "hexawulf.oppacrypt" ? svc : null }
        }
      }
    }

    Component { id: panelComp; Plugin.Panel {} }

    function sampleOppaRows() {
      return Model.mergeRows(
        [{ path: "/home/alex/vaults/keys.vc", label: "Personal Keys", readOnly: false }],
        { open: [], vaults: [{ path: "/home/alex/vaults/keys.vc", state: "closed", name: "keys" }] },
        1000
      )
    }

    function sampleCmRows() {
      let vaults = [
        { id: "c1", path: "/home/alex/cm/locked", displayName: "CM Locked", menuName: "CM Locked", mountPoint: "" },
        { id: "c2", path: "/home/alex/cm/open", displayName: "CM Open", menuName: "CM Open", mountPoint: "" },
        { id: "c3", path: "/home/alex/cm/busy", displayName: "CM Busy", menuName: "CM Busy", mountPoint: "" },
        { id: "c4", path: "/home/alex/cm/dupA", displayName: "Shared", menuName: "Shared", mountPoint: "" },
        { id: "c5", path: "/home/alex/cm/dupB", displayName: "Shared", menuName: "Shared", mountPoint: "" }
      ]
      let menu = [
        { text: "CM Locked", hasChildren: true, children: ["Unlock"] },
        { text: "* CM Open", hasChildren: true, children: ["Lock", "Reveal"] },
        { text: "CM Busy", hasChildren: false, children: [] },
        { text: "Shared", hasChildren: true, children: ["Unlock"] },
        { text: "* Shared", hasChildren: true, children: ["Lock", "Reveal"] }
      ]
      return Cryptomator.mergeRows(vaults, {}, menu, true, ["/home/alex/.local/share/Cryptomator/mnt/CM Open"], "/home/alex")
    }

    function test_cryptomatorHiddenWhenAbsentAndShrinksEmptyWhenOnlyCm() {
      // No Cryptomator vaults: full empty state shown, section hidden.
      let svcEmpty = createTemporaryObject(fakeSvcComp, tc, { rows: [], cryptomatorRows: [] })
      let viewEmpty = createTemporaryObject(contentComp, host, { service: svcEmpty })
      compare(findChild(viewEmpty, "emptyState").visible, true)
      compare(findChild(viewEmpty, "compactOppacryptEmpty").visible, false)
      compare(findChild(viewEmpty, "cryptomatorSection").visible, false)

      // Cryptomator vaults only: Oppacrypt empty shrinks to two buttons.
      let svcCmOnly = createTemporaryObject(fakeSvcComp, tc, { rows: [], cryptomatorRows: sampleCmRows() })
      let viewCmOnly = createTemporaryObject(contentComp, host, { service: svcCmOnly })
      compare(findChild(viewCmOnly, "emptyState").visible, false)
      compare(findChild(viewCmOnly, "compactOppacryptEmpty").visible, true)
      compare(findChild(viewCmOnly, "compactAddButton").visible, true)
      compare(findChild(viewCmOnly, "compactCreateButton").visible, true)
      compare(findChild(viewCmOnly, "cryptomatorSection").visible, true)
    }

    function test_cryptomatorShowsBelowSetupCardAndWorksAlone() {
      let svc = createTemporaryObject(fakeSvcComp, tc, {
        cliFound: false,
        cliVersion: "",
        policyFound: false,
        rows: [],
        cryptomatorRows: sampleCmRows()
      })
      let closedCount = 0
      let view = createTemporaryObject(contentComp, host, { service: svc })
      view.closePanelRequested.connect(function() { closedCount++ })

      compare(svc.needsSetup, true)
      compare(findChild(view, "setupCard").visible, true)
      compare(findChild(view, "cryptomatorSection").visible, true)
      compare(findChild(view, "headerCloseAllButton").visible, true)
      // The repository link sits left of it and opens one fixed address.
      var repo = findChild(view, "headerRepoButton")
      compare(repo.visible, true)
      verify(repo.x + repo.width <= findChild(view, "headerCloseAllButton").x)
      Quickshell.detachedCalls = []
      repo.clicked()
      compare(Quickshell.detachedCalls.length, 1)
      compare(Quickshell.detachedCalls[0].join(" "), "/usr/bin/xdg-open https://github.com/hexawulf/oppacrypt")
      compare(closedCount, 1)
      closedCount = 0

      // Real key navigation starts at index 0 = first Cryptomator row (locked).
      view.keyTarget.forceActiveFocus()
      wait(10)
      compare(view.selectedIndex, 0)
      keyClick(Qt.Key_Return)
      compare(svc.calls[0][0], "cm-unlock")
      compare(svc.calls[0][1], "c1")
      compare(closedCount, 1)

      // Refresh key works even when needsSetup is true.
      keyClick(Qt.Key_R)
      compare(svc.calls[svc.calls.length - 1][0], "refresh")
    }

    function test_keyboardNavigationAcrossBothListsAndCloseBehavior() {
      let svc = createTemporaryObject(fakeSvcComp, tc, {
        rows: sampleOppaRows(),
        cryptomatorRows: sampleCmRows()
      })
      let closedCount = 0
      let view = createTemporaryObject(contentComp, host, { service: svc })
      view.closePanelRequested.connect(function() { closedCount++ })

      view.keyTarget.forceActiveFocus()
      wait(10)
      compare(view.selectedIndex, 0) // Oppacrypt row 0

      // Down arrow enters Cryptomator list seamlessly (index 1 = CM Locked).
      keyClick(Qt.Key_Down)
      compare(view.selectedIndex, 1)
      keyClick(Qt.Key_Return)
      compare(svc.calls[0][0], "cm-unlock")
      compare(svc.calls[0][1], "c1")
      compare(closedCount, 1) // Unlock closes panel!

      // j moves to index 2 = CM Open (unlocked). Enter locks and KEEPS panel open!
      keyClick(Qt.Key_J)
      compare(view.selectedIndex, 2)
      keyClick(Qt.Key_Return)
      compare(svc.calls[1][0], "cm-lock")
      compare(svc.calls[1][1], "c2")
      compare(closedCount, 1) // Panel stayed open!

      // j moves to index 3 = CM Busy (attention). Enter shows in Cryptomator and CLOSES panel!
      keyClick(Qt.Key_J)
      compare(view.selectedIndex, 3)
      keyClick(Qt.Key_Return)
      compare(svc.calls[2][0], "cm-show")
      compare(svc.calls[2][1], "c3")
      compare(closedCount, 2)

      // j moves to index 4 = Shared (unknown duplicate). Enter shows in Cryptomator and CLOSES panel!
      keyClick(Qt.Key_J)
      compare(view.selectedIndex, 4)
      keyClick(Qt.Key_Return)
      compare(svc.calls[3][0], "cm-show")
      compare(svc.calls[3][1], "c4")
      compare(closedCount, 3)

      // k and Up move back into Oppacrypt list cleanly.
      keyClick(Qt.Key_K)
      keyClick(Qt.Key_K)
      keyClick(Qt.Key_K)
      keyClick(Qt.Key_Up)
      compare(view.selectedIndex, 0)

      // Cryptomator rows never contain Open read-only, Add, or Remove buttons.
      let cmSec = findChild(view, "cryptomatorSection")
      compare(findChild(cmSec, "rowOpenRoButton"), null)
      compare(findChild(cmSec, "rowAddButton"), null)
      compare(findChild(cmSec, "rowRemoveButton"), null)
    }

    function test_openNoLockShowsHintAndCountsInBarIcon() {
      let vaults = [
        { id: "nl1", path: "/home/alex/cm/notray", displayName: "NoTray", menuName: "NoTray", mountPoint: "" }
      ]
      let nlRows = Cryptomator.mergeRows(vaults, {}, [], false, ["/home/alex/.local/share/Cryptomator/mnt/NoTray"], "/home/alex")
      compare(nlRows[0].state, "open-nolock")

      let svc = createTemporaryObject(fakeSvcComp, tc, {
        rows: [],
        cryptomatorRows: nlRows
      })
      compare(svc.openCount, 1)

      let view = createTemporaryObject(contentComp, host, { service: svc })
      let hint = findChild(view, "cmRowTrayHint")
      verify(hint !== null)
      compare(hint.visible, true)

      // Verify Panel bar icon & tooltip reflect Cryptomator openCount.
      Quickshell.reset()
      let bar = createTemporaryObject(barComp, tc)
      bar.shell.svc = svc
      let panel = createTemporaryObject(panelComp, host, { bar: bar })
      compare(panel.service.openCount, 1)
      let barBtn = findChild(panel, "barButton")
      compare(barBtn.tooltipText, "Oppacrypt — 1 vault open")
      // Also verify OppacryptIcon inside barButton reflects open: true.
      let iconLoader = barBtn.children[0]
      verify(iconLoader && iconLoader.item && iconLoader.item.open === true)
    }
  }
}
