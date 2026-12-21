import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/Model.js" as Model

// Form for adding an existing vault file to vaults.json.
ColumnLayout {
  id: root

  required property var service
  required property var strings

  property bool readOnlyDefault: false
  property string errorMessage: ""
  readonly property Item inputItem: pathField

  signal submitted()
  signal cancelled()
  // The Browse… button asks the service-owned picker for a path.
  signal browseRequested(string startPath)

  spacing: Style.space(8)

  // Result of a picker run: fill the path field and focus it, or show the
  // error. Cancel (empty path, empty error) changes nothing.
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

  function resetAndFocus() {
    pathField.text = ""
    labelField.text = ""
    readOnlyDefault = false
    errorMessage = ""
    pathField.forceActiveFocus()
  }

  function submitNow() {
    errorMessage = ""
    if (!root.service) return
    let existing = root.service.configuredVaults || []
    let v = Model.validateAddForm(pathField.text, labelField.text, existing)
    if (!v.ok) {
      errorMessage = root.strings.t(v.errorKey)
      return
    }
    let res = root.service.addVault(v.path, v.label, root.readOnlyDefault)
    if (!res || !res.ok) {
      errorMessage = root.strings.t((res && res.errorKey) ? res.errorKey : "result.other")
      return
    }
    pathField.text = ""
    labelField.text = ""
    readOnlyDefault = false
    root.submitted()
  }

  onVisibleChanged: {
    if (!visible) errorMessage = ""
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("add.title")
    font.pixelSize: Style.font.subtitle
    font.bold: true
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("add.pathLabel")
    font.pixelSize: Style.font.caption
    opacity: 0.85
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(6)

    Field {
      id: pathField
      objectName: "addPathInput"
      Layout.fillWidth: true
      placeholderText: root.strings.t("add.pathPlaceholder")
      Keys.onReturnPressed: root.submitNow()
      Keys.onEnterPressed: root.submitNow()
      Keys.onEscapePressed: root.cancelled()
    }

    Button {
      objectName: "addBrowseButton"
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

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("add.labelLabel")
    font.pixelSize: Style.font.caption
    opacity: 0.85
  }

  Field {
    id: labelField
    objectName: "addLabelInput"
    Layout.fillWidth: true
    placeholderText: root.strings.t("add.labelPlaceholder")
    Keys.onReturnPressed: root.submitNow()
    Keys.onEnterPressed: root.submitNow()
    Keys.onEscapePressed: root.cancelled()
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(8)

    Button {
      objectName: "addReadOnlyToggle"
      text: Model.neutralizeMarkup((root.readOnlyDefault ? "[x] " : "[ ] ") + root.strings.t("add.readOnly"))
      bordered: true
      selected: root.readOnlyDefault
      focusable: true
      fontSize: Style.font.caption
      onClicked: root.readOnlyDefault = !root.readOnlyDefault
    }

    Item { Layout.fillWidth: true }
  }

  BorderSurface {
    visible: root.errorMessage !== ""
    Layout.fillWidth: true
    implicitHeight: addErr.implicitHeight + Style.space(10)
    radius: Style.cornerRadius
    color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
    borderSpec: Border.flat(Commons.Color.urgent, 1)

    PlainText {
      id: addErr
      objectName: "addErrorText"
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
      objectName: "addSubmitButton"
      text: Model.neutralizeMarkup(root.strings.t("add.submit"))
      bordered: true
      focusable: true
      onClicked: root.submitNow()
    }

    Button {
      objectName: "addCancelButton"
      text: Model.neutralizeMarkup(root.strings.t("panel.cancel"))
      bordered: true
      focusable: true
      onClicked: root.cancelled()
    }

    Item { Layout.fillWidth: true }
  }
}
