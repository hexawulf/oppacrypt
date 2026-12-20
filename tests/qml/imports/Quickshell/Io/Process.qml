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
  signal exited(int exitCode)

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

  function finish(exitCode, outText, errText) {
    if (stdout && stdout.hasOwnProperty("text")) stdout.text = String(outText || "")
    if (stderr && stderr.hasOwnProperty("text")) stderr.text = String(errText || "")
    _active = false
    running = false
    exited(exitCode)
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
