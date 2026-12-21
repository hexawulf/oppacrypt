import QtQuick
import QtTest
import Quickshell
import "../.." as Plugin
import "../../components" as Components

// W2: the service-owned system file picker. All tests drive it through the
// _pickerOverride hook so no real dialog ever opens.
Item {
  id: host
  width: 440
  height: 700

  TestCase {
    id: tc
    name: "OppacryptPicker"
    when: windowShown

    readonly property string policy: "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy"

    Component { id: serviceComp; Plugin.Service {} }
    Component { id: contentComp; Components.VaultPanelContent { anchors.fill: parent } }
    Component { id: panelComp; Plugin.Panel {} }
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

    function makeService(opts) {
      Quickshell.reset()
      var o = opts || {}
      var files = {}
      files[policy] = "dev.0xwulf.oppacrypt.open"
      if (o.files) {
        for (var k in o.files) files[k] = o.files[k]
      }
      Quickshell.fileContents = files
      Quickshell.processHandler = function(argv, stdin, proc) {
        if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        if (argv.indexOf("status") !== -1) {
          return { exitCode: 0, stdout: '{"schema":1,"version":"0.6.2","open":[],"vaults":[]}' }
        }
        if (argv[0] === "/usr/bin/stat") {
          // o.statSizes maps folder path -> size; missing key means "not found".
          var p = argv[argv.length - 1]
          var sizes = o.statSizes || {}
          if (sizes[p] !== undefined) return { exitCode: 0, stdout: String(sizes[p]) }
          return { exitCode: 1, stdout: "" }
        }
        return { exitCode: 0, stdout: "" }
      }
      var svc = createTemporaryObject(serviceComp, tc, {
        _uidOverride: 1000, _autoInit: false, _runDirOverride: "/nonexistent"
      })
      if (o.override !== undefined) svc._pickerOverride = o.override
      svc.probeAndRefresh()
      return svc
    }

    function makeView(svc) {
      return createTemporaryObject(contentComp, host, { service: svc })
    }

    // A picked file fills the Add form's path field and focuses it.
    function test_addBrowseFillsPathAndFocuses() {
      var calls = []
      var svc = makeService({
        statSizes: { "/home/alex/vaults": 4096 },
        override: function(purpose, config) {
          calls.push({ purpose: purpose, config: config })
          return { url: "file:///home/alex/vaults/picked%20one.vc" }
        }
      })
      var view = makeView(svc)
      view.openAddMode()
      var field = findChild(view, "addPathInput")
      field.text = "/home/alex/vaults/typed.vc"
      findChild(view, "addBrowseButton").clicked()
      compare(calls.length, 1)
      compare(calls[0].purpose, "add")
      compare(calls[0].config.save, false)
      compare(calls[0].config.currentFolder, "file:///home/alex/vaults")
      compare(field.text, "/home/alex/vaults/picked one.vc")
      compare(field.activeFocus, true)
      compare(view.mode, "add", "the user still presses Add")
    }

    // Start folder falls back to $HOME when the typed folder does not exist.
    function test_addBrowseStartFolderFallback() {
      var seen = null
      var svc = makeService({ override: function(purpose, config) {
        seen = config
        return { url: "file:///home/alex/x.vc" }
      } })
      var view = makeView(svc)
      view.openAddMode()
      findChild(view, "addPathInput").text = "/nonexistent/folder/x.vc"
      findChild(view, "addBrowseButton").clicked()
      verify(seen !== null)
      compare(seen.currentFolder, "file:///home/alex")
    }

    // Create Browse opens a Save dialog with suffix .vc and the typed name.
    function test_createBrowseConfiguresSaveDialog() {
      var seen = null
      var svc = makeService({ override: function(purpose, config) {
        seen = { purpose: purpose, config: config }
        return { url: "file:///home/alex/vaults/new.vc" }
      }, statSizes: { "/home/alex/vaults": 4096 } })
      var view = makeView(svc)
      view.openCreateMode()
      findChild(view, "createPathInput").text = "/home/alex/vaults/keys"
      findChild(view, "createBrowseButton").clicked()
      verify(seen !== null)
      compare(seen.purpose, "create")
      compare(seen.config.save, true)
      compare(seen.config.defaultSuffix, "vc")
      compare(seen.config.currentFolder, "file:///home/alex/vaults")
      compare(seen.config.selectedFile, "file:///home/alex/vaults/keys")
      compare(findChild(view, "createPathInput").text, "/home/alex/vaults/new.vc")
    }

    // The "file must not exist" rule still applies after a Browse pick.
    function test_createPickedExistingFileStillRejected() {
      var svc = makeService({ override: function(purpose, config) {
        return { url: "file:///home/alex/vaults/existing.vc" }
      } })
      var view = makeView(svc)
      view.openCreateMode()
      findChild(view, "createPathInput").text = ""
      findChild(view, "createBrowseButton").clicked()
      compare(findChild(view, "createPathInput").text, "/home/alex/vaults/existing.vc")
      // Fill the rest of the form and submit: the existence check must fire.
      findChild(view, "createSizeInput").text = "256"
      findChild(view, "createPassword1").text = "long-enough-password"
      findChild(view, "createPassword2").text = "long-enough-password"
      // checkPathExists asks `test -e`; make it say the file exists.
      var oldHandler = Quickshell.processHandler
      Quickshell.processHandler = function(argv, stdin, proc) {
        if (argv[0] === "test" && argv[1] === "-e") return { exitCode: 0 }
        return oldHandler(argv, stdin, proc)
      }
      findChild(view, "createSubmitButton").clicked()
      compare(view.mode, "create", "submit must not leave the form")
      var err = findChild(view, "createErrorText")
      verify(err.text.length > 0, "no error shown for an existing file")
    }

    // Cancel changes nothing and shows no error.
    function test_pickerCancelChangesNothing() {
      var picked = []
      var svc = makeService({ override: function(purpose, config) { return undefined } })
      svc.filePicked.connect(function(purpose, path, errorKey) { picked.push([purpose, path, errorKey]) })
      var view = makeView(svc)
      view.openAddMode()
      var field = findChild(view, "addPathInput")
      field.text = "/home/alex/typed.vc"
      findChild(view, "addBrowseButton").clicked()
      compare(field.text, "/home/alex/typed.vc")
      compare(picked.length, 1, "cancel reports exactly one (empty) result")
      compare(picked[0][1], "")
      compare(picked[0][2], "")
      compare(findChild(view, "addErrorText").text, "")
    }

    // An invalid pick shows an error and changes nothing.
    function test_invalidPickShowsError() {
      var svc = makeService({ override: function(purpose, config) {
        return { url: "file:///run/user/1000/doc/abc/vault.vc" }
      } })
      var view = makeView(svc)
      view.openAddMode()
      var field = findChild(view, "addPathInput")
      field.text = "/home/alex/typed.vc"
      findChild(view, "addBrowseButton").clicked()
      compare(field.text, "/home/alex/typed.vc", "invalid pick must not change the field")
      var err = findChild(view, "addErrorText")
      verify(err.text.length > 0, "no error shown for a document-portal pick")
    }

    // Only one picker at a time; a second request while open is ignored.
    function test_secondRequestWhileOpenIsIgnored() {
      var calls = 0
      var svc = makeService({ override: function(purpose, config) {
        calls += 1
        return { hold: true }
      } })
      compare(svc.pickFile("add", ""), true)
      compare(svc.pickerOpen, true)
      compare(svc.pickFile("add", ""), false, "second request must be ignored")
      compare(svc.pickFile("create", ""), false)
      compare(calls, 1)
      // Finishing the held picker releases it.
      var picked = []
      svc.filePicked.connect(function(purpose, path, errorKey) { picked.push([purpose, path, errorKey]) })
      svc._pickerResolve("file:///home/alex/done.vc")
      compare(svc.pickerOpen, false)
      compare(picked.length, 1)
      compare(picked[0][0], "add")
      compare(picked[0][1], "/home/alex/done.vc")
      // And a new request works again.
      compare(svc.pickFile("add", ""), true)
      compare(calls, 2)
    }

    // The panel yields while the picker is open and stops yielding after.
    function test_panelYieldsWhilePickerOpen() {
      var svc = makeService({ override: function(purpose, config) { return { hold: true } } })
      var bar = createTemporaryObject(barComp, tc)
      bar.shell.svc = svc
      var panel = createTemporaryObject(panelComp, host, { bar: bar })
      panel.open()
      var kb = findChild(panel, "keyboardPanel")
      verify(kb !== null, "keyboard panel not found")
      compare(kb.yielding, false)
      svc.pickFile("add", "")
      compare(svc.pickerOpen, true)
      compare(kb.yielding, true, "panel must yield while the picker is open")
      svc._pickerResolve("")
      compare(svc.pickerOpen, false)
      compare(kb.yielding, false, "panel must take the keyboard back")
    }

    // Typing a path keeps working exactly as before (no picker involved).
    function test_typingPathStillWorks() {
      var svc = makeService({})
      var view = makeView(svc)
      view.openAddMode()
      var field = findChild(view, "addPathInput")
      field.text = "/home/alex/vaults/typed.vc"
      findChild(view, "addSubmitButton").clicked()
      compare(view.mode, "list", "typed path submits as in 1.2.0")
      compare(svc.configuredVaults.length, 1)
      compare(svc.configuredVaults[0].path, "/home/alex/vaults/typed.vc")
    }

    // A8: with no FileChooser portal the Browse buttons stay hidden and a
    // pick cancels instead of opening a dialog that would hang (sandbox
    // evidence: the dialog neither shows a fallback nor rejects).
    function test_noPortalBrowseHiddenAndPickCancels() {
      var svc = makeService({ statSizes: { "/home/alex/vaults": 4096 } })
      svc._portalAvailableOverride = 0
      var view = makeView(svc)
      view.openAddMode()
      var button = findChild(view, "addBrowseButton")
      compare(button.visible, false, "Browse stays hidden without a portal")
      var picked = []
      svc.filePicked.connect(function(purpose, path, errorKey) {
        picked.push({ purpose: purpose, path: path, errorKey: errorKey })
      })
      var field = findChild(view, "addPathInput")
      field.text = "/home/alex/vaults/typed.vc"
      button.clicked()
      compare(svc.pickerOpen, false, "no dialog opens")
      compare(picked.length, 1, "exactly one result")
      compare(picked[0].purpose, "add")
      compare(picked[0].path, "", "cancel: no path")
      compare(picked[0].errorKey, "", "cancel: no error")
      compare(field.text, "/home/alex/vaults/typed.vc", "field unchanged")
      compare(view.mode, "add", "form stays open")
    }

    function test_browseVisibleWhenPortalAvailable() {
      var svc = makeService({})
      svc._portalAvailableOverride = 1
      var view = makeView(svc)
      view.openAddMode()
      compare(findChild(view, "addBrowseButton").visible, true)
      view.openCreateMode()
      compare(findChild(view, "createBrowseButton").visible, true)
    }

    // Reading .visible reflects effective visibility, so the create form must
    // be open for its button's own binding to be observable.
    function test_noPortalCreateBrowseHidden() {
      var svc = makeService({})
      svc._portalAvailableOverride = 0
      var view = makeView(svc)
      view.openCreateMode()
      compare(findChild(view, "createBrowseButton").visible, false)
    }

    // The availability guard sits after the override check, so the test hook
    // keeps working when the portal is unavailable.
    function test_overrideHookRunsWhenPortalUnavailable() {
      var calls = 0
      var svc = makeService({ override: function(purpose, config) {
        calls++
        return { url: "file:///home/alex/vaults/x.vc" }
      } })
      svc._portalAvailableOverride = 0
      var view = makeView(svc)
      view.openAddMode()
      findChild(view, "addBrowseButton").clicked()
      compare(calls, 1, "override hook still runs")
      compare(findChild(view, "addPathInput").text, "/home/alex/vaults/x.vc")
    }

    // REVIEW D1: in list mode PanelKeyCatcher swallows Tab, so the Cryptomator
    // buttons need letter shortcuts (the list-mode nav model is shortcuts).
    function test_cmButtonsReachableByKeyboardShortcuts() {
      var purposes = []
      var svc = makeService({ override: function(purpose, config) {
        purposes.push(purpose)
        return { hold: true }
      } })
      svc._portalAvailableOverride = 1
      var view = makeView(svc)
      compare(view.cmInstalled, true, "fake cryptomator binary found")
      // "o" asks the picker for a Cryptomator vault (Open vault…).
      view.handleListKey("o")
      compare(purposes.length, 1, "o must request the picker")
      compare(purposes[0], "cryptomator")
      compare(svc.pickerOpen, true)
      svc._pickerResolve("")
      // "N" launches Cryptomator with no argument and closes the panel.
      var closed = 0
      view.closePanelRequested.connect(function() { closed++ })
      var before = Quickshell.detachedCalls.length
      view.handleListKey("N")
      compare(closed, 1, "New vault… closes the panel so Cryptomator gets the keyboard")
      compare(Quickshell.detachedCalls.length, before + 1, "one detached launch")
      var argv = Quickshell.detachedCalls[Quickshell.detachedCalls.length - 1]
      compare(argv.length, 1, "launched with no argument: " + JSON.stringify(argv))
      // Shortcuts are inert while busy.
      svc.busy = true
      view.handleListKey("o")
      compare(purposes.length, 1, "no pick while busy")
      svc.busy = false
    }

    // AUDIT: the Cryptomator section also shows under the setup card (CLI
    // missing), so its shortcuts must work there too.
    function test_cmShortcutsWorkUnderSetupCard() {
      var purposes = []
      var svc = makeService({ override: function(purpose, config) {
        purposes.push(purpose)
        return { hold: true }
      } })
      svc._portalAvailableOverride = 1
      Quickshell.processHandler = function(argv) { return { exitCode: 127, stdout: "" } }
      svc.probeEnvironment()
      var view = makeView(svc)
      compare(view.needsSetup, true, "CLI missing: setup card")
      compare(view.cmInstalled, true)
      compare(findChild(view, "cryptomatorSection").visible, true, "section shows under the setup card")
      view.handleListKey("o")
      compare(purposes.length, 1, "o must request the picker under the setup card")
      compare(purposes[0], "cryptomator")
      svc._pickerResolve("")
      var before = Quickshell.detachedCalls.length
      view.handleListKey("N")
      compare(Quickshell.detachedCalls.length, before + 1, "N must launch Cryptomator under the setup card")
    }

    function portalProbeCount() {
      var n = 0
      for (var i = 0; i < Quickshell.startedProcesses.length; i++) {
        var c = Quickshell.startedProcesses[i].command
        if (c[0] === "/usr/bin/busctl" && c.indexOf("get-property") !== -1) n++
      }
      return n
    }

    // AUDIT: the portal can come up after the shell (login race). A failed
    // start probe must not hide Browse for the whole session: opening the
    // panel probes again, but only while the portal is unknown or missing.
    function test_portalProbedAgainOnPanelOpenWhileMissing() {
      var svc = makeService({})
      var portalUp = false
      var base = Quickshell.processHandler
      Quickshell.processHandler = function(argv, stdin, proc) {
        if (argv[0] === "/usr/bin/busctl") {
          return portalUp ? { exitCode: 0, stdout: "u 4\n" } : { exitCode: 1, stdout: "" }
        }
        return base(argv, stdin, proc)
      }
      svc.probePortalFileChooser()
      compare(svc.pickerAvailable, false, "portal not up at shell start")
      compare(portalProbeCount(), 1)
      portalUp = true
      svc.panelOpen = true
      compare(portalProbeCount(), 2, "panel open probes again while missing")
      compare(svc.pickerAvailable, true, "Browse appears once the portal is up")
      svc.panelOpen = false
      svc.panelOpen = true
      compare(portalProbeCount(), 2, "no probe once the portal is known")
    }

    // REVIEW D2a: screen lock while a pick is in flight must cancel the pick,
    // otherwise pickerOpen stays true and every panel stays yielded forever.
    function test_lockCancelsPendingPick() {
      var svc = makeService({ override: function(purpose, config) { return { hold: true } } })
      svc._portalAvailableOverride = 1
      var picked = []
      svc.filePicked.connect(function(purpose, path, errorKey) {
        picked.push([purpose, path, errorKey])
      })
      compare(svc.pickFile("add", ""), true)
      compare(svc.pickerOpen, true)
      svc.handleSessionLockedChanged(true)
      compare(svc.pickerOpen, false, "lock must cancel the pending pick")
      compare(picked.length, 1)
      compare(picked[0][1], "", "cancel: no path")
      compare(picked[0][2], "", "cancel: no error")
      svc.handleSessionLockedChanged(false)
      compare(svc.pickFile("add", ""), true, "picking works again after unlock")
    }

    // REVIEW D2b: if the portal vanishes while a pick is in flight (crash,
    // killed on lock), the FileDialog never resolves; a watchdog that runs
    // only while the picker is open must cancel the pick.
    function test_watchdogCancelsPickWhenPortalVanishes() {
      var svc = makeService({ override: function(purpose, config) { return { hold: true } } })
      svc._portalAvailableOverride = 1
      svc._pickerWatchdogMsOverride = 50
      compare(svc.pickFile("add", ""), true)
      compare(svc.pickerOpen, true)
      svc._portalAvailableOverride = 0 // portal gone
      tryVerify(function() { return !svc.pickerOpen }, 5000,
        "watchdog must cancel the pick when the portal is gone")
      compare(svc.pickerOpen, false)
      // With the portal present the watchdog leaves the pick alone.
      svc._portalAvailableOverride = 1
      compare(svc.pickFile("add", ""), true)
      wait(300)
      compare(svc.pickerOpen, true, "watchdog must not cancel a healthy pick")
      svc._pickerResolve("")
      compare(svc.pickerOpen, false)
    }

    // REVIEW D4: the dialog's start folder / proposed name are file URLs; a
    // typed path with spaces, '#', '%' or '?' must be percent-encoded or the
    // URL is wrong (and Qt warns "cannot set selected file").
    function test_startFolderAndNameArePercentEncoded() {
      var configs = []
      var svc = makeService({
        override: function(purpose, config) { configs.push(config); return { hold: true } },
        statSizes: { "/home/alex/wei rd#100%dir?": 4096 }
      })
      svc._portalAvailableOverride = 1
      svc.pickFile("add", "/home/alex/wei rd#100%dir?/my vault.vc")
      tryVerify(function() { return configs.length === 1 }, 5000)
      compare(configs[0].currentFolder, "file:///home/alex/wei%20rd%23100%25dir%3F",
        "start folder must be percent-encoded")
      svc._pickerResolve("")
      svc.pickFile("create", "/home/alex/wei rd#100%dir?/new vault.vc")
      tryVerify(function() { return configs.length === 2 }, 5000)
      compare(configs[1].currentFolder, "file:///home/alex/wei%20rd%23100%25dir%3F")
      compare(configs[1].selectedFile, "file:///home/alex/wei%20rd%23100%25dir%3F/new%20vault.vc",
        "proposed name must be percent-encoded")
      svc._pickerResolve("")
    }
  }
}
