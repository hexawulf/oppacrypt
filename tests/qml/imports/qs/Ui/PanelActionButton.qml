import QtQuick
import qs.Commons as Commons

BorderSurface {
  id: root
  property string iconText: ""
  property string iconSource: ""
  property string tooltipText: ""
  property color foreground: Commons.Color.foreground
  property color hoverColor: foreground
  property string fontFamily: Commons.Style.font.family
  property real fontSize: Commons.Style.font.icon
  property real size: 24
  property bool focusable: false
  property bool hasCursor: false
  property bool bordered: false
  property bool outlined: false

  signal clicked()
  signal hovered(bool isHovered)

  implicitWidth: size
  implicitHeight: size
  color: "transparent"

  Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.iconText
    color: root.foreground
    font.pixelSize: root.fontSize
  }

  MouseArea {
    anchors.fill: parent
    enabled: root.enabled
    onClicked: root.clicked()
  }
}
