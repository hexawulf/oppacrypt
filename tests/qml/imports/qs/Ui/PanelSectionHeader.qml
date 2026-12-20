import QtQuick
import qs.Commons as Commons

Text {
  textFormat: Text.PlainText
  color: Qt.darker(Commons.Color.foreground, 1.35)
  font.family: Commons.Style.font.family
  font.pixelSize: Commons.Style.font.caption
  font.bold: true
}
