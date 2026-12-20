import QtQuick
import QtQuick.Controls as Controls
import qs.Commons as Commons

Controls.TextField {
  id: root
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property bool password: false
  property bool revealed: false
  property bool hasCursor: false
  property real horizontalPadding: 8
  property real trailingPadding: 0
  property real verticalPadding: 6

  echoMode: password && !revealed ? TextInput.Password : TextInput.Normal
  color: foreground
  implicitHeight: 30
}
