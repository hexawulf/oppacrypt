pragma Singleton
import QtQuick

QtObject {
  property var envMap: ({ "HOME": "/home/alex", "XDG_CONFIG_HOME": "" })
  property var detachedCalls: []
  property var processHandler: null
  property var startedProcesses: []
  property var fileContents: ({})
  property var fileErrors: ({})
  property var fileLoads: []
  property var missingPrograms: []
  // Bounded reads (BoundedFileReader): paths in order, and an optional
  // handler(path, cap, proc) that answers instead of fileContents.
  property var boundedReads: []
  property var readHandler: null

  signal fileChangedNotification(string changedPath)

  function reset() {
    envMap = { "HOME": "/home/alex", "XDG_CONFIG_HOME": "" }
    detachedCalls = []
    processHandler = null
    startedProcesses = []
    fileContents = {}
    fileErrors = {}
    fileLoads = []
    missingPrograms = []
    boundedReads = []
    readHandler = null
  }

  function env(key) {
    if (envMap && envMap[key] !== undefined) return String(envMap[key])
    return ""
  }

  function execDetached(argv) {
    detachedCalls = detachedCalls.concat([argv.slice ? argv.slice(0) : argv])
  }

  function notifyFileChanged(path) {
    fileChangedNotification(String(path || ""))
  }
}
