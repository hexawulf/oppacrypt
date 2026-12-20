import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/Model.js" as Model

// Single-field form for setting or clearing a Cryptomator vault's custom label
// stored in cryptomator.json (never touches Cryptomator's own settings.json).
ColumnLayout {
  id: root

  required property var service
  required property var strings

  property string vaultId: ""
  property string vaultPath: ""
  property string defaultLabel: ""
  property string errorMessage: ""
  readonly property Item inputItem: labelField

  signal submitted()
  signal cancelled()

  spacing: Style.space(8)

  function openForRow(row) {
    if (!row) return
    vaultId = String(row.id || "")
    vaultPath = String(row.path || "")
    defaultLabel = Model.sanitizeText(row.defaultLabel || "")
    errorMessage = ""
    labelField.text = Model.sanitizeText(row.customLabel || row.label || "")
    labelField.forceActiveFocus()
  }

  function clearForm() {
    vaultId = ""
    vaultPath = ""
    defaultLabel = ""
    labelField.text = ""
    errorMessage = ""
  }

  function submitNow() {
    errorMessage = ""
    if (!root.service || root.vaultId === "") return
    let res = root.service.setCryptomatorLabel(root.vaultId, labelField.text)
    if (!res || !res.ok) {
      let key = (res && res.errorKey) ? res.errorKey : "cryptomator.labelsSaveFailed"
      errorMessage = key === "cryptomator.labelsDamaged"
        ? root.strings.t(key).arg(Model.sanitizeText(root.service.cryptomatorLabelsError || "unreadable"))
        : root.strings.t(key)
      return
    }
    clearForm()
    root.submitted()
  }

  onVisibleChanged: {
    if (!visible) errorMessage = ""
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("cryptomator.labelForm.title")
    font.pixelSize: Style.font.subtitle
    font.bold: true
  }

  PlainText {
    Layout.fillWidth: true
    text: Model.shortenPathMiddle(root.vaultPath, 44)
    font.pixelSize: Style.font.caption
    elide: Text.ElideMiddle
    opacity: 0.85
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("cryptomator.labelForm.fieldLabel")
    font.pixelSize: Style.font.caption
    opacity: 0.85
  }

  Field {
    id: labelField
    objectName: "cmLabelInput"
    Layout.fillWidth: true
    placeholderText: root.defaultLabel
    Keys.onReturnPressed: root.submitNow()
    Keys.onEnterPressed: root.submitNow()
    Keys.onEscapePressed: root.cancelled()
  }

  PlainText {
    objectName: "cmLabelNote"
    Layout.fillWidth: true
    text: root.strings.t("cryptomator.labelForm.note")
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
    opacity: 0.85
  }

  BorderSurface {
    visible: root.errorMessage !== ""
    Layout.fillWidth: true
    implicitHeight: lblErr.implicitHeight + Style.space(10)
    radius: Style.cornerRadius
    color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
    borderSpec: Border.flat(Commons.Color.urgent, 1)

    PlainText {
      id: lblErr
      objectName: "cmLabelErrorText"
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
      objectName: "cmLabelSubmitButton"
      text: Model.neutralizeMarkup(root.strings.t("cryptomator.labelForm.save"))
      bordered: true
      focusable: true
      onClicked: root.submitNow()
    }

    Button {
      objectName: "cmLabelCancelButton"
      text: Model.neutralizeMarkup(root.strings.t("panel.cancel"))
      bordered: true
      focusable: true
      onClicked: root.cancelled()
    }

    Item { Layout.fillWidth: true }
  }
}
