import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "oppacrypt/components" as Components
import "oppacrypt/lib/Model.js" as Model
import "oppacrypt/lib/Cryptomator.js" as Cryptomator

// Offscreen screenshot renderer using real Omarchy theme & qs.Ui components.
// Renders every Oppacrypt panel state + bar symbol comparison sheet to PNG.
Scope {
  id: root

  readonly property string outDir: Quickshell.env("LOOK_OUT_DIR") || "/tmp/look-out"
  readonly property string themeName: Quickshell.env("LOOK_THEME") || "matte-black"
  readonly property bool longMode: Quickshell.env("LOOK_LONG_STRINGS") === "1"

  property int currentIdx: -1
  property var queue: longMode ? [
    "setup-missing-cli",
    "empty",
    "list",
    "password",
    "create",
    "cm-combined",
    "cm-nolock",
    "cm-empty",
    "cm-label"
  ] : [
    "setup-missing-cli",
    "setup-outdated-cli",
    "setup-missing-policy",
    "empty",
    "list",
    "password",
    "password-wrong",
    "working",
    "error-dismissed",
    "error-busy",
    "error-denied",
    "error-status",
    "error-status-timeout",
    "create-failed",
    "add",
    "create",
    "cm-combined",
    "cm-only",
    "cm-nolock",
    "cm-empty",
    "cm-unreadable",
    "cm-setup",
    "cm-label",
    "cm-labels-damaged",
    "bar-symbols"
  ]

  QtObject {
    id: fakeService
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
    property bool cryptomatorInstalled: false
    property string cryptomatorSettingsReason: ""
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
    property bool pickerAvailable: true
    property var lastResult: null
    property string statusError: ""
    property bool statusTimedOut: false
    property bool closeOnLockShown: false
    property bool closeOnLockSaving: false

    signal operationFinished(string action, int exitCode, string kind, bool focusPassword)
    signal wipeRequested()
    function clearLastResult() { lastResult = null }
    function probeAndRefresh() {}
    function openVault() { return true }
    function closeVault() { return true }
    function closeAllOwnedVaults() { return true }
    function addVault() { return { ok: true, errorKey: "" } }
    function removeVault() { return true }
    function openFolderFor() { return true }
    function checkPathExists(p, cb) { cb(false) }
    function createVault() { return true }
    function unlockCryptomator() { return { ok: true, action: "tray-unlock", messageKey: "" } }
    function lockCryptomator() { return { ok: true, messageKey: "" } }
    function showCryptomatorInApp() { return { ok: true, messageKey: "" } }
    function openCryptomatorFolder() { return true }
    function setCryptomatorLabel() { return { ok: true, errorKey: "" } }
    function setCloseOnLock(on) { closeOnLockShown = on === true; return true }
  }

  function fixtureCmRows(variant) {
    let longSuffix = root.longMode ? " (Verschlüsseltes Archiv)" : ""
    if (variant === "nolock") {
      let v = [
        { id: "nl1", path: "/home/alex/CloudDrive/FinanceVault", displayName: "Finance Vault" + longSuffix, menuName: "Finance Vault" + longSuffix, mountPoint: "" },
        { id: "nl2", path: "/home/alex/CloudDrive/NotesVault", displayName: "Notes" + longSuffix, menuName: "Notes" + longSuffix, mountPoint: "" }
      ]
      let mp = Cryptomator.expectedMountPoint(v[0], "/home/alex")
      return Cryptomator.mergeRows(v, {}, [], false, [mp], "/home/alex")
    }
    if (variant === "all") {
      let v = [
        { id: "cm1", path: "/home/alex/CloudDrive/TaxDocs", displayName: "Tax Docs" + longSuffix, menuName: "Tax Docs" + longSuffix, mountPoint: "" },
        { id: "cm2", path: "/home/alex/CloudDrive/ClientFiles", displayName: "Client Files" + longSuffix, menuName: "Client Files" + longSuffix, mountPoint: "" },
        { id: "cm3", path: "/home/alex/CloudDrive/SyncVault", displayName: "Sync Vault" + longSuffix, menuName: "Sync Vault" + longSuffix, mountPoint: "" },
        { id: "cm4", path: "/home/alex/CloudDrive/a/Shared", displayName: "Shared", menuName: "Shared", mountPoint: "" },
        { id: "cm5", path: "/home/alex/CloudDrive/b/Shared", displayName: "Shared", menuName: "Shared", mountPoint: "" }
      ]
      let menu = [
        { text: "* " + v[0].menuName, hasChildren: true, children: ["Lock", "Reveal"] },
        { text: v[1].menuName, hasChildren: true, children: ["Unlock"] },
        { text: v[2].menuName, hasChildren: false, children: [] },
        { text: "Shared", hasChildren: true, children: ["Unlock"] },
        { text: "* Shared", hasChildren: true, children: ["Lock", "Reveal"] }
      ]
      let mp = Cryptomator.expectedMountPoint(v[0], "/home/alex")
      return Cryptomator.mergeRows(v, { cm1: "2026 Taxes" + longSuffix }, menu, true, [mp], "/home/alex")
    }
    let v = [
      { id: "cm1", path: "/home/alex/CloudDrive/TaxDocs", displayName: "Tax Docs" + longSuffix, menuName: "Tax Docs" + longSuffix, mountPoint: "" },
      { id: "cm2", path: "/home/alex/CloudDrive/ClientFiles", displayName: "Client Files" + longSuffix, menuName: "Client Files" + longSuffix, mountPoint: "" }
    ]
    let menu = [
      { text: "* " + v[0].menuName, hasChildren: true, children: ["Lock", "Reveal"] },
      { text: v[1].menuName, hasChildren: true, children: ["Unlock"] }
    ]
    let mp = Cryptomator.expectedMountPoint(v[0], "/home/alex")
    let labels = variant === "damaged" ? {} : { cm1: "2026 Taxes" + longSuffix }
    return Cryptomator.mergeRows(v, labels, menu, true, [mp], "/home/alex")
  }

  function fixtureRows() {
    let longSuffix = root.longMode ? " (Verschlüsseltes Archiv)" : ""
    let cfg = [
      { path: "/home/alex/vaults/personal-keys.vc", label: "Personal Keys" + longSuffix, readOnly: false },
      { path: "/home/alex/Documents/archive/work-credentials-2026.vc", label: "Work Credentials" + longSuffix, readOnly: false },
      { path: "/home/alex/vaults/shared-veracrypt.vc", label: "VeraCrypt Shared" + longSuffix, readOnly: false },
      { path: "/home/alex/vaults/removed-usb-backup.vc", label: "USB Backup" + longSuffix, readOnly: false }
    ]
    let status = {
      open: [
        { name: "personal-keys", vault: "/home/alex/vaults/personal-keys.vc", mountpoint: "/home/alex/Oppacrypt/personal-keys", fs: "exfat", readOnly: false, uid: 1000 },
        { name: "adhoc-notes", vault: "/home/alex/tmp/adhoc-notes.vc", mountpoint: "/home/alex/Oppacrypt/adhoc-notes", fs: "ext4", readOnly: true, uid: 1000 }
      ],
      vaults: [
        { path: "/home/alex/vaults/personal-keys.vc", state: "open", name: "personal-keys" },
        { path: "/home/alex/Documents/archive/work-credentials-2026.vc", state: "closed", name: "work-credentials-2026" },
        { path: "/home/alex/vaults/shared-veracrypt.vc", state: "open-elsewhere", name: "shared-veracrypt" },
        { path: "/home/alex/vaults/removed-usb-backup.vc", state: "missing", name: "removed-usb-backup" }
      ]
    }
    return Model.mergeRows(cfg, status, 1000)
  }

  function applyState(name) {
    barSheet.visible = (name === "bar-symbols")
    panelCard.visible = (name !== "bar-symbols")
    if (name === "bar-symbols") {
      win.width = barSheet.implicitWidth + 32
      win.height = barSheet.implicitHeight + 32
      return
    }

    // Reset service & view to clean baseline.
    fakeService.probed = true
    fakeService.cliFound = true
    fakeService.cliVersion = "0.6.2"
    fakeService.policyFound = true
    fakeService.vaultsFileDamaged = false
    fakeService.vaultsFileError = ""
    fakeService.busy = false
    fakeService.activeOp = ""
    fakeService.activeTarget = ""
    fakeService.awaitingPolkit = false
    fakeService.lastResult = null
    fakeService.statusError = ""
    fakeService.statusTimedOut = false
    fakeService.openVaults = []
    fakeService.rows = []
    fakeService.cryptomatorRows = []
    fakeService.cryptomatorInstalled = false
    fakeService.cryptomatorSettingsReason = ""
    fakeService.cryptomatorLabelsDamaged = false
    fakeService.cryptomatorLabelsError = ""
    fakeService.closeOnLockShown = false
    fakeService.closeOnLockSaving = false
    panelContent.mode = "list"
    panelContent.selectedIndex = 0
    panelContent.menuRowIndex = -1

    if (name === "setup-missing-cli") {
      fakeService.cliFound = false
      fakeService.cliVersion = ""
      fakeService.policyFound = false
    } else if (name === "setup-outdated-cli") {
      fakeService.cliVersion = "0.5.0"
    } else if (name === "setup-missing-policy") {
      fakeService.policyFound = false
    } else if (name === "empty") {
      fakeService.rows = []
    } else if (name === "list") {
      fakeService.rows = fixtureRows()
      fakeService.openVaults = [{ name: "personal-keys", uid: 1000 }, { name: "adhoc-notes", uid: 1000 }]
      panelContent.selectedIndex = 1
      panelContent.menuRowIndex = 1
      // The list states show the switch on, the others show it off.
      fakeService.closeOnLockShown = true
    } else if (name === "password" || name === "password-wrong") {
      fakeService.rows = fixtureRows()
      panelContent.unlockPath = "/home/alex/Documents/archive/work-credentials-2026.vc"
      panelContent.unlockName = "work-credentials-2026"
      panelContent.unlockLabel = "Work Credentials"
      panelContent.unlockReadOnly = false
      panelContent.mode = "password"
      if (name === "password-wrong") {
        fakeService.lastResult = Model.mapExitCode("open", 3, "wrong password")
      }
    } else if (name === "working") {
      fakeService.rows = fixtureRows()
      fakeService.busy = true
      fakeService.activeOp = "open"
      fakeService.activeTarget = "/home/alex/Documents/archive/work-credentials-2026.vc"
      fakeService.awaitingPolkit = true
    } else if (name === "error-dismissed") {
      fakeService.rows = fixtureRows()
      fakeService.openVaults = [{ name: "personal-keys", uid: 1000 }]
      fakeService.lastResult = Model.mapExitCode("open", 126, "")
    } else if (name === "error-busy") {
      fakeService.rows = fixtureRows()
      fakeService.openVaults = [{ name: "personal-keys", uid: 1000 }]
      fakeService.lastResult = Model.mapExitCode("close", 4, "mountpoint in use")
    } else if (name === "error-denied") {
      fakeService.rows = fixtureRows()
      fakeService.lastResult = Model.mapExitCode("open", 127, "not authorized")
    } else if (name === "error-status") {
      fakeService.rows = fixtureRows()
      fakeService.statusError = "oppacrypt-cli could not start"
    } else if (name === "error-status-timeout") {
      fakeService.rows = fixtureRows()
      fakeService.statusError = "status check timed out"
      fakeService.statusTimedOut = true
    } else if (name === "create-failed") {
      panelContent.mode = "create"
      fakeService.lastResult = Model.mapExitCode("create", 1, "oppacrypt-cli: create /home/alex/vaults/new.vc: permission denied")
    } else if (name === "add") {
      panelContent.mode = "add"
    } else if (name === "create") {
      panelContent.mode = "create"
    } else if (name === "cm-empty") {
      // W1/A1: installed, no vaults, no settings file -> hint + both buttons.
      fakeService.cryptomatorInstalled = true
    } else if (name === "cm-unreadable") {
      // W1: installed, settings unreadable -> sanitized warning + buttons.
      fakeService.cryptomatorInstalled = true
      fakeService.cryptomatorSettingsReason = "unreadable settings"
    } else if (name === "cm-combined") {
      fakeService.cryptomatorInstalled = true
      fakeService.closeOnLockShown = true
      let baseCfg = [
        { path: "/home/alex/vaults/personal-keys.vc", label: "Personal Keys", readOnly: false },
        { path: "/home/alex/Documents/archive/work-credentials-2026.vc", label: "Work Credentials", readOnly: false }
      ]
      let baseSt = {
        open: [{ name: "personal-keys", vault: "/home/alex/vaults/personal-keys.vc", mountpoint: "/home/alex/Oppacrypt/personal-keys", fs: "exfat", readOnly: false, uid: 1000 }],
        vaults: [
          { path: "/home/alex/vaults/personal-keys.vc", state: "open", name: "personal-keys" },
          { path: "/home/alex/Documents/archive/work-credentials-2026.vc", state: "closed", name: "work-credentials-2026" }
        ]
      }
      fakeService.rows = Model.mergeRows(baseCfg, baseSt, 1000)
      fakeService.openVaults = baseSt.open
      fakeService.cryptomatorRows = fixtureCmRows("combined")
      panelContent.selectedIndex = 2
      panelContent.menuRowIndex = 3
    } else if (name === "cm-only") {
      fakeService.cryptomatorInstalled = true
      fakeService.rows = []
      fakeService.cryptomatorRows = fixtureCmRows("all")
      panelContent.selectedIndex = 0
    } else if (name === "cm-nolock") {
      fakeService.cryptomatorInstalled = true
      fakeService.rows = []
      fakeService.cryptomatorRows = fixtureCmRows("nolock")
      panelContent.selectedIndex = 0
    } else if (name === "cm-setup") {
      fakeService.cryptomatorInstalled = true
      fakeService.cliFound = false
      fakeService.cliVersion = ""
      fakeService.policyFound = false
      fakeService.cryptomatorRows = fixtureCmRows("combined")
      panelContent.selectedIndex = 0
    } else if (name === "cm-label") {
      fakeService.cryptomatorInstalled = true
      let cm = fixtureCmRows("combined")
      fakeService.cryptomatorRows = cm
      panelContent.openLabelMode(cm[0])
    } else if (name === "cm-labels-damaged") {
      fakeService.cryptomatorInstalled = true
      fakeService.cryptomatorRows = fixtureCmRows("damaged")
      fakeService.cryptomatorLabelsDamaged = true
      fakeService.cryptomatorLabelsError = "malformed JSON"
    }

    win.width = panelCard.width + 32
    win.height = Math.max(200, Math.round(panelContent.implicitHeight + 64))
  }

  Window {
    id: win
    visible: true
    width: 452
    height: 520
    color: Commons.Color.background

    // Real Omarchy BorderSurface card wrapping VaultPanelContent.
    BorderSurface {
      id: panelCard
      anchors.centerIn: parent
      width: 420
      height: Math.round(panelContent.implicitHeight + padding * 2 + 4)
      padding: Style.spacing.popupPadding
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

      Components.VaultPanelContent {
        id: panelContent
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: parent.padding
        service: fakeService
      }
    }

    // Bar symbol comparison sheet: OppacryptIcon closed & open at 12, 14, 16, 24 px
    // alongside three stock Omarchy bar glyphs (Wi-Fi, Battery, Volume).
    Rectangle {
      id: barSheet
      visible: false
      anchors.centerIn: parent
      color: Commons.Color.background
      border.width: 1
      border.color: Commons.Color.popups.border
      implicitWidth: sheetCol.implicitWidth + 24
      implicitHeight: sheetCol.implicitHeight + 24

      Column {
        id: sheetCol
        anchors.centerIn: parent
        spacing: 12

        Components.PlainText {
          text: "Oppacrypt bar symbol (closed / open) vs stock bar icons — " + root.themeName
          font.pixelSize: 11
          font.bold: true
          color: Commons.Color.foreground
        }

        Repeater {
          model: [12, 14, 16, 24]
          delegate: Row {
            required property int modelData
            spacing: 14

            Components.PlainText {
              width: 36
              anchors.verticalCenter: parent.verticalCenter
              text: modelData + "px"
              font.pixelSize: 11
              color: Commons.Color.foreground
            }

            Components.OppacryptIcon {
              anchors.verticalCenter: parent.verticalCenter
              iconSize: modelData
              open: false
            }

            Components.OppacryptIcon {
              anchors.verticalCenter: parent.verticalCenter
              iconSize: modelData
              open: true
            }

            Rectangle {
              width: 1
              height: modelData + 4
              anchors.verticalCenter: parent.verticalCenter
              color: Commons.Color.popups.border
            }

            // Three stock Omarchy bar icons (Nerd Font Material Design glyphs).
            Components.PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: "\u{F0928}"
              font.family: Style.font.family
              font.pixelSize: modelData
              color: Commons.Color.foreground
            }
            Components.PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: "\u{F0079}"
              font.family: Style.font.family
              font.pixelSize: modelData
              color: Commons.Color.foreground
            }
            Components.PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: "\u{F057E}"
              font.family: Style.font.family
              font.pixelSize: modelData
              color: Commons.Color.foreground
            }
          }
        }
      }
    }
  }

  function stepNext() {
    currentIdx++
    if (currentIdx >= queue.length) {
      console.log("LOOK_DONE theme=" + themeName + " count=" + queue.length)
      Qt.exit(0)
      return
    }
    let name = queue[currentIdx]
    applyState(name)
    captureTimer.restart()
  }

  Timer {
    id: bootTimer
    interval: 400
    running: true
    onTriggered: root.stepNext()
  }

  Timer {
    id: captureTimer
    interval: 150
    onTriggered: {
      let name = root.queue[root.currentIdx]
      let target = (name === "bar-symbols") ? barSheet : panelCard
      let prefix = root.longMode ? (root.themeName + "-long") : root.themeName
      let file = root.outDir + "/" + prefix + "-" + name + ".png"
      target.grabToImage(function(res) {
        let ok = res.saveToFile(file)
        console.log("LOOK_SAVED " + file + " ok=" + ok + " size=" + target.width + "x" + target.height)
        root.stepNext()
      })
    }
  }
}
