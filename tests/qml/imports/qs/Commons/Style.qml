pragma Singleton
import QtQuick

QtObject {
  property real cornerRadius: 4
  property real normalBorderWidth: 1
  property real gapsOut: 8
  property var font: ({
    family: "monospace",
    caption: 10,
    body: 12,
    subtitle: 13,
    title: 15,
    icon: 14,
    display: 24
  })
  property var spacing: ({
    xs: 4,
    sm: 6,
    md: 10,
    lg: 14,
    popupPadding: 12,
    controlPaddingX: 10,
    controlPaddingY: 6,
    inputPaddingY: 6,
    popupRowHeight: 28
  })
  property var bar: ({
    sizeHorizontal: 28,
    iconSlot: 26,
    iconCanvas: 16,
    iconSize: 12,
    iconFont: 12
  })
  property var easeOut: [0.22, 1.0, 0.36, 1.0, 1.0, 1.0]

  function space(n) { return Math.round(n) }
  function spaceReal(n) { return n }
  function duration(ms) { return 0 }
  function hoverFillFor(fg, accent) { return Qt.rgba(fg.r, fg.g, fg.b, 0.12) }
  function focusFillFor(fg, accent) { return Qt.rgba(accent.r, accent.g, accent.b, 0.16) }
  function selectedFillFor(fg, accent) { return Qt.rgba(accent.r, accent.g, accent.b, 0.2) }
  function controlFill(focused, hot, fg, accent) {
    if (focused) return focusFillFor(fg, accent)
    if (hot) return hoverFillFor(fg, accent)
    return "transparent"
  }
}
