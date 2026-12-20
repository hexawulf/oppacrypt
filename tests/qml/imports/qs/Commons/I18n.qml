pragma Singleton
import QtQuick

QtObject {
  property bool rightToLeft: false
  property string formatLocale: "en_US"
  function formatNumber(val, decimals) {
    var n = Number(val)
    if (!isFinite(n)) return "0"
    return decimals !== undefined ? n.toFixed(decimals) : String(n)
  }
}
