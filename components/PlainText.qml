import QtQuick
import qs.Commons
import qs.Commons as Commons

// Safe plain-text element used for all plugin display text so untrusted
// strings (paths, labels, stderr) are never parsed as rich text / HTML.
Text {
  textFormat: Text.PlainText
  color: Commons.Color.popups.text
  font.family: Style.font.family
  font.pixelSize: Style.font.body
}
