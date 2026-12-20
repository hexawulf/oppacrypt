import QtQuick
import qs.Commons as Commons

Item {
  id: root
  property var bar: null
  property Component iconComponent: null
  property string text: ""
  property string labelText: ""
  property string tooltipText: ""
  property bool active: false
  property color foreground: Commons.Color.foreground
  property real iconSize: 12

  signal pressed(int button)

  implicitWidth: 26
  implicitHeight: 28

  Loader {
    anchors.centerIn: parent
    sourceComponent: root.iconComponent
  }

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    onClicked: function(mouse) { root.pressed(mouse.button) }
  }
}
