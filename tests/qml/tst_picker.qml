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
  }
}
