import QtQuick
import Quickshell

Item {
  id: fv
  visible: false

  property string path: ""
  property string _content: ""

  signal loaded()
  signal loadFailed(int error)

  function text() {
    return _content
  }

  onPathChanged: {
    if (path === "") return
    if (Quickshell.fileContents && Quickshell.fileContents[path] !== undefined && Quickshell.fileContents[path] !== null) {
      _content = String(Quickshell.fileContents[path])
      loaded()
    } else {
      _content = ""
      loadFailed(Quickshell.fileErrors[path] !== undefined ? Quickshell.fileErrors[path] : FileViewError.FileNotFound)
    }
  }
}
