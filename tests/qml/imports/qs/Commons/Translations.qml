import QtQuick

QtObject {
  id: tr
  property url directory: ""
  property var catalog: ({})

  function _load() {
    if (!directory) return
    var xhr = new XMLHttpRequest()
    var base = String(directory)
    if (base.charAt(base.length - 1) !== "/") base += "/"
    xhr.open("GET", base + "en.json", false)
    try {
      xhr.send()
      if (xhr.responseText) {
        catalog = JSON.parse(xhr.responseText)
      }
    } catch (e) {
      catalog = {}
    }
  }

  onDirectoryChanged: _load()
  Component.onCompleted: _load()

  function t(key) {
    var v = catalog[key]
    return typeof v === "string" ? v : String(key)
  }

  function tn(key, count) {
    var v = catalog[key]
    if (v && typeof v === "object") {
      return Number(count) === 1 ? (v.one || v.other || key) : (v.other || v.one || key)
    }
    return typeof v === "string" ? v : String(key)
  }
}
