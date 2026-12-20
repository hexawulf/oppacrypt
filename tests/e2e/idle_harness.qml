import QtQuick
import Quickshell

// Runs Service.qml in real Quickshell with the panel closed, as after a shell
// start. First it must settle and then do nothing for IDLE_MS. After that the
// script changes the run directory, and the service must notice by itself.
Scope {
  id: root

  readonly property int durationMs: parseInt(Quickshell.env("IDLE_MS") || "60000", 10)
  readonly property bool positiveControl: Quickshell.env("IDLE_POSITIVE_CONTROL") === "1"
  property int timersFound: 0
  property int activeTimersObserved: 0
  property bool measuring: false
  property bool done: false

  Service {
    id: svc
    _uidOverride: 1000
    _cliBinaryOverride: Quickshell.env("IDLE_CLI")
    _policyPathOverride: Quickshell.env("IDLE_POLICY")
    _configPathOverride: Quickshell.env("IDLE_CONFIG")
    _runDirOverride: Quickshell.env("IDLE_RUN_DIR")
    _cmBinaryOverride: Quickshell.env("IDLE_CM_BIN")
    onOpenCountChanged: console.log("OPEN_COUNT " + openCount)
  }

  function _walkTimers(obj, out) {
    if (!obj) return
    if (obj.resources && obj.resources.length !== undefined) {
      for (let i = 0; i < obj.resources.length; i++) {
        let r = obj.resources[i]
        if (!r) continue
        if (r.toString().indexOf("QQmlTimer") !== -1) {
          out.found += 1
          out.list.push(r)
          if (r.running === true) out.active += 1
        }
        _walkTimers(r, out)
      }
    }
    if (obj.children && obj.children.length !== undefined) {
      for (let j = 0; j < obj.children.length; j++) {
        _walkTimers(obj.children[j], out)
      }
    }
  }

  function sampleTimers() {
    let out = { found: 0, active: 0, list: [] }
    _walkTimers(svc, out)
    timersFound = out.found
    activeTimersObserved += out.active
    return out.list
  }

  // These timers belong to the harness, not to Service.qml.
  Timer {
    interval: 100
    repeat: true
    running: !root.measuring && !root.done
    onTriggered: {
      if (!svc.probed || svc.refreshing || svc.needsSetup) return
      if (root.positiveControl) {
        let list = root.sampleTimers()
        if (list.length > 0) list[list.length - 1].running = true
      }
      root.measuring = true
      console.log("IDLE_BEGIN")
    }
  }
  Timer {
    interval: 250
    repeat: true
    running: root.measuring
    onTriggered: root.sampleTimers()
  }
  Timer {
    interval: root.durationMs
    running: root.measuring
    onTriggered: {
      root.measuring = false
      root.done = true
      console.log("IDLE_SUMMARY durationMs=" + root.durationMs + " serviceTimers=" + root.timersFound + " serviceActiveTimers=" + root.activeTimersObserved)
    }
  }
}
