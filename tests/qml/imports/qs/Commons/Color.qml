pragma Singleton
import QtQuick

QtObject {
  property color background: "#121212"
  property color foreground: "#bebebe"
  property color accent: "#8a8a8d"
  property color urgent: "#D35F5F"
  property var popups: ({
    background: "#121212",
    text: "#bebebe",
    border: "#333333"
  })
  property var tooltip: ({
    background: "#1e1e1e",
    text: "#bebebe",
    border: "#333333"
  })
}
