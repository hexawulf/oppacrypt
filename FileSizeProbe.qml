pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

// Size probe run before a FileView reads a file, so a file already known to
// exceed a limit is never read in full (W3.2). stat(1) runs with an argv
// array and an absolute path; the callback receives the size in bytes, or
// -1 when the size is unknown (missing file, unreadable, stat failed) — in
// that case the caller loads the FileView and lets its own error handling
// report what is wrong, exactly as before. One probe in flight per instance;
// a new probe replaces the pending callback. No timers: the process runs only
// while a probe is in flight.
Item {
  id: root
  visible: false

  property var _callback: null

  function probe(path, callback) {
    _callback = callback
    if (statProc.running) statProc.running = false
    statProc.command = ["/usr/bin/stat", "-c", "%s", path]
    statProc.launch()
  }

  function _finish(exitCode) {
    var cb = _callback
    _callback = null
    if (typeof cb !== "function") return
    var size = -1
    var n = NaN
    if (exitCode === 0) {
      n = parseInt(String(statOut.text || "").trim(), 10)
      if (isFinite(n) && n >= 0) size = n
    }
    cb(size)
  }

  Job {
    id: statProc
    stdout: StdioCollector { id: statOut; waitForEnd: true }
    onFailedToStart: root._finish(-1)
    onExited: function(exitCode) { root._finish(exitCode) }
  }
}
