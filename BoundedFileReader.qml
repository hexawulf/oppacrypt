pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "lib/Model.js" as Model

// Bounded read of one user-writable file (vaults.json, cryptomator.json,
// Cryptomator's settings). The read itself is bounded, not a size check made
// before it: Model.buildBoundedReadArgv opens the file once, reads it only if
// that open descriptor is a regular file, reads at most maxBytes + 1 bytes
// from it, and runs under timeout(1). A file that grows, is replaced or turns
// into a FIFO or device after any check is still never read past the cap,
// and an unknown state is never a reason to read anyway.
//
// read(path, maxBytes, callback) calls callback({ status, text }) once:
// status "ok" (text has at most maxBytes + 1 bytes, so the caller's parser can
// tell the file is too big), "missing" or "unreadable". One read in flight
// per instance; a new read or cancel() drops the pending one, whose callback
// is then never called. Each read runs in a process object of its own, like
// FileSizeProbe, and a deadline also ends a read whose process cannot be
// reaped (uninterruptible sleep on a dead mount). No timer runs between reads.
Item {
  id: root
  visible: false

  property var _current: null
  // Tests shorten this; Model.READ_DEADLINE_MS is above the timeout(1) bound.
  property int deadlineMs: Model.READ_DEADLINE_MS

  function read(path, maxBytes, callback) {
    _drop(_current)
    _start(runComp.createObject(root, {
      callback: callback,
      command: Model.buildBoundedReadArgv(path, maxBytes)
    }))
  }

  function cancel() {
    _drop(_current)
  }

  // Started only once the object is complete, so a run that ends at once can
  // be destroyed at once.
  function _start(run) {
    _current = run
    run.launch()
  }

  function _drop(run) {
    if (!run) return
    if (_current === run) _current = null
    run.callback = null
    run.done = true
    run.deadline.stop()
    // TERM, which timeout(1) passes on to the reader; a KILL would end only
    // timeout(1) and leave the reader behind.
    if (run.running) run.running = false
    run.destroy()
  }

  function _finish(run, exitCode, crashed, outText) {
    if (run.done) return
    var cb = run.callback
    _drop(run)
    if (typeof cb !== "function") return
    var status = Model.boundedReadStatus(exitCode, crashed)
    cb({ status: status, text: status === "ok" ? String(outText || "") : "" })
  }

  Component {
    id: runComp
    Job {
      id: run
      property var callback: null
      property bool done: false
      property Timer deadline: Timer {
        interval: root.deadlineMs
        running: true
        onTriggered: root._finish(run, -1, true, "")
      }
      stdout: StdioCollector { id: runOut; waitForEnd: true }
      onFailedToStart: root._finish(run, -1, true, "")
      onExited: function(exitCode, exitStatus) {
        root._finish(run, exitCode, exitStatus === 1, String(runOut.text || ""))
      }
    }
  }
}
