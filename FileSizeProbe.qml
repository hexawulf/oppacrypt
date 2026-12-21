pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

// Size probe run before a FileView reads a file, so a file already known to
// exceed a limit is never read in full (W3.2). stat(1) runs with an argv
// array and an absolute path, and follows symlinks (-L): FileView reads the
// target, so the target's size is the one to check. The callback receives the size in bytes, or
// -1 when the size is unknown (missing file, unreadable, stat failed) — in
// that case the caller loads the FileView and lets its own error handling
// report what is wrong, exactly as before. One probe in flight per instance;
// a new probe replaces the pending one, whose callback is then never called.
// Each probe runs in a process object of its own: a stopped process still
// reports its exit later, and that report must not reach the next caller.
// No timers: a process exists only while a probe is in flight.
Item {
  id: root
  visible: false

  property var _current: null

  function probe(path, callback) {
    _drop(_current)
    // The run makes itself current and starts once it is complete.
    runComp.createObject(root, {
      callback: callback,
      command: ["/usr/bin/stat", "-L", "-c", "%s", path]
    })
  }

  // Forget a run: its callback is never called, its process is stopped, and
  // its late exit, if one comes, is ignored. It is destroyed on the next turn
  // of the event loop: a run can end while it is still being created.
  function _drop(run) {
    if (!run) return
    if (_current === run) _current = null
    run.callback = null
    run.done = true
    if (run.running) run.running = false
    Qt.callLater(function() { run.destroy() })
  }

  function _finish(run, exitCode, outText) {
    if (run.done) return
    var cb = run.callback
    _drop(run)
    if (typeof cb !== "function") return
    var size = -1
    var n = NaN
    if (exitCode === 0) {
      n = parseInt(String(outText || "").trim(), 10)
      if (isFinite(n) && n >= 0) size = n
    }
    cb(size)
  }

  Component {
    id: runComp
    Job {
      id: run
      property var callback: null
      property bool done: false
      stdout: StdioCollector { id: runOut; waitForEnd: true }
      onFailedToStart: root._finish(run, -1, "")
      onExited: function(exitCode) { root._finish(run, exitCode, String(runOut.text || "")) }
      Component.onCompleted: {
        root._current = run
        run.launch()
      }
    }
  }
}
