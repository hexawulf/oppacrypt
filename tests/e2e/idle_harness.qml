import QtQuick
import Quickshell

// Measures idle resource usage of Service.qml while panelOpen is false for 60 s.
Scope {
  id: root

  readonly property int durationMs: parseInt(Quickshell.env("IDLE_MS") || "60000", 10)
  property int ticks: 0
  property int activeTimersObserved: 0
  property int procCountObserved: 0

  Service {
    id: svc
    panelOpen: false
    _autoInit: false
  }

  function countActiveTimers(obj) {
    let count = 0
    if (!obj || !obj.resources) return 0
    for (let i = 0; i < obj.resources.length; i++) {
      let r = obj.resources[i]
      if (r && r.toString().indexOf("QQuickTimer") !== -1 && r.running === true) {
        count++
      }
    }
    return count
  }

  // Note: this harness timer belongs to the test harness, NOT Service.qml.
  Timer {
    id: sampleTimer
    interval: 5000
    repeat: true
    running: true
    onTriggered: {
      root.ticks++
      let t = root.countActiveTimers(svc)
      if (t > root.activeTimersObserved) root.activeTimersObserved = t
      console.log("IDLE_SAMPLE tick=" + root.ticks + " serviceActiveTimers=" + t + " busy=" + svc.busy + " refreshing=" + svc.refreshing)
    }
  }

  Timer {
    id: doneTimer
    interval: root.durationMs
    running: true
    onTriggered: {
      let t = root.countActiveTimers(svc)
      if (t > root.activeTimersObserved) root.activeTimersObserved = t
      console.log("IDLE_SUMMARY durationMs=" + root.durationMs + " serviceActiveTimers=" + root.activeTimersObserved + " serviceBusy=" + svc.busy + " serviceRefreshing=" + svc.refreshing)
      Qt.exit(root.activeTimersObserved === 0 ? 0 : 1)
    }
  }
}
