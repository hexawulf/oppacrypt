import QtQuick
import QtTest
import "../../components" as Components
import "../../lib/Model.js" as Model

Item {
  id: host
  width: 440
  height: 700

  TestCase {
    id: tc
    name: "OppacryptForms"
    when: windowShown

    Component {
      id: fakeSvcComp
      QtObject {
        property bool probed: true
        property bool cliFound: true
        property string cliVersion: "0.6.2"
        property bool policyFound: true
        property var setupInfo: Model.setupState(true, "0.6.2", true)
        property bool needsSetup: false
        property bool vaultsFileDamaged: false
        property string vaultsFileError: ""
        property var configuredVaults: [{ path: "/home/alex/vaults/existing.vc", label: "Existing", readOnly: false }]
        property var openVaults: []
        property var rows: []
        property int openCount: 0
        property bool busy: false
        property string activeOp: ""
        property string activeTarget: ""
        property bool awaitingPolkit: false
        property var lastResult: null
    property string statusError: ""

        property var existingPaths: ({ "/home/alex/vaults/taken.vc": true })
        property var added: []
        property var created: []

        signal operationFinished(string action, int exitCode, string kind, bool focusPassword)
    signal wipeRequested()

        function clearLastResult() { lastResult = null }
        function addVault(path, label, ro) {
          added = added.concat([[path, label, ro]])
          return { ok: true, errorKey: "" }
        }
        property bool deferExists: false
        property var pendingExists: null
        function checkPathExists(path, cb) {
          if (deferExists) { pendingExists = function() { cb(existingPaths[path] === true) }; return }
          cb(existingPaths[path] === true)
        }
        function createVault(path, sizeArg, fsType, pw, addToList, label) {
          created = created.concat([[path, sizeArg, fsType, pw, addToList]])
          return true
        }
      }
    }

    Component {
      id: contentComp
      Components.VaultPanelContent { anchors.fill: parent }
    }

    function test_addFormValidationAndSubmit() {
      var svc = createTemporaryObject(fakeSvcComp, host)
      var view = createTemporaryObject(contentComp, host, { service: svc })
      view.openAddMode()
      wait(10)

      var pathIn = findChild(view, "addPathInput")
      var labelIn = findChild(view, "addLabelInput")
      var roBtn = findChild(view, "addReadOnlyToggle")
      var submitBtn = findChild(view, "addSubmitButton")
      var errText = findChild(view, "addErrorText")

      // Relative path rejected.
      pathIn.text = "relative.vc"
      submitBtn.clicked()
      verify(errText.text.length > 0)
      compare(svc.added.length, 0)

      // Bad derived name rejected.
      pathIn.text = "/home/alex/vaults/.vc"
      submitBtn.clicked()
      verify(errText.text.length > 0)
      compare(svc.added.length, 0)

      // Duplicate path rejected.
      pathIn.text = "/home/alex/vaults/existing.vc"
      submitBtn.clicked()
      verify(errText.text.length > 0)
      compare(svc.added.length, 0)

      // Valid submission succeeds and returns to list mode.
      pathIn.text = "/home/alex/vaults/personal.vc"
      labelIn.text = "Personal"
      roBtn.clicked()
      submitBtn.clicked()
      compare(svc.added.length, 1)
      compare(svc.added[0][0], "/home/alex/vaults/personal.vc")
      compare(svc.added[0][1], "Personal")
      compare(svc.added[0][2], true)
      compare(view.mode, "list")
    }

    function test_createFormValidationWeakAdvisoryAndPasswordClearing() {
      var svc = createTemporaryObject(fakeSvcComp, host)
      var view = createTemporaryObject(contentComp, host, { service: svc })
      view.openCreateMode()
      wait(10)

      var pathIn = findChild(view, "createPathInput")
      var sizeIn = findChild(view, "createSizeInput")
      var unitGiB = findChild(view, "createUnitGiB")
      var fsExt4 = findChild(view, "createFsExt4")
      var pw1 = findChild(view, "createPassword1")
      var pw2 = findChild(view, "createPassword2")
      var weakWarn = findChild(view, "createWeakWarning")
      var noRec = findChild(view, "createNoRecoveryNote")
      var submitBtn = findChild(view, "createSubmitButton")
      var errText = findChild(view, "createErrorText")

      compare(noRec.visible, true)
      // Two vault password fields, then a system popup: say which password.
      var polkitHint = findChild(view, "createPolkitHint")
      compare(polkitHint.visible, true)
      verify(polkitHint.text.indexOf("sudo password") !== -1, polkitHint.text)

      // Relative path rejected.
      pathIn.text = "rel.vc"
      sizeIn.text = "16"
      pw1.text = "short"
      pw2.text = "short"
      submitBtn.clicked()
      verify(errText.text.length > 0)
      compare(svc.created.length, 0)

      // Size below 4 MiB rejected.
      pathIn.text = "/home/alex/vaults/new.vc"
      sizeIn.text = "2"
      submitBtn.clicked()
      verify(errText.text.length > 0)
      compare(svc.created.length, 0)

      // Existing file rejected via checkPathExists.
      pathIn.text = "/home/alex/vaults/taken.vc"
      sizeIn.text = "16"
      submitBtn.clicked()
      verify(errText.text.length > 0)
      compare(svc.created.length, 0)

      // Mismatched passwords rejected.
      pathIn.text = "/home/alex/vaults/new.vc"
      pw1.text = "first-pass"
      pw2.text = "second-pass"
      submitBtn.clicked()
      verify(errText.text.length > 0)
      compare(svc.created.length, 0)

      // Short password shows advisory warning, but DOES NOT block creation!
      pw1.text = "shortpw"
      pw2.text = "shortpw"
      compare(weakWarn.visible, true)
      unitGiB.clicked()
      sizeIn.text = "1"
      fsExt4.clicked()
      submitBtn.clicked()
      compare(svc.created.length, 1)
      compare(svc.created[0][0], "/home/alex/vaults/new.vc")
      compare(svc.created[0][1], "1G")
      compare(svc.created[0][2], "ext4")
      compare(svc.created[0][3], "shortpw")
      // Password fields MUST be cleared immediately on submit.
      compare(pw1.text, "")
      compare(pw2.text, "")
    }
  
    // SECRETS-001 (security audit 2026-12-21): a path check that is still
    // running when the user cancels, or the panel closes or locks, must not
    // go on to create the vault with the captured password.
    function fillCreate(view) {
      findChild(view, "createPathInput").text = "/home/alex/vaults/new.vc"
      findChild(view, "createSizeInput").text = "16"
      findChild(view, "createPassword1").text = "canary-pass-123"
      findChild(view, "createPassword2").text = "canary-pass-123"
    }

    function test_createAfterCancelDuringPathCheckDoesNothing() {
      var svc = createTemporaryObject(fakeSvcComp, host, { deferExists: true })
      var view = createTemporaryObject(contentComp, host, { service: svc })
      view.openCreateMode()
      wait(10)
      fillCreate(view)
      findChild(view, "createSubmitButton").clicked()
      verify(svc.pendingExists !== null, "no path check started")
      findChild(view, "createCancelButton").clicked()
      svc.pendingExists()
      compare(svc.created.length, 0, "the vault was created after Cancel")
    }

    function test_createAfterWipeDuringPathCheckDoesNothing() {
      var svc = createTemporaryObject(fakeSvcComp, host, { deferExists: true })
      var view = createTemporaryObject(contentComp, host, { service: svc })
      view.openCreateMode()
      wait(10)
      fillCreate(view)
      findChild(view, "createSubmitButton").clicked()
      verify(svc.pendingExists !== null, "no path check started")
      // Panel close and screen lock both wipe the panel back to the list.
      svc.wipeRequested()
      svc.pendingExists()
      compare(svc.created.length, 0, "the vault was created after the wipe")
      // A fresh submit still works.
      view.openCreateMode()
      wait(10)
      fillCreate(view)
      findChild(view, "createSubmitButton").clicked()
      svc.pendingExists()
      compare(svc.created.length, 1)
    }
  }
}
