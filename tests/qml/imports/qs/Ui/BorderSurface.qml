import QtQuick

Rectangle {
  property var borderSpec: null
  property real padding: 0
  property real leftPadding: padding
  property real rightPadding: padding
  property real topPadding: padding
  property real bottomPadding: padding
  border.width: borderSpec && borderSpec.width ? borderSpec.width : 0
  border.color: borderSpec && borderSpec.color ? borderSpec.color : "transparent"
}
