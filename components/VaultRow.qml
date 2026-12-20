import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../lib/Model.js" as Model

// Single vault row in the panel list. Shows label, middle-shortened path,
// state text, primary open/close action, folder action when open, and a
// collapsible secondary action row (open read-only, add to list, remove).
BorderSurface {
  id: root

  required property var row
  required property var strings
  property bool selected: false
  property bool menuOpen: false
  property bool disabled: false

  signal openRequested(bool readOnly)
  signal closeRequested()
  signal folderRequested()
  signal addRequested()
  signal removeRequested()
  signal menuToggled()
  signal rowHovered()

  readonly property bool isOpen: row && row.state === "open"
  readonly property bool isDimmed: row && (row.missing === true || row.unreadable === true)
  readonly property string stateLabel: {
    if (!row) return ""
    if (row.openElsewhere) return strings.t("row.state.openElsewhere")
    if (row.ownedByOther) return strings.t("row.state.otherUser")
    if (row.missing) return strings.t("row.state.missing")
    if (row.unreadable) return strings.t("row.state.unreadable")
    if (row.state === "open" && !row.tracked) return strings.t("row.state.untracked")
    if (row.state === "open") return row.readOnly ? strings.t("row.state.openRo") : strings.t("row.state.open")
    return strings.t("row.state.closed")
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

      // Status dot indicator (teal when open, muted outline when closed/missing).
      Rectangle {
        Layout.preferredWidth: 8
        Layout.preferredHeight: 8
        Layout.alignment: Qt.AlignVCenter
        radius: 4
        color: root.isOpen ? Model.TEAL_ACCENT : "transparent"
        border.width: root.isOpen ? 0 : 1.5
        border.color: root.isDimmed
          ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.4)
          : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.65)
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(2)
        opacity: root.isDimmed ? 0.86 : 1.0

        PlainText {
          objectName: "vaultRowLabel"
          Layout.fillWidth: true
          text: root.row ? Model.sanitizeText(root.row.label) : ""
          font.pixelSize: Style.font.body
          font.bold: true
          font.italic: root.isDimmed
          elide: Text.ElideRight
        }

        PlainText {
          objectName: "vaultRowPath"
          Layout.fillWidth: true
          text: root.row ? Model.sanitizeText(root.row.displayPath) : ""
          font.pixelSize: Style.font.caption
          elide: Text.ElideMiddle
          opacity: 0.85
        }

        PlainText {
          objectName: "vaultRowState"
          Layout.fillWidth: true
          text: root.stateLabel
          font.pixelSize: Style.font.caption
          color: Commons.Color.popups.text
          font.bold: root.isOpen
          font.italic: root.isDimmed
          wrapMode: Text.WordWrap
          opacity: root.isOpen ? 1.0 : 0.85
        }
      }

      // Compact trailing controls so long/German labels never get squeezed.
      RowLayout {
        Layout.alignment: Qt.AlignVCenter
        spacing: Style.space(4)

        PanelActionButton {
          objectName: "rowFolderButton"
          visible: !!(root.row && root.row.canOpenFolder)
          iconText: "\u{F024B}"
          tooltipText: Model.neutralizeMarkup(root.strings.t("row.openFolder"))
          bordered: true
          enabled: !root.disabled
          onClicked: root.folderRequested()
        }

        Button {
          objectName: "rowOpenButton"
          visible: !!(root.row && root.row.canOpen)
          text: Model.neutralizeMarkup(root.strings.t("row.open"))
          bordered: true
          enabled: !root.disabled
          fontSize: Style.font.caption
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          onClicked: root.openRequested(root.row.readOnlyDefault === true)
        }

        Button {
          objectName: "rowCloseButton"
          visible: !!(root.row && root.row.canClose)
          text: Model.neutralizeMarkup(root.strings.t("row.close"))
          bordered: true
          enabled: !root.disabled
          fontSize: Style.font.caption
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          onClicked: root.closeRequested()
        }

        Button {
          objectName: "rowMoreButton"
          visible: !!(root.row && (root.row.canOpen || root.row.canRemove))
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

    // Secondary action strip: always shown for untracked open vaults ("Add to list"),
    // or toggled via "⋯" for "Open read-only" / "Remove from list".
    RowLayout {
      visible: !!(root.row && (root.row.canAdd || (root.menuOpen && (root.row.canOpen || root.row.canRemove))))
      Layout.fillWidth: true
      spacing: Style.space(6)

      Item { Layout.fillWidth: true }

      Button {
        objectName: "rowAddButton"
        visible: !!(root.row && root.row.canAdd)
        text: Model.neutralizeMarkup(root.strings.t("row.addToList"))
        bordered: true
        enabled: !root.disabled
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.addRequested()
      }

      Button {
        objectName: "rowOpenRoButton"
        visible: root.menuOpen && !!(root.row && root.row.canOpen)
        text: Model.neutralizeMarkup(root.strings.t("row.openReadOnly"))
        bordered: true
        enabled: !root.disabled
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.openRequested(true)
      }

      Button {
        objectName: "rowRemoveButton"
        visible: root.menuOpen && !!(root.row && root.row.canRemove)
        text: Model.neutralizeMarkup(root.strings.t("row.remove"))
        bordered: true
        enabled: !root.disabled
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.removeRequested()
      }
    }
  }
}
