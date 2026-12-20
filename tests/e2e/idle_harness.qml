import QtQuick
import Quickshell

// Runs Service.qml in real Quickshell with the panel closed, as after a shell
// start. First it must settle and then do nothing for IDLE_MS. After that the
// script changes the run directory, and the service must notice by itself.
Scope {
  id: root

  readonly property int durationMs: parseInt(Quickshell.env("IDLE_MS") || "60000", 10)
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
    onOpenCountChanged: console.log("OPEN_COUNT " + openCount)
  }

  function sampleTimers() {
    let found = 0
    for (let i = 0; i < svc.resources.length; i++) {
      let r = svc.resources[i]
      if (!r || r.toString().indexOf("QQmlTimer") === -1) continue
      found++
      if (r.running === true) activeTimersObserved++
    }
    timersFound = found
  }

  // These timers belong to the harness, not to Service.qml.
  Timer {
    interval: 100
    repeat: true
    running: !root.measuring && !root.done
    onTriggered: {
      if (!svc.probed || svc.refreshing || svc.needsSetup) return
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
