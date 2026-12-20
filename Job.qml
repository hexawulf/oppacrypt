import QtQuick
import Quickshell.Io

// Quickshell never emits exited for a program it could not start; it only
// takes running back. Without this, a missing program would wait forever.
//
// A file of its own, not an inline component: Omarchy loads the service and
// the bar widget at the same time, and the widget then fails with "Job is not
// a type". tests/e2e/real-shell.sh shows it.
Process {
  property bool _launched: false
  signal failedToStart()
  function launch() {
    _launched = true
    running = true
  }
  onStarted: _launched = false
  onRunningChanged: {
    if (running || !_launched) return
    _launched = false
    failedToStart()
  }
}
