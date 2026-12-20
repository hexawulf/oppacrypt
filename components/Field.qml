import QtQuick
import qs.Ui

// Omarchy darkens placeholders. On a light theme that makes them look like
// text somebody typed, so fade them towards the background instead.
TextField {
  placeholderTextColor: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.7)
}
