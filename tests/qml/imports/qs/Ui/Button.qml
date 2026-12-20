import QtQuick
import qs.Commons as Commons

BorderSurface {
  id: btn
  property string text: ""
  property real iconSize: 16
  property string iconText: ""
  property string tooltipText: ""
  property bool selected: false
  property bool active: false
  property bool hasCursor: false
  property bool focusable: false
  property bool bordered: false
  property color foreground: Commons.Color.foreground
  property color background: "transparent"
  property color accent: Commons.Color.accent
  property string fontFamily: Commons.Style.font.family
  property real fontSize: Commons.Style.font.body
  property real horizontalPadding: 10
  property real verticalPadding: 6
  property bool leftAlign: false

  signal clicked()
  signal rightClicked()
  signal hovered(bool isHovered)

  implicitWidth: Math.max(40, label.implicitWidth + horizontalPadding * 2)
  implicitHeight: Math.max(26, label.implicitHeight + verticalPadding * 2)
  color: background
  activeFocusOnTab: focusable

  Keys.onReturnPressed: if (focusable && enabled) clicked()
  Keys.onEnterPressed: if (focusable && enabled) clicked()
  Keys.onSpacePressed: if (focusable && enabled) clicked()

  Text {
    id: label
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: (btn.iconText !== "" ? btn.iconText + " " : "") + btn.text
    color: btn.foreground
    font.family: btn.fontFamily
    font.pixelSize: btn.fontSize
  }

  MouseArea {
    anchors.fill: parent
    enabled: btn.enabled
    onClicked: btn.clicked()
  }
}
