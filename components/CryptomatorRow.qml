import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/Model.js" as Model

// Single Cryptomator vault row in the panel list. Matches VaultRow.qml measures
// and styling, with Unlock/Lock/Show actions, conditional folder button, and
// "⋯" -> "Change label…" secondary action (never Open read-only, Add, or Remove).
BorderSurface {
  id: root

  required property var row
  required property var strings
  property bool selected: false
  property bool menuOpen: false
  property bool disabled: false
  property bool labelsDisabled: false

  signal unlockRequested()
  signal lockRequested()
  signal showInAppRequested()
  signal folderRequested()
  signal editLabelRequested()
  signal menuToggled()
  signal rowHovered()

  readonly property bool isOpen: !!(row && row.isOpen)
  readonly property bool showTrayHint: !!(row && row.state === "open-nolock")
  readonly property bool hasMoreMenu: !labelsDisabled && !!(row && row.canEditLabel)
  readonly property string stateLabel: {
    if (!row) return ""
    if (row.state === "open") return strings.t("cryptomator.state.unlocked")
    if (row.state === "open-nolock") return strings.t("cryptomator.state.openNoLock")
    if (row.state === "attention") return strings.t("cryptomator.state.attention")
    if (row.state === "unknown") {
      return row.duplicateName
        ? strings.t("cryptomator.state.unknownDuplicate")
        : strings.t("cryptomator.state.unknown")
    }
    return strings.t("cryptomator.state.locked")
  }

  Layout.fillWidth: true
  implicitHeight: outerCol.implicitHeight + Style.space(12)
  radius: Style.cornerRadius
  color: root.selected
    ? Style.focusFillFor(Commons.Color.popups.text, Commons.Color.accent)
    : (rowHover.containsMouse
      ? Style.hoverFillFor(Commons.Color.popups.text, Commons.Color.accent)
      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04))
  borderSpec: root.selected
    ? Border.flat(Model.TEAL_ACCENT, 2)
    : Border.controlSpec("normal", Commons.Color.popups.text, Commons.Color.accent)

  MouseArea {
    id: rowHover
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
    onEntered: root.rowHovered()
  }

  ColumnLayout {
    id: outerCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: Style.space(6)
    spacing: Style.space(6)

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(8)

      // Status dot indicator (teal when unlocked, muted outline otherwise).
      Rectangle {
        Layout.preferredWidth: 8
        Layout.preferredHeight: 8
        Layout.alignment: Qt.AlignVCenter
        radius: 4
        color: root.isOpen ? Model.TEAL_ACCENT : "transparent"
        border.width: root.isOpen ? 0 : 1.5
        border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(2)

        PlainText {
          objectName: "cmRowLabel"
          Layout.fillWidth: true
          text: root.row ? Model.sanitizeText(root.row.label) : ""
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }

        PlainText {
          objectName: "cmRowPath"
          Layout.fillWidth: true
          text: root.row ? Model.sanitizeText(root.row.displayPath) : ""
          font.pixelSize: Style.font.caption
          elide: Text.ElideMiddle
          opacity: 0.85
        }

        PlainText {
          objectName: "cmRowState"
          Layout.fillWidth: true
          text: root.stateLabel
          font.pixelSize: Style.font.caption
          color: Commons.Color.popups.text
          font.bold: root.isOpen
          wrapMode: Text.WordWrap
          opacity: root.isOpen ? 1.0 : 0.85
        }

        PlainText {
          objectName: "cmRowTrayHint"
          visible: root.showTrayHint
          Layout.fillWidth: true
          text: root.strings.t("cryptomator.hint.tray")
          font.pixelSize: Style.font.caption
          color: Commons.Color.popups.text
          wrapMode: Text.WordWrap
          opacity: 0.85
        }
      }

      // Compact trailing controls so long/German labels never get squeezed.
      RowLayout {
        Layout.alignment: Qt.AlignVCenter
        spacing: Style.space(4)

        PanelActionButton {
          objectName: "cmRowFolderButton"
          visible: !!(root.row && root.row.canOpenFolder)
          iconText: "\u{F024B}"
          tooltipText: Model.neutralizeMarkup(root.strings.t("row.openFolder"))
          bordered: true
          enabled: !root.disabled
          onClicked: root.folderRequested()
        }

        Button {
          objectName: "cmRowUnlockButton"
          visible: !!(root.row && root.row.canOpen)
          text: Model.neutralizeMarkup(root.strings.t("cryptomator.action.unlock"))
          bordered: true
          enabled: !root.disabled
          fontSize: Style.font.caption
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          onClicked: root.unlockRequested()
        }

        Button {
          objectName: "cmRowLockButton"
          visible: !!(root.row && root.row.canClose)
          text: Model.neutralizeMarkup(root.strings.t("cryptomator.action.lock"))
          bordered: true
          enabled: !root.disabled
          fontSize: Style.font.caption
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          onClicked: root.lockRequested()
        }

        Button {
          objectName: "cmRowMoreButton"
          visible: root.hasMoreMenu
          text: "⋯"
          tooltipText: Model.neutralizeMarkup(root.strings.t("row.more"))
          bordered: true
          enabled: !root.disabled
          fontSize: Style.font.caption
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(4)
          onClicked: root.menuToggled()
        }
      }
    }

    // Secondary action strip: "Show in Cryptomator" (for attention/unknown/open-nolock)
    // and "Change label…" when "⋯" is toggled open.
    RowLayout {
      visible: !!(root.row && (root.row.canShowInApp || (root.menuOpen && root.hasMoreMenu)))
      Layout.fillWidth: true
      spacing: Style.space(6)

      Item { Layout.fillWidth: true }

      Button {
        objectName: "cmRowShowButton"
        visible: !!(root.row && root.row.canShowInApp)
        text: Model.neutralizeMarkup(root.strings.t("cryptomator.action.show"))
        bordered: true
        enabled: !root.disabled
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.showInAppRequested()
      }

      Button {
        objectName: "cmRowEditLabelButton"
        visible: root.menuOpen && root.hasMoreMenu
        text: Model.neutralizeMarkup(root.strings.t("cryptomator.action.changeLabel"))
        bordered: true
        enabled: !root.disabled
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.editLabelRequested()
      }
    }
  }
}
