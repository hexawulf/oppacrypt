import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import "../.." as Plugin
import "../../lib/Model.js" as Model
import "../../lib/Cryptomator.js" as Cryptomator

// Every read of a user-writable file goes through the bounded reader: never
// a FileView read, also when a size check before it said the file was small
// or could not tell. (GHSA-qj8r-xrhw-x4p7)
TestCase {
  id: tc
  name: "OppacryptBoundedReads"
  when: windowShown

  readonly property string vaultsPath: "/home/alex/.config/oppacrypt/vaults.json"
  readonly property string labelsPath: "/home/alex/.config/oppacrypt/cryptomator.json"
  readonly property string settingsPath: "/home/alex/.config/Cryptomator/settings.json"
  readonly property string oneVault: '{"version":1,"vaults":[{"path":"/home/alex/a.vc","label":"A","readOnly":false}]}'

  Component { id: serviceComp; Plugin.Service {} }

  // statExit / statOut: what a size check by stat(1) would answer, if the
  // code still asks one. files: path -> content.
  function makeService(o) {
    Quickshell.reset()
    SystemTray.reset()
    Quickshell.fileContents = o.files || {}
    Quickshell.processHandler = function(argv) {
      if (argv[0] === "/usr/bin/stat") return { exitCode: o.statExit || 0, stdout: o.statOut || "10\n" }
      if (argv[0] === "/usr/bin/test" && argv[1] === "-x") return { exitCode: 0 }
      if (argv[1] === "version") return { exitCode: 127, stdout: "" }
      return { exitCode: 0, stdout: "" }
    }
    if (o.readHandler) Quickshell.readHandler = o.readHandler
    var svc = createTemporaryObject(serviceComp, tc, { _uidOverride: 1000, _autoInit: false, _runDirOverride: "/nonexistent" })
    svc.probeAndRefresh()
    return svc
  }

  function readCap(path) {
    var procs = Quickshell.startedProcesses
    for (var i = procs.length - 1; i >= 0; i--) {
      var c = procs[i].command
      var at = c.indexOf("oppacrypt-read")
      if (at !== -1 && c[at + 1] === path) return parseInt(c[at + 2], 10)
    }
    return -1
  }

  function test_vaultsConfigIsReadOnlyThroughTheBoundedReader() {
    var files = {}
    files[vaultsPath] = oneVault
    var svc = makeService({ files: files })
    tryCompare(svc, "_vaultsLoaded", true)
    compare(svc.configuredVaults.length, 1)
    compare(Quickshell.fileLoads.indexOf(vaultsPath), -1, "vaults.json was read by a FileView")
    verify(Quickshell.boundedReads.indexOf(vaultsPath) !== -1, "vaults.json was not read by the bounded reader")
    compare(readCap(vaultsPath), Model.MAX_VAULTS_BYTES + 1)
  }

  function test_fileThatGrewAfterASizeCheckIsStillCapped_data() {
    return [
      { tag: "size check said small", statExit: 0, statOut: "10\n" },
      { tag: "size check failed", statExit: 1, statOut: "" }
    ]
  }

  function test_fileThatGrewAfterASizeCheckIsStillCapped(data) {
    var files = {}
    files[vaultsPath] = "x".repeat(300000)
    var svc = makeService({ files: files, statExit: data.statExit, statOut: data.statOut })
    tryCompare(svc, "vaultsFileDamaged", true)
    compare(svc.vaultsFileError, Model.ERR_VAULTS_TOO_BIG)
    compare(Quickshell.fileLoads.indexOf(vaultsPath), -1, "the whole file was read by a FileView")
  }

  function test_readsThatFailAreBoundedErrorsNotEmptyFiles_data() {
    return [
      { tag: "not a regular file", res: { exitCode: Model.READ_EXIT_NOT_REGULAR } },
      { tag: "open failed", res: { exitCode: Model.READ_EXIT_UNREADABLE } },
      { tag: "timeout", res: { exitCode: 124 } },
      { tag: "killed", res: { exitCode: 9, crashed: true } },
      { tag: "crashed with exit 0", res: { exitCode: 0, crashed: true, stdout: "" } }
    ]
  }

  function test_readsThatFailAreBoundedErrorsNotEmptyFiles(data) {
    var files = {}
    files[vaultsPath] = oneVault
    var svc = makeService({
      files: files,
      readHandler: function(path) { return path === tc.vaultsPath ? data.res : null }
    })
    tryCompare(svc, "vaultsFileDamaged", true)
    compare(svc.vaultsFileError, "unreadable")
    // A list that cannot be seen must never be overwritten by a save.
    compare(svc._vaultsLoaded, false)
    compare(Quickshell.fileLoads.indexOf(vaultsPath), -1)
  }

  function test_missingVaultsFileIsNormal() {
    var svc = makeService({ files: {} })
    tryCompare(svc, "_vaultsLoaded", true)
    compare(svc.vaultsFileDamaged, false)
    compare(svc.vaultsFileError, "")
  }

  function test_hungReadEndsAtTheDeadline() {
    var hung = []
    var files = {}
    files[vaultsPath] = oneVault
    var svc = makeService({
      files: files,
      readHandler: function(path, cap, proc) {
        if (path !== tc.vaultsPath) return null
        hung.push(proc)
        return { async: true }
      }
    })
    var reader = findChild(svc, "vaultsReader")
    verify(reader !== null, "vaultsReader not found")
    reader.deadlineMs = 150
    svc.loadVaultsConfig()
    tryCompare(svc, "vaultsFileDamaged", true, 3000)
    compare(svc.vaultsFileError, "unreadable")
    // The hung process was told to stop and its run object is gone, so a
    // late exit cannot reach the service.
    var last = hung[hung.length - 1]
    verify(!last || last.running !== true, "the hung reader is still running")
    compare(svc.vaultsFileDamaged, true)
  }

  function test_cryptomatorSettingsAndLabelsAreReadBounded() {
    var files = {}
    files[settingsPath] = JSON.stringify({ directories: [{ id: "cm1", path: "/home/alex/vaults/Tax", displayName: "Tax" }] })
    files[labelsPath] = '{"version":1,"labels":{}}'
    var svc = makeService({ files: files })
    tryVerify(function() { return svc.cryptomatorRows.length === 1 })
    compare(Quickshell.fileLoads.indexOf(settingsPath), -1, "settings.json was read by a FileView")
    compare(Quickshell.fileLoads.indexOf(labelsPath), -1, "cryptomator.json was read by a FileView")
    compare(readCap(settingsPath), Cryptomator.MAX_SETTINGS_BYTES + 1)
    compare(readCap(labelsPath), Cryptomator.MAX_LABELS_BYTES + 1)
  }

  function test_watchedSettingsChangeIsReadBoundedToo() {
    var files = {}
    files[settingsPath] = JSON.stringify({ directories: [{ id: "cm1", path: "/home/alex/vaults/Tax", displayName: "Tax" }] })
    var svc = makeService({ files: files })
    tryVerify(function() { return svc.cryptomatorRows.length === 1 })
    var before = Quickshell.boundedReads.filter(function(p) { return p === tc.settingsPath }).length
    Quickshell.fileContents[settingsPath] = "y".repeat(400000)
    Quickshell.notifyFileChanged(settingsPath)
    tryVerify(function() { return svc.cryptomatorRows.length === 0 })
    compare(Quickshell.boundedReads.filter(function(p) { return p === tc.settingsPath }).length, before + 1)
    compare(Quickshell.fileLoads.indexOf(settingsPath), -1, "the watched file was read by a FileView")
  }
}
