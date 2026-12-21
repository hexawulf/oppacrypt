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
      Quickshell.processHandler = function(argv, stdin) {
        if (argv[0] === "/usr/bin/test" && argv[1] === "-x") return { exitCode: 0 }
        if (argv[0] === "/usr/bin/stat") {
          var p = argv[argv.length - 1]
          var sizes = o.statSizes || {}
          return { exitCode: 0, stdout: sizes[p] !== undefined ? String(sizes[p]) : "" }
        }
        if (argv[1] === "version") return { exitCode: 127, stdout: "" }
        if (argv[0] === "/usr/bin/sh" && argv[3] === "oppacrypt-save-cm-labels") {
          if (o.saveExit !== undefined && o.saveExit !== 0) return { exitCode: o.saveExit }
          // Persist into stub fileContents so reloads see the saved payload.
          // The payload travels on stdin since 1.3.0, never in argv.
          Quickshell.fileContents[labelsPath] = stdin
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
        return p.command[0] === "/usr/bin/sh" && p.command[3] === "oppacrypt-save-cm-labels"
      })
      compare(saveCalls.length, 1)
      verify(saveCalls[0].command[2].indexOf("chmod 0600") !== -1)
      // W3.3: mktemp temp name, and the payload on stdin, never in argv.
      verify(saveCalls[0].command[2].indexOf("mktemp") !== -1, "mktemp missing from the save script")
      verify(saveCalls[0].command[2].indexOf(".tmp.$$") === -1, "predictable temp name left in the save script")
      verify(saveCalls[0].command.join(" ").indexOf("2026 Taxes") === -1, "label payload leaked into argv")
      let saved = JSON.parse(saveCalls[0].stdin)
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

    // W3.2: cryptomator.json is size-probed before the FileView reads it.
    // GHSA-qj8r-xrhw-x4p7: no FileView reads cryptomator.json; the bounded
    // reader reads at most MAX_LABELS_BYTES + 1 bytes of it.
    function test_labelsFileReadIsBounded() {
      let huge = '{"version":1,"labels":{}}' + " ".repeat(70000)
      let svc = makeService({ labelsContent: huge })
      compare(svc.cryptomatorLabelsDamaged, true)
      compare(svc.cryptomatorLabelsError, "file exceeds 64 KiB limit")
      verify(Quickshell.boundedReads.indexOf(labelsPath) !== -1, "the labels file was not read through the bounded reader")
      verify(Quickshell.fileLoads.indexOf(labelsPath) === -1, "the oversized labels file was read by a FileView")
      // No save may run against a file we could not read.
      let before = Quickshell.startedProcesses.length
      compare(svc.setCryptomatorLabel("cm1", "Attempt").ok, false)
      compare(Quickshell.startedProcesses.length, before)

      // Positive control: a small file is read normally, through the reader.
      let svc2 = makeService({ labelsContent: '{"version":1,"labels":{"cm1":"Old"}}' })
      compare(svc2.cryptomatorLabelsDamaged, false)
      compare(svc2.cryptomatorRows[0].label, "Old")
      verify(Quickshell.boundedReads.indexOf(labelsPath) !== -1, "the small labels file was not read through the bounded reader")
      verify(Quickshell.fileLoads.indexOf(labelsPath) === -1, "the small labels file was read by a FileView")
    }
  }
}
