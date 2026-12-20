import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import "../.." as Plugin
import "../../components" as Components

Item {
  id: host
  width: 440
  height: 700

  TestCase {
    id: tc
    name: "CryptomatorLabels"
    when: windowShown

    readonly property string settingsPath: "/home/alex/.config/Cryptomator/settings.json"
    readonly property string labelsPath: "/home/alex/.config/oppacrypt/cryptomator.json"

    Component { id: serviceComp; Plugin.Service {} }
    Component { id: contentComp; Components.VaultPanelContent { anchors.fill: parent } }

    function makeService(opts) {
      Quickshell.reset()
      SystemTray.reset()
      let o = opts || {}
      let files = {}
      files[settingsPath] = JSON.stringify({
        directories: [
          { id: "cm1", path: "/home/alex/vaults/TaxDocs", displayName: "TaxDocs" },
          { id: "cm2", path: "/home/alex/vaults/NoDisplayName" }
        ]
      })
      if (o.labelsContent !== undefined) {
        files[labelsPath] = o.labelsContent
      }
      Quickshell.fileContents = files
      if (o.labelsError !== undefined) {
        let errs = {}
        errs[labelsPath] = o.labelsError
        Quickshell.fileErrors = errs
      }
      Quickshell.processHandler = function(argv) {
        if (argv[0] === "test" && argv[1] === "-x") return { exitCode: 0 }
        if (argv[1] === "version") return { exitCode: 127, stdout: "" }
        if (argv[0] === "sh" && argv[3] === "oppacrypt-save-cm-labels") {
          if (o.saveExit !== undefined && o.saveExit !== 0) return { exitCode: o.saveExit }
          // Persist into stub fileContents so reloads see the saved payload.
          Quickshell.fileContents[labelsPath] = argv[6]
          return { exitCode: 0 }
        }
        return { exitCode: 0, stdout: "" }
      }
      let svc = createTemporaryObject(serviceComp, tc, {
        _uidOverride: 1000,
        _autoInit: false,
        _runDirOverride: "/nonexistent"
      })
      svc.probeAndRefresh()
      return svc
    }

    function test_missingFileAllowsEditingAndClearAndEscape() {
      let svc = makeService({})
      compare(svc.cryptomatorLabelsDamaged, false)
      compare(svc.cryptomatorRows.length, 2)
      compare(svc.cryptomatorRows[0].label, "TaxDocs")
      compare(svc.cryptomatorRows[1].label, "NoDisplayName")

      let view = createTemporaryObject(contentComp, host, { service: svc })
      compare(findChild(view, "damagedCmLabelsBanner").visible, false)

      // Open "⋯" menu on first Cryptomator row -> click "Change label…".
      let moreBtn = findChild(view, "cmRowMoreButton")
      verify(moreBtn !== null && moreBtn.visible)
      moreBtn.clicked()
      let editBtn = findChild(view, "cmRowEditLabelButton")
      verify(editBtn !== null && editBtn.visible)
      editBtn.clicked()

      compare(view.mode, "cm-label")
      let form = findChild(view, "cmLabelForm")
      compare(form.visible, true)
      let note = findChild(view, "cmLabelNote")
      verify(note.text.indexOf("Cryptomator") !== -1)

      let input = findChild(view, "cmLabelInput")
      // Prefilled with existing name.
      compare(input.text, "TaxDocs")

      // > 64 chars rejected without saving.
      input.text = "a".repeat(65)
      findChild(view, "cmLabelSubmitButton").clicked()
      compare(view.mode, "cm-label")
      verify(findChild(view, "cmLabelErrorText").text.length > 0)

      // Escape cancels back to list without saving.
      input.forceActiveFocus()
      wait(10)
      keyClick(Qt.Key_Escape)
      compare(view.mode, "list")
      compare(svc.cryptomatorRows[0].label, "TaxDocs")

      // Re-open, set custom label, save with Return key.
      view.openLabelMode(svc.cryptomatorRows[0])
      wait(10)
      input.text = "2026 Taxes"
      input.forceActiveFocus()
      wait(10)
      keyClick(Qt.Key_Return)
      compare(view.mode, "list")
      compare(svc.cryptomatorRows[0].label, "2026 Taxes")

      // Verify atomic mode-0600 save command was invoked with expected JSON payload.
      let saveCalls = Quickshell.startedProcesses.filter(function(p) {
        return p.command[0] === "sh" && p.command[3] === "oppacrypt-save-cm-labels"
      })
      compare(saveCalls.length, 1)
      verify(saveCalls[0].command[2].indexOf("chmod 0600") !== -1)
      let saved = JSON.parse(saveCalls[0].command[6])
      compare(saved.version, 1)
      compare(saved.labels.cm1, "2026 Taxes")

      // Clearing the field removes the custom label and falls back to Cryptomator's displayName.
      view.openLabelMode(svc.cryptomatorRows[0])
      wait(10)
      compare(input.text, "2026 Taxes")
      input.text = ""
      findChild(view, "cmLabelSubmitButton").clicked()
      compare(view.mode, "list")
      compare(svc.cryptomatorRows[0].label, "TaxDocs")
      let savedAfterClear = JSON.parse(Quickshell.fileContents[labelsPath])
      compare(Object.keys(savedAfterClear.labels).length, 0)
    }

    function test_damagedOversizedAndUnreadableFilesNeverOverwritten() {
      let cases = [
        { tag: "malformed", opts: { labelsContent: "{not valid json" } },
        { tag: "oversized", opts: { labelsContent: '{"version":1,"labels":{}}' + " ".repeat(70000) } },
        { tag: "unreadable", opts: { labelsError: FileViewError.PermissionDenied } }
      ]
      for (let i = 0; i < cases.length; i++) {
        let svc = makeService(cases[i].opts)
        compare(svc.cryptomatorLabelsDamaged, true, cases[i].tag)
        compare(svc.cryptomatorRows[0].label, "TaxDocs", cases[i].tag)
        let beforeProcs = Quickshell.startedProcesses.length

        let res = svc.setCryptomatorLabel("cm1", "Attempt")
        compare(res.ok, false, cases[i].tag)
        compare(Quickshell.startedProcesses.length, beforeProcs, cases[i].tag)

        let view = createTemporaryObject(contentComp, host, { service: svc })
        compare(findChild(view, "damagedCmLabelsBanner").visible, true, cases[i].tag)
        let moreBtn = findChild(view, "cmRowMoreButton")
        compare(moreBtn.visible, false, cases[i].tag)
      }
    }

    function test_failedSaveRevertsLabelAndReportsError() {
      let svc = makeService({ saveExit: 1 })
      let res = svc.setCryptomatorLabel("cm1", "WillFail")
      compare(res.ok, true)
      // On exit 1, backend reloads from disk (missing -> empty labels) and reports saveFailed.
      compare(svc.cryptomatorRows[0].label, "TaxDocs")
      compare(svc.lastResult.messageKey, "cryptomator.labelsSaveFailed")
    }
  }
}
