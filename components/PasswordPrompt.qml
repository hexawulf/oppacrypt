import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/Model.js" as Model

// Masked password prompt for unlocking a vault. Clears its field immediately
// on submit, cancel, wrong password, or hide so the secret never lingers.
ColumnLayout {
  id: root

  required property var strings
  property string vaultPath: ""
  property string vaultName: ""
  property string vaultLabel: ""
  property bool readOnly: false
  property bool busy: false
  property string errorMessage: ""
  property bool errorNeutral: false
  property bool revealed: false

  readonly property bool inputActiveFocus: passwordField.activeFocus
  readonly property Item inputItem: passwordField

  signal submitted(string password)
  signal cancelled()

  spacing: Style.space(10)

  function clearAndFocus() {
    passwordField.text = ""
    revealed = false
    passwordField.forceActiveFocus()
  }

  function clearField() {
    passwordField.text = ""
    revealed = false
  }

  function submitNow() {
    if (root.busy) return
    var pw = passwordField.text
    if (!pw || Model.utf8ByteLength(pw) === 0) return
    passwordField.text = ""
    revealed = false
    root.submitted(pw)
  }

  onVisibleChanged: {
    if (!visible) clearField()
  }

  PlainText {
    Layout.fillWidth: true
    text: (root.readOnly ? root.strings.t("password.titleRo") : root.strings.t("password.title"))
      .arg(Model.sanitizeText(root.vaultLabel || root.vaultName))
    font.pixelSize: Style.font.subtitle
    font.bold: true
    elide: Text.ElideRight
  }

  PlainText {
    Layout.fillWidth: true
    text: Model.shortenPathMiddle(root.vaultPath, 44)
    font.pixelSize: Style.font.caption
    elide: Text.ElideMiddle
    opacity: 0.8
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(6)

    TextField {
      id: passwordField
      objectName: "passwordInput"
      Layout.fillWidth: true
      password: true
      revealed: root.revealed
      enabled: !root.busy
      placeholderText: root.strings.t("password.placeholder")
      Keys.onReturnPressed: root.submitNow()
      Keys.onEnterPressed: root.submitNow()
      Keys.onEscapePressed: {
        root.clearField()
        root.cancelled()
      }
    }

    Button {
      id: revealBtn
      objectName: "passwordRevealButton"
      text: Model.neutralizeMarkup(root.revealed ? root.strings.t("password.hide") : root.strings.t("password.show"))
      bordered: true
      focusable: true
      enabled: !root.busy
      onClicked: root.revealed = !root.revealed
    }
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("password.polkitHint")
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
    opacity: 0.85
  }

  BorderSurface {
    visible: root.errorMessage !== ""
    Layout.fillWidth: true
    implicitHeight: errText.implicitHeight + Style.space(10)
    radius: Style.cornerRadius
    color: root.errorNeutral
      ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08)
      : Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.16)
    borderSpec: Border.flat(root.errorNeutral ? Commons.Color.accent : Commons.Color.urgent, 1)

    PlainText {
      id: errText
      objectName: "passwordErrorText"
      anchors.fill: parent
      anchors.margins: Style.space(5)
      text: Model.sanitizeText(root.errorMessage)
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
      color: root.errorNeutral ? Commons.Color.popups.text : Commons.Color.popups.text
    }
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(8)

    Button {
      id: submitBtn
      objectName: "passwordSubmitButton"
      text: Model.neutralizeMarkup(root.strings.t("password.submit"))
      bordered: true
      focusable: true
      enabled: !root.busy && passwordField.text.length > 0
      onClicked: root.submitNow()
    }

    Button {
      id: cancelBtn
      objectName: "passwordCancelButton"
      text: Model.neutralizeMarkup(root.strings.t("panel.cancel"))
      bordered: true
      focusable: true
      enabled: !root.busy
      onClicked: {
        root.clearField()
        root.cancelled()
      }
    }

    Item { Layout.fillWidth: true }
  }
}
