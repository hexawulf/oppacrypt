import QtQuick
import Quickshell

Item {
  id: fv
  visible: false

  property string path: ""
  property bool watchChanges: false
  property string _content: ""

  signal loaded()
  signal loadFailed(int error)
  signal fileChanged()

  function text() {
    return _content
  }

  function reload() {
    if (path === "") return
    if (Quickshell.fileContents && Quickshell.fileContents[path] !== undefined && Quickshell.fileContents[path] !== null) {
      _content = String(Quickshell.fileContents[path])
      loaded()
    } else {
      _content = ""
      loadFailed(Quickshell.fileErrors[path] !== undefined ? Quickshell.fileErrors[path] : FileViewError.FileNotFound)
    }
  }

  onPathChanged: reload()

  Connections {
    target: Quickshell
    function onFileChangedNotification(changedPath) {
      if (fv.watchChanges && fv.path !== "" && changedPath === fv.path) {
        fv.fileChanged()
      }
    }
  }
}
