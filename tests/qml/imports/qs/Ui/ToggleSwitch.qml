import QtQuick

// Test stand-in for Omarchy's qs.Ui ToggleSwitch: same properties and signal,
// and a click emits toggled() unless busy.
Item {
  id: root
  property bool checked: false
  property bool busy: false
  property bool interactive: true
  property bool hasCursor: false
  property int trackHeight: 22
  property int trackWidth: Math.round(trackHeight * 1.9)

  signal toggled()
  signal hovered(bool isHovered)

  implicitWidth: trackWidth
  implicitHeight: trackHeight

  MouseArea {
    anchors.fill: parent
    enabled: root.interactive
    onClicked: if (!root.busy) root.toggled()
  }
}
