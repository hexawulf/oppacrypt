import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import "../.." as Plugin
import "../../components" as Components

// Regressions from the audit of the Cryptomator integration. Each one failed on
// the code it was written for.
Item {
  id: host
  width: 440
  height: 700

  TestCase {
    id: tc
    name: "CryptomatorAudit"
    when: windowShown

    readonly property string settingsPath: "/home/alex/.config/Cryptomator/settings.json"
    readonly property string labelsPath: "/home/alex/.config/oppacrypt/cryptomator.json"
    readonly property string mountBase: "/home/alex/.local/share/Cryptomator/mnt/"
    property var saveProc: null

    Component { id: serviceComp; Plugin.Service {} }
    Component { id: contentComp; Components.VaultPanelContent { anchors.fill: parent } }

    function menu(entries) {
      return [{ text: "Show" }, { text: "Preferences" }, { isSeparator: true }].concat(entries,
        [{ isSeparator: true }, { text: "Lock All" }, { text: "Quit" }])
    }
    function mountLine(mp) { return "99 29 0:52 / " + mp + " rw - fuse.fuse-nio-adapter x rw" }
    function tray(entries) { return SystemTray.makeTrayItem("org.cryptomator.Cryptomator", menu(entries)) }

    function make(o) {
      Quickshell.reset()
      SystemTray.reset()
      saveProc = null
      var files = {}
      files[settingsPath] = JSON.stringify({ directories: o.vaults })
      files["/proc/self/mountinfo"] = (o.mounts || []).map(mountLine).join("\n")
      if (o.cli) files["/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy"] = "dev.0xwulf.oppacrypt.open"
      Quickshell.fileContents = files
      Quickshell.processHandler = function(argv, stdin, proc) {
        if (argv[0] === "/usr/bin/test") return { exitCode: o.noApp ? 1 : 0 }
        if (argv[1] === "version") return o.cli ? { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" } : { exitCode: 127, stdout: "" }
        if (argv.indexOf("status") !== -1) return { exitCode: 0, stdout: JSON.stringify({ schema: 1, version: "0.6.2", open: o.open || [], vaults: [] }) }
        if (argv[0] === "/usr/bin/pkexec") return o.onPriv(proc)
        if (argv[3] === "oppacrypt-save-cm-labels") { saveProc = proc; return { async: true } }
        return { exitCode: 0, stdout: "" }
      }
      if (o.items) SystemTray.setItems(o.items)
      var svc = createTemporaryObject(serviceComp, tc, {
        _uidOverride: 1000, _autoInit: false, _runDirOverride: "/nonexistent", settings: { closeOnLock: true }
      })
      svc.cryptomator._lockCheckDelayMs = 40
      svc.probeAndRefresh()
      return svc
    }
    function notes(svc) {
      var out = []
      svc.notificationRequested.connect(function() { out.push(svc.takeLockNotice()) })
      return out
    }

    // The real app takes the entries away while its "Lock failed" dialog is up.
    function busyTray() {
      var item = null
      item = tray([{ text: "* Busy", children: [{ text: "Lock", onTriggered: function() {
        item.setMenuEntries(menu([{ text: "Busy", children: [] }]))
      } }, "Reveal"] }])
      return item
    }

    function test_busyVaultAtScreenLockIsReportedAndStaysOpen() {
      var svc = make({ vaults: [{ id: "b", path: "/home/alex/b", displayName: "Busy" }], mounts: [mountBase + "Busy"], items: [busyTray()] })
      var n = notes(svc)
      svc.handleSessionLockedChanged(true)
      compare(svc.cryptomatorRows[0].state, "attention")
      compare(svc.openCount, 1, "a mounted vault must not look closed")
      tryCompare(n, "length", 1, 500)
      compare(n[0], "Busy")
    }

    function test_busyVaultWithoutFuseMountIsReported() {
      var svc = make({ vaults: [{ id: "b", path: "/home/alex/b", displayName: "Busy" }], items: [busyTray()] })
      var n = notes(svc)
      svc.handleSessionLockedChanged(true)
      tryCompare(n, "length", 1, 500)
      compare(n[0], "Busy")
    }

    function test_mountedVaultsWithTheSameNameCountAsOpen() {
      var svc = make({
        vaults: [{ id: "a", path: "/home/alex/a", displayName: "Same", mountPoint: "/home/alex/ma" },
                 { id: "b", path: "/home/alex/b", displayName: "Same", mountPoint: "/home/alex/mb" }],
        mounts: ["/home/alex/ma"],
        items: [tray([{ text: "* Same", children: ["Lock", "Reveal"] }, { text: "Same", children: ["Unlock"] }])]
      })
      var n = notes(svc)
      compare(svc.cryptomatorRows[0].state, "unknown")
      compare(svc.openCount, 1)
      svc.handleSessionLockedChanged(true)
      tryCompare(n, "length", 1, 500)
      compare(SystemTray.clickedEntries.length, 0)

      // Without own folders both share one, and one mount is one open vault.
      svc = make({
        vaults: [{ id: "a", path: "/home/alex/a", displayName: "Same" }, { id: "b", path: "/home/alex/b", displayName: "Same" }],
        mounts: [mountBase + "Same"],
        items: [tray([{ text: "* Same", children: ["Lock", "Reveal"] }, { text: "Same", children: ["Unlock"] }])]
      })
      compare(svc.openCount, 1)
    }

    // As in 0.9.0: a failed close is reported even if the screen is unlocked by then.
    function test_slowFailedCloseIsReportedAfterUnlockingTheScreen() {
      var close = null
      var svc = make({
        cli: true, vaults: [], onPriv: function(proc) { close = proc; return { async: true } },
        open: [{ name: "slow", vault: "/home/alex/slow.vc", mountpoint: "/home/alex/Oppacrypt/slow", mapping: "oppacrypt-slow", fs: "exfat", read_only: false, uid: 1000 }]
      })
      var n = notes(svc)
      svc.handleSessionLockedChanged(true)
      verify(close !== null)
      svc.handleSessionLockedChanged(false)
      close.finish(4, "", "busy")
      compare(n.length, 1)
      compare(n[0], "slow")
    }

    function test_lockClicksTheRightVault() {
      var clicked = []
      function entry(name) { return { text: "* " + name, children: [{ text: "Lock", onTriggered: function() { clicked.push(name) } }, "Reveal"] } }
      var svc = make({
        vaults: [{ id: "a", path: "/home/alex/a", displayName: "A" }, { id: "b", path: "/home/alex/b", displayName: "B" }],
        items: [tray([entry("A"), entry("B")])]
      })
      svc.lockCryptomator("b")
      compare(clicked.join(), "B")
    }

    function test_openVaultIsNotUnlockedAgainWithoutTheTray() {
      var svc = make({ vaults: [{ id: "a", path: "/home/alex/a", displayName: "A" }], mounts: [mountBase + "A"] })
      compare(svc.cryptomatorRows[0].state, "open-nolock")
      var res = svc.unlockCryptomator("a")
      compare(res.ok, false)
      compare(res.action, "stale")
    }

    function test_menuIsLeftAloneWithoutTheApp() {
      var svc = make({ noApp: true, vaults: [], items: [tray([{ text: "x", children: ["Unlock"] }])] })
      compare(svc.cryptomator.menuEntries.length, 0)
      compare(svc.cryptomator.activeTrayItem, null)
    }

    function labelForm(svc) {
      var c = createTemporaryObject(contentComp, host, { service: svc })
      c.openLabelMode(svc.cryptomatorRows[0])
      return { content: c, form: findChild(c, "cmLabelForm"), input: findChild(c, "cmLabelInput") }
    }

    function test_savingAnUnchangedNameStoresNoLabel() {
      // Otherwise a later rename in Cryptomator would never show up here.
      var svc = make({ vaults: [{ id: "a", path: "/home/alex/a", displayName: "Taxes" }], items: [tray([{ text: "Taxes", children: ["Unlock"] }])] })
      var f = labelForm(svc)
      compare(f.input.text, "Taxes")
      f.form.submitNow()
      compare(f.content.mode, "list")
      compare(svc.cryptomatorRows[0].customLabel, "")

      // A name longer than a label may be is no reason to refuse "no change".
      var name = "n".repeat(90)
      svc = make({ vaults: [{ id: "a", path: "/home/alex/a", displayName: name }], items: [tray([{ text: name, children: ["Unlock"] }])] })
      f = labelForm(svc)
      f.form.submitNow()
      compare(f.content.mode, "list")
    }

    function test_labelErrorsHaveNoPlaceholders() {
      var svc = make({ vaults: [{ id: "a", path: "/home/alex/a", displayName: "Taxes" }], items: [tray([{ text: "Taxes", children: ["Unlock"] }])] })
      var f = labelForm(svc)
      f.input.text = "New"
      svc.cryptomator.labelsFileDamaged = true
      svc.cryptomator.labelsFileError = "malformed JSON"
      f.form.submitNow()
      verify(f.form.errorMessage !== "")
      compare(f.form.errorMessage.indexOf("%1"), -1)
    }

    function test_refreshWhileSavingKeepsTheNewLabel() {
      var svc = make({ vaults: [{ id: "a", path: "/home/alex/a", displayName: "Taxes" }], items: [tray([{ text: "Taxes", children: ["Unlock"] }])] })
      compare(svc.setCryptomatorLabel("a", "New").ok, true)
      svc.probeAndRefresh()
      Quickshell.fileContents[labelsPath] = saveProc.writtenStdin
      saveProc.finish(0, "", "")
      compare(svc.cryptomatorRows[0].label, "New")
    }
  }
}
