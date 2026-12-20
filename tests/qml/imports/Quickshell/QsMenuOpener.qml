import QtQuick
import Quickshell.Services.SystemTray

// Test stub for Quickshell's QsMenuOpener.
// Mirrors real QsMenuOpener: exposes `menu` and `children.values`.
QtObject {
  id: opener

  property var menu: null
  readonly property QtObject children: QtObject {
    id: childrenModel
    property var values: []
  }

  function _sync() {
    if (opener.menu && opener.menu.children && opener.menu.children.length !== undefined) {
      var out = []
      for (var i = 0; i < opener.menu.children.length; i++) {
        out.push(opener.menu.children[i])
      }
      childrenModel.values = out
    } else {
      childrenModel.values = []
    }
  }

  onMenuChanged: _sync()
  Component.onCompleted: _sync()

  property Connections _trayConn: Connections {
    target: SystemTray
    function onMenuRevisionChangedSignal() {
      opener._sync()
    }
  }
}
