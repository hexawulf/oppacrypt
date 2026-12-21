import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/Model.js" as Model

// Form for creating a new fixed-size VeraCrypt-compatible vault through
// oppacrypt-cli via pkexec. Validates path, non-existence, size, filesystem
// and double-entered password; clears password fields on submit/cancel/hide.
ColumnLayout {
  id: root

  required property var service
  required property var strings

  property string sizeUnit: "MiB"
  property string fsType: "exfat"
  property bool revealed: false
  property bool checkingPath: false
  // Bumped on every wipe: a path check that started before it must not
  // go on to create the vault with the password it captured.
  property int _submitGen: 0
  property string errorMessage: ""
  // After a failed attempt the path is still there and the passwords are not.
  readonly property Item inputItem: pathField.text === "" ? pathField : pwField1

  readonly property bool showWeakWarning: pwField1.text.length > 0 && pwField1.text.length < Model.PASSWORD_ADVISORY_MIN_CHARS

  signal cancelled()
  signal browseRequested(string startPath)

  spacing: Style.space(7)

  // Result of a picker run: fill the path field and focus it, or show the
  // error. Cancel (empty path, empty error) changes nothing. The
  // "file must not exist" rule is enforced on submit, not here.
  function applyPickedPath(path, errorKey) {
    if (errorKey !== "") {
      errorMessage = root.strings.t(errorKey)
      return
    }
    if (path === "") return
    errorMessage = ""
    pathField.text = path
    pathField.forceActiveFocus()
  }

  function clearPasswords() {
    pwField1.text = ""
    pwField2.text = ""
    revealed = false
    _submitGen += 1
    checkingPath = false
  }

  function resetAndFocus() {
    pathField.text = ""
    sizeField.text = "256"
    sizeUnit = "MiB"
    fsType = "exfat"
    clearPasswords()
    checkingPath = false
    errorMessage = ""
    pathField.forceActiveFocus()
  }

  function submitNow() {
    if (checkingPath || (root.service && root.service.busy)) return
    errorMessage = ""

    let candidatePath = pathField.text
    let candidateSize = sizeField.text
    let candidateUnit = root.sizeUnit
    let candidateFs = root.fsType
    let pw1 = pwField1.text
    let pw2 = pwField2.text

    let pre = Model.validateCreateForm({
      path: candidatePath,
      exists: false,
      sizeNum: candidateSize,
      sizeUnit: candidateUnit,
      fsType: candidateFs,
      password: pw1,
      confirm: pw2
    })
    if (!pre.ok) {
      errorMessage = root.strings.t(pre.errorKey)
      return
    }

    if (!root.service) return
    checkingPath = true
    let gen = _submitGen
    root.service.checkPathExists(pre.path, function(exists) {
      if (gen !== root._submitGen || !root.visible) return
      root.checkingPath = false
      let post = Model.validateCreateForm({
        path: pre.path,
        exists: exists === true,
        sizeNum: candidateSize,
        sizeUnit: candidateUnit,
        fsType: candidateFs,
        password: pw1,
        confirm: pw2
      })
      if (!post.ok) {
        root.errorMessage = root.strings.t(post.errorKey)
        return
      }
      root.clearPasswords()
      root.service.createVault(post.path, post.sizeArg, post.fsType, pw1, true, "")
    })
  }

  onVisibleChanged: {
    if (!visible) {
      clearPasswords()
      checkingPath = false
      errorMessage = ""
    }
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("create.title")
    font.pixelSize: Style.font.subtitle
    font.bold: true
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("create.pathLabel")
    font.pixelSize: Style.font.caption
    opacity: 0.85
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(6)

    Field {
      id: pathField
      objectName: "createPathInput"
      Layout.fillWidth: true
      placeholderText: root.strings.t("create.pathPlaceholder")
      Keys.onEscapePressed: {
        root.clearPasswords()
        root.cancelled()
      }
    }

    Button {
      objectName: "createBrowseButton"
      // A8: hidden when no FileChooser portal exists (the dialog would hang).
      visible: !!(root.service && root.service.pickerAvailable)
      text: Model.neutralizeMarkup(root.strings.t("panel.browse"))
      bordered: true
      focusable: true
      fontSize: Style.font.caption
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(4)
      onClicked: root.browseRequested(pathField.text)
    }
  }

  // Size (number + MiB/GiB) and Filesystem (exFAT/ext4) row.
  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(6)

    PlainText {
      text: root.strings.t("create.sizeLabel")
      font.pixelSize: Style.font.caption
      opacity: 0.85
    }

    Field {
      id: sizeField
      objectName: "createSizeInput"
      Layout.preferredWidth: Style.space(76)
      text: "256"
    }

    Button {
      objectName: "createUnitMiB"
      text: "MiB"
      bordered: true
      selected: root.sizeUnit === "MiB"
      focusable: true
      fontSize: Style.font.caption
      horizontalPadding: Style.space(7)
      verticalPadding: Style.space(4)
      onClicked: root.sizeUnit = "MiB"
    }

    Button {
      objectName: "createUnitGiB"
      text: "GiB"
      bordered: true
      selected: root.sizeUnit === "GiB"
      focusable: true
      fontSize: Style.font.caption
      horizontalPadding: Style.space(7)
      verticalPadding: Style.space(4)
      onClicked: root.sizeUnit = "GiB"
    }

    Item { Layout.fillWidth: true }
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(6)

    PlainText {
      text: root.strings.t("create.fsLabel")
      font.pixelSize: Style.font.caption
      opacity: 0.85
    }

    Button {
      objectName: "createFsExfat"
      text: Model.neutralizeMarkup(root.strings.t("create.fsExfat"))
      bordered: true
      selected: root.fsType === "exfat"
      focusable: true
      fontSize: Style.font.caption
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(4)
      onClicked: root.fsType = "exfat"
    }

    Button {
      objectName: "createFsExt4"
      text: Model.neutralizeMarkup(root.strings.t("create.fsExt4"))
      bordered: true
      selected: root.fsType === "ext4"
      focusable: true
      fontSize: Style.font.caption
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(4)
      onClicked: root.fsType = "ext4"
    }

    Item { Layout.fillWidth: true }
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("create.passwordLabel")
    font.pixelSize: Style.font.caption
    opacity: 0.85
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(6)

    Field {
      id: pwField1
      objectName: "createPassword1"
      Layout.fillWidth: true
      password: true
      revealed: root.revealed
      placeholderText: root.strings.t("password.placeholder")
      Keys.onEscapePressed: {
        root.clearPasswords()
        root.cancelled()
      }
    }

    Button {
      objectName: "createRevealButton"
      text: Model.neutralizeMarkup(root.revealed ? root.strings.t("password.hide") : root.strings.t("password.show"))
      bordered: true
      focusable: true
      fontSize: Style.font.caption
      onClicked: root.revealed = !root.revealed
    }
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("create.confirmLabel")
    font.pixelSize: Style.font.caption
    opacity: 0.85
  }

  Field {
    id: pwField2
    objectName: "createPassword2"
    Layout.fillWidth: true
    password: true
    revealed: root.revealed
    placeholderText: root.strings.t("create.confirmLabel")
    Keys.onReturnPressed: root.submitNow()
    Keys.onEnterPressed: root.submitNow()
    Keys.onEscapePressed: {
      root.clearPasswords()
      root.cancelled()
    }
  }

  // Advisory length warning (never blocks creation).
  PlainText {
    objectName: "createWeakWarning"
    visible: root.showWeakWarning
    Layout.fillWidth: true
    text: root.strings.t("create.weakWarning")
    font.pixelSize: Style.font.caption
    color: Commons.Color.popups.text
    font.italic: true
    wrapMode: Text.WordWrap
  }

  // The system popup comes right after two vault password fields.
  PlainText {
    objectName: "createPolkitHint"
    Layout.fillWidth: true
    text: root.strings.t("password.polkitHint")
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
    opacity: 0.85
  }

  // Required explicit notice: lost passwords cannot be recovered.
  PlainText {
    objectName: "createNoRecoveryNote"
    Layout.fillWidth: true
    text: root.strings.t("create.noRecovery")
    font.pixelSize: Style.font.caption
    font.bold: true
    wrapMode: Text.WordWrap
    opacity: 0.9
  }

  BorderSurface {
    visible: root.errorMessage !== ""
    Layout.fillWidth: true
    implicitHeight: createErr.implicitHeight + Style.space(10)
    radius: Style.cornerRadius
    color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
    borderSpec: Border.flat(Commons.Color.urgent, 1)

    PlainText {
      id: createErr
      objectName: "createErrorText"
      anchors.fill: parent
      anchors.margins: Style.space(5)
      text: Model.sanitizeText(root.errorMessage)
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(8)

    Button {
      objectName: "createSubmitButton"
      text: Model.neutralizeMarkup(root.strings.t("create.submit"))
      bordered: true
      focusable: true
      enabled: !root.checkingPath
      onClicked: root.submitNow()
    }

    Button {
      objectName: "createCancelButton"
      text: Model.neutralizeMarkup(root.strings.t("panel.cancel"))
      bordered: true
      focusable: true
      onClicked: {
        root.clearPasswords()
        root.cancelled()
      }
    }

    Item { Layout.fillWidth: true }
  }
}
