import QtQuick
import qs.Ui

// Omarchy darkens placeholders. On a light theme that makes them look like
// text somebody typed, so fade them towards the background instead.
//
// A password field never lets its text be selected or copied, also while it
// is revealed: a mouse selection would go to the primary selection (pasted
// by a middle click), and Ctrl+C or Ctrl+X to the clipboard and its history.
TextField {
  id: field
  placeholderTextColor: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.7)
  selectByMouse: !field.password

  // Copy (Ctrl+C, Ctrl+Insert, Copy key), Cut (Ctrl+X, Shift+Delete, Cut key)
  // and Select All (Ctrl+A).
  function _blocked(event) {
    if (!field.password) return false
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var k = event.key
    return (ctrl && (k === Qt.Key_C || k === Qt.Key_X || k === Qt.Key_A || k === Qt.Key_Insert))
      || (shift && k === Qt.Key_Delete)
      || k === Qt.Key_Copy || k === Qt.Key_Cut
  }
  Keys.onShortcutOverride: function(event) { if (field._blocked(event)) event.accepted = true }
  Keys.onPressed: function(event) { if (field._blocked(event)) event.accepted = true }
  // Any selection made another way (keyboard, context menu) is dropped at once.
  onSelectedTextChanged: if (field.password && field.selectedText !== "") field.deselect()
}
