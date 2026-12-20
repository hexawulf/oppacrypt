import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/Model.js" as Model

// Shown when oppacrypt-cli is missing, older than 0.6.0, or the polkit policy
// is not installed. Displays the exact command to copy; never runs installers.
ColumnLayout {
  id: root

  required property var setupInfo
  required property var strings

  property bool copied: false

  signal copyCommandRequested(string command)
  signal refreshRequested()

  spacing: Style.space(10)

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(10)

    Image {
      source: Qt.resolvedUrl("../assets/oppacrypt-128.png")
      Layout.preferredWidth: 40
      Layout.preferredHeight: 40
      sourceSize: Qt.size(80, 80)
      fillMode: Image.PreserveAspectFit
      smooth: true
      focus: false
      activeFocusOnTab: false
    }

    ColumnLayout {
      Layout.fillWidth: true
      spacing: Style.space(2)

      PlainText {
        Layout.fillWidth: true
        text: root.strings.t("setup.title")
        font.pixelSize: Style.font.subtitle
        font.bold: true
        wrapMode: Text.WordWrap
      }

      PlainText {
        Layout.fillWidth: true
        text: {
          if (!root.setupInfo) return ""
          if (root.setupInfo.reason === "outdated-cli") {
            return root.strings.t("setup.outdatedCli").arg(Model.sanitizeText(root.setupInfo.version || ""))
          }
          return root.strings.t(root.setupInfo.messageKey || "setup.missingCli")
        }
        font.pixelSize: Style.font.body
        wrapMode: Text.WordWrap
        opacity: 0.9
      }
    }
  }

  BorderSurface {
    Layout.fillWidth: true
    implicitHeight: cmdText.implicitHeight + Style.space(14)
    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
    borderSpec: Border.controlSpec("normal", Commons.Color.popups.text, Commons.Color.accent)
    radius: Style.cornerRadius

    PlainText {
      id: cmdText
      anchors.fill: parent
      anchors.margins: Style.space(7)
      text: root.setupInfo ? String(root.setupInfo.command || "") : ""
      font.pixelSize: Style.font.caption
      wrapMode: Text.WrapAnywhere
    }
  }

  PlainText {
    Layout.fillWidth: true
    text: root.strings.t("setup.hint")
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
    opacity: 0.85
  }

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(8)

    Button {
      id: copyBtn
      objectName: "setupCopyButton"
      text: Model.neutralizeMarkup(root.copied ? root.strings.t("panel.copied") : root.strings.t("panel.copy"))
      bordered: true
      focusable: true
      onClicked: {
        if (root.setupInfo && root.setupInfo.command) {
          root.copyCommandRequested(root.setupInfo.command)
          root.copied = true
          copiedReset.restart()
        }
      }
    }

    Button {
      id: refreshBtn
      objectName: "setupRefreshButton"
      text: Model.neutralizeMarkup(root.strings.t("panel.refresh"))
      bordered: true
      focusable: true
      onClicked: root.refreshRequested()
    }

    Item { Layout.fillWidth: true }
  }

  Timer {
    id: copiedReset
    interval: 2000
    onTriggered: root.copied = false
  }
}
