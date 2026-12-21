import QtQuick
import Quickshell

Item {
  id: proc
  visible: false

  property var command: []
  property bool running: false
  property bool stdinEnabled: false
  property var stdout: null
  property var stderr: null
  property string writtenStdin: ""
  property bool _active: false

  signal started()
  signal exited(int exitCode, int exitStatus)

  // Like kill(2): a test decides in onSignal whether the process ends.
  property var onSignal: null
  property var signals: []
  function signal(number) {
    if (!_active) return
    signals = signals.concat([number])
    if (typeof onSignal === "function") onSignal(number)
  }

  function write(data) {
    writtenStdin += String(data)
  }

  // crashed: ended by a signal (QProcess::CrashExit), exitStatus 1.
  function finish(exitCode, outText, errText, crashed) {
    if (stdout && stdout.hasOwnProperty("text")) stdout.text = String(outText || "")
    if (stderr && stderr.hasOwnProperty("text")) stderr.text = String(errText || "")
    _active = false
    running = false
    exited(exitCode, crashed === true ? 1 : 0)
  }

  onRunningChanged: {
    if (running && !_active) {
      if (Quickshell.missingPrograms.indexOf(command[0]) !== -1) {
        // Real Quickshell: neither started nor exited, running just goes back.
        running = false
        return
      }
      _active = true
      writtenStdin = ""
      var rec = {
        command: command ? command.slice(0) : [],
        stdin: "",
        proc: proc
      }
      Quickshell.startedProcesses = Quickshell.startedProcesses.concat([rec])
      started()
      rec.stdin = writtenStdin
      var readAt = rec.command.indexOf("oppacrypt-read")
      if (rec.command[0] === "/usr/bin/timeout" && readAt !== -1) {
        // The bounded read script, emulated from Quickshell.fileContents.
        var rpath = String(rec.command[readAt + 1])
        var rcap = parseInt(rec.command[readAt + 2], 10)
        Quickshell.boundedReads = Quickshell.boundedReads.concat([rpath])
        var rres = null
        if (typeof Quickshell.readHandler === "function") rres = Quickshell.readHandler(rpath, rcap, proc)
        if (!rres) {
          var fc = Quickshell.fileContents
          if (fc && fc[rpath] !== undefined && fc[rpath] !== null) {
            rres = { exitCode: 0, stdout: String(fc[rpath]).slice(0, rcap) }
          } else if (Quickshell.fileErrors[rpath] !== undefined) {
            rres = { exitCode: 11 }
          } else {
            rres = { exitCode: 10 }
          }
        }
        if (rres.async !== true) finish(rres.exitCode !== undefined ? rres.exitCode : 0, rres.stdout || "", "", rres.crashed === true)
        return
      }
      if (typeof Quickshell.processHandler === "function") {
        var res = Quickshell.processHandler(rec.command, rec.stdin, proc)
        if (res && res.async !== true) {
          finish(res.exitCode !== undefined ? res.exitCode : 0, res.stdout || "", res.stderr || "")
        }
      }
    } else if (!running) {
      _active = false
    }
  }
}
