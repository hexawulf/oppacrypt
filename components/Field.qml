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

  function _blocked(event) {
    return field.password && (event.matches(StandardKey.Copy) || event.matches(StandardKey.Cut)
      || event.matches(StandardKey.SelectAll))
  }
  Keys.onShortcutOverride: function(event) { if (field._blocked(event)) event.accepted = true }
  Keys.onPressed: function(event) { if (field._blocked(event)) event.accepted = true }
  // Any selection made another way (keyboard, context menu) is dropped at once.
  onSelectedTextChanged: if (field.password && field.selectedText !== "") field.deselect()
}
