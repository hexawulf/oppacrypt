import QtQuick
import Quickshell

Item {
  id: fv
  visible: false

  property string path: ""
  property bool watchChanges: false
  property bool preload: true
  property string _content: ""

  signal loaded()
  signal loadFailed(int error)
  signal fileChanged()

  function text() {
    return _content
  }

  function reload() {
    if (path === "") return
    // Test observation point: every real read of the file goes through here.
    Quickshell.fileLoads = Quickshell.fileLoads.concat([fv.path])
    if (Quickshell.fileContents && Quickshell.fileContents[path] !== undefined && Quickshell.fileContents[path] !== null) {
      _content = String(Quickshell.fileContents[path])
      loaded()
    } else {
      _content = ""
      loadFailed(Quickshell.fileErrors[path] !== undefined ? Quickshell.fileErrors[path] : FileViewError.FileNotFound)
    }
  }

  // Like the real FileView: with preload false, setting the path reads nothing.
  onPathChanged: if (preload) reload()

  Connections {
    target: Quickshell
    function onFileChangedNotification(changedPath) {
      if (fv.watchChanges && fv.path !== "" && changedPath === fv.path) {
        fv.fileChanged()
      }
    }
  }
}
