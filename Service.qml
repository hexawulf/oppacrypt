import QtQuick
import Quickshell
import Quickshell.Io
import "lib/Model.js" as Model

// Shared Oppacrypt service (one instance per Omarchy shell).
// Owns all vault state, vaults.json persistence, and oppacrypt-cli processes.
// Zero timers and zero child processes run while panelOpen is false.
Item {
  id: root
  visible: false

  // Injected by Panel.qml from shell.json settings.
  // Never controls cliPath, policyPath, or _privLauncher.
  property var settings: ({})
  property bool panelOpen: false

  // Fixed system paths (D4: not user settings).
  readonly property string cliPath: Model.CLI_PATH
  readonly property string policyPath: Model.POLICY_PATH

  // Test-only harness overrides (never populated by settings or IPC).
  property string _cliBinaryOverride: ""
  property string _policyPathOverride: ""
  property string _privLauncher: "pkexec"
  property string _configPathOverride: ""
  property int _uidOverride: -1
  property bool _autoInit: false

  readonly property string _effectiveCli: _cliBinaryOverride !== "" ? _cliBinaryOverride : cliPath
  readonly property string _effectivePolicy: _policyPathOverride !== "" ? _policyPathOverride : policyPath
  readonly property string configPath: _configPathOverride !== ""
    ? _configPathOverride
    : Model.configPathForEnv(Quickshell.env("XDG_CONFIG_HOME"), Quickshell.env("HOME"))

  // Environment probe state.
  property bool probed: false
  property bool cliFound: false
  property string cliVersion: ""
  property bool policyFound: false
  readonly property var setupInfo: Model.setupState(cliFound, cliVersion, policyFound)
  readonly property bool needsSetup: probed && setupInfo.needed

  // Vault configuration & live status.
  property var configuredVaults: []
  property bool vaultsFileDamaged: false
  property string vaultsFileError: ""
  property var openVaults: []
  property var vaultStatuses: []
  property var rows: []
  property int currentUid: _uidOverride >= 0 ? _uidOverride : -1
  readonly property int openCount: openVaults.length

  // Privileged operation state (strictly one at a time).
  property bool busy: false
  property string activeOp: ""
  property string activeTarget: ""
  property bool awaitingPolkit: false
  property var lastResult: null
  property string statusError: ""
  property bool refreshing: false

  // Internal transient state. Never persisted, logged, or exposed via IPC.
  property string _secret: ""
  property bool _pendingAddAfterCreate: false
  property string _pendingCreatePath: ""
  property string _pendingCreateLabel: ""
  property var _closeQueue: []
  property var _closeBusyNames: []
  property bool _closeAllForLock: false
  property bool _sessionLocked: false
  property var _existsCallback: null

  signal operationFinished(string action, int exitCode, string kind, bool focusPassword)
  signal notificationRequested(string title, string body)
  signal vaultsChanged()

  function boolSetting(key, fallback) {
    if (!settings || settings[key] === undefined || settings[key] === null) return fallback
    return settings[key] === true
  }

  readonly property bool closeOnLock: boolSetting("closeOnLock", false)
  readonly property bool openFolderOnUnlock: boolSetting("openFolder", false)

  onPanelOpenChanged: {
    if (panelOpen) {
      probeAndRefresh()
    } else {
      clearTransientState()
    }
  }

  Component.onCompleted: {
    if (_autoInit) {
      probeAndRefresh()
    }
  }

  function clearTransientState() {
    _secret = ""
    _pendingAddAfterCreate = false
    _pendingCreatePath = ""
    _pendingCreateLabel = ""
  }

  function clearLastResult() {
    lastResult = null
  }

  function recomputeRows() {
    rows = Model.mergeRows(configuredVaults, { open: openVaults, vaults: vaultStatuses }, currentUid)
    vaultsChanged()
  }

  function probeAndRefresh() {
    loadVaultsConfig()
    if (currentUid < 0 && _uidOverride < 0 && !uidProc.running) {
      uidProc.command = ["id", "-u"]
      uidProc.running = true
    }
    probeEnvironment()
  }

  function probeEnvironment() {
    policyCheckView.path = ""
    policyCheckView.path = _effectivePolicy
    if (!versionProc.running) {
      versionProc.command = [_effectiveCli, "version"]
      versionProc.running = true
    }
  }

  function loadVaultsConfig() {
    if (configPath === "") {
      configuredVaults = []
      vaultsFileDamaged = false
      vaultsFileError = ""
      recomputeRows()
      return
    }
    vaultsFileView.path = ""
    vaultsFileView.path = configPath
  }

  function applyVaultsText(raw) {
    if (raw === "" || raw === undefined || raw === null) {
      configuredVaults = []
      vaultsFileDamaged = false
      vaultsFileError = ""
      recomputeRows()
      return
    }
    var parsed = Model.parseVaultsJson(String(raw))
    if (!parsed.ok) {
      configuredVaults = []
      vaultsFileDamaged = true
      vaultsFileError = parsed.error
      recomputeRows()
      return
    }
    configuredVaults = parsed.vaults
    vaultsFileDamaged = false
    vaultsFileError = ""
    recomputeRows()
  }

  function saveVaultsConfig(nextVaults) {
    if (vaultsFileDamaged) return false
    if (configPath === "") return false
    if (saveProc.running) return false

    var slash = configPath.lastIndexOf("/")
    var dir = slash > 0 ? configPath.slice(0, slash) : "/"
    var payload = Model.serializeVaultsJson(nextVaults)
    saveProc.payload = payload
    saveProc.nextVaults = nextVaults
    saveProc.command = [
      "sh", "-c",
      'umask 077 && mkdir -p "$1" && tmp="$1/.vaults.json.tmp.$$" && cat > "$tmp" && chmod 0600 "$tmp" && mv -f "$tmp" "$2"',
      "oppacrypt-save",
      dir,
      configPath
    ]
    saveProc.stdinEnabled = true
    saveProc.running = true
    return true
  }

  function refreshStatus() {
    if (!cliFound || setupInfo.needed) return
    if (statusProc.running) return
    var paths = []
    for (let i = 0; i < configuredVaults.length; i++) {
      paths.push(configuredVaults[i].path)
    }
    refreshing = true
    statusError = ""
    statusProc.command = Model.buildStatusArgv(paths, _effectiveCli)
    statusProc.running = true
  }

  function addVault(path, label, readOnly) {
    if (vaultsFileDamaged) return { ok: false, errorKey: "vaults.damaged" }
    var v = Model.validateAddForm(path, label, configuredVaults)
    if (!v.ok) return v
    var next = configuredVaults.concat([{ path: v.path, label: v.label, readOnly: readOnly === true }])
    if (!saveVaultsConfig(next)) {
      return { ok: false, errorKey: "result.other" }
    }
    configuredVaults = next
    recomputeRows()
    refreshStatus()
    return { ok: true, errorKey: "" }
  }

  // Removes the vault entry from vaults.json only; never deletes the vault file.
  function removeVault(path) {
    if (vaultsFileDamaged) return false
    var next = []
    var removed = false
    for (let i = 0; i < configuredVaults.length; i++) {
      if (configuredVaults[i].path === path) {
        removed = true
      } else {
        next.push(configuredVaults[i])
      }
    }
    if (!removed) return false
    if (!saveVaultsConfig(next)) return false
    configuredVaults = next
    recomputeRows()
    refreshStatus()
    return true
  }

  function rejectWhileBusy(action) {
    lastResult = {
      action: action,
      exitCode: -1,
      kind: "busy-op",
      neutral: false,
      focusPassword: false,
      messageKey: "result.busyOp",
      detail: ""
    }
    operationFinished(action, -1, "busy-op", false)
    return false
  }

  function openVault(path, name, password, readOnly) {
    if (busy || privProc.running) {
      _secret = ""
      return rejectWhileBusy("open")
    }
    var pw = String(password || "")
    var pwBytes = Model.utf8ByteLength(pw)
    if (pwBytes === 0 || pwBytes > Model.MAX_PASSWORD_BYTES) {
      _secret = ""
      return false
    }
    var argv
    try {
      argv = Model.buildOpenArgv(path, name, readOnly === true, _privLauncher, _effectiveCli)
    } catch (e) {
      _secret = ""
      return false
    }
    _secret = pw
    busy = true
    activeOp = "open"
    activeTarget = path
    awaitingPolkit = true
    lastResult = null
    privProc.command = argv
    privProc.stdinEnabled = true
    privProc.running = true
    return true
  }

  function closeVault(target) {
    if (busy || privProc.running) {
      return rejectWhileBusy("close")
    }
    var argv
    try {
      argv = Model.buildCloseArgv(target, _privLauncher, _effectiveCli)
    } catch (e) {
      return false
    }
    _secret = ""
    busy = true
    activeOp = "close"
    activeTarget = target
    awaitingPolkit = false
    lastResult = null
    privProc.command = argv
    privProc.stdinEnabled = false
    privProc.running = true
    return true
  }

  function closeAllOwnedVaults(forLock) {
    if (busy || privProc.running) {
      if (forLock) return false
      return rejectWhileBusy("close-all")
    }
    var targets = []
    for (let i = 0; i < openVaults.length; i++) {
      let ov = openVaults[i]
      let owned = currentUid < 0 ? (ov.uid !== null) : (ov.uid === currentUid)
      if (owned) targets.push(ov.name)
    }
    if (targets.length === 0) return true
    _closeQueue = targets.slice(1)
    _closeBusyNames = []
    _closeAllForLock = forLock === true
    return _startQueuedClose(targets[0])
  }

  function _startQueuedClose(target) {
    var argv
    try {
      argv = Model.buildCloseArgv(target, _privLauncher, _effectiveCli)
    } catch (e) {
      _finishCloseAll()
      return false
    }
    _secret = ""
    busy = true
    activeOp = "close-all"
    activeTarget = target
    awaitingPolkit = false
    lastResult = null
    privProc.command = argv
    privProc.stdinEnabled = false
    privProc.running = true
    return true
  }

  function _finishCloseAll() {
    var busyNames = _closeBusyNames.slice(0)
    var wasLock = _closeAllForLock
    _closeQueue = []
    _closeBusyNames = []
    _closeAllForLock = false
    busy = false
    activeOp = ""
    activeTarget = ""
    awaitingPolkit = false
    if (busyNames.length > 0) {
      let joined = Model.neutralizeMarkup(busyNames.join(", "))
      if (wasLock) {
        notificationRequested("Oppacrypt", "Could not close busy vault on lock: " + joined)
      }
      lastResult = {
        action: "close-all",
        exitCode: 4,
        kind: "busy",
        neutral: false,
        focusPassword: false,
        messageKey: "result.busy",
        detail: busyNames.join(", ")
      }
      operationFinished("close-all", 4, "busy", false)
    } else {
      lastResult = {
        action: "close-all",
        exitCode: 0,
        kind: "ok",
        neutral: true,
        focusPassword: false,
        messageKey: "",
        detail: ""
      }
      operationFinished("close-all", 0, "ok", false)
    }
    refreshStatus()
  }

  function createVault(path, sizeArg, fsType, password, addToList, label) {
    if (busy || privProc.running) {
      _secret = ""
      return rejectWhileBusy("create")
    }
    var pw = String(password || "")
    var pwBytes = Model.utf8ByteLength(pw)
    if (pwBytes === 0 || pwBytes > Model.MAX_PASSWORD_BYTES) {
      _secret = ""
      return false
    }
    var argv
    try {
      argv = Model.buildCreateArgv(path, sizeArg, fsType, _privLauncher, _effectiveCli)
    } catch (e) {
      _secret = ""
      return false
    }
    _secret = pw
    _pendingAddAfterCreate = addToList !== false
    _pendingCreatePath = path
    _pendingCreateLabel = Model.sanitizeText(label || "")
    busy = true
    activeOp = "create"
    activeTarget = path
    awaitingPolkit = true
    lastResult = null
    privProc.command = argv
    privProc.stdinEnabled = true
    privProc.running = true
    return true
  }

  function checkPathExists(path, callback) {
    if (!Model.isValidAbsolutePath(path)) {
      if (typeof callback === "function") callback(false)
      return
    }
    _existsCallback = callback
    if (existsProc.running) existsProc.running = false
    existsProc.command = ["test", "-e", path]
    existsProc.running = true
  }

  function openFolderFor(mountpoint) {
    if (!Model.isValidAbsolutePath(mountpoint)) return false
    var allowed = false
    for (let i = 0; i < openVaults.length; i++) {
      if (openVaults[i].mountpoint === mountpoint) {
        allowed = true
        break
      }
    }
    if (!allowed) return false
    Quickshell.execDetached(["xdg-open", mountpoint])
    return true
  }

  function handleSessionLockedChanged(locked) {
    var nowLocked = locked === true
    if (nowLocked === _sessionLocked) return
    _sessionLocked = nowLocked
    // Always wipe any in-flight password on lock; unlock does nothing.
    if (nowLocked) {
      clearTransientState()
      if (closeOnLock && openVaults.length > 0) {
        closeAllOwnedVaults(true)
      }
    }
  }

  function _openFolderForTarget(vaultPath) {
    for (let i = 0; i < openVaults.length; i++) {
      if (openVaults[i].vault === vaultPath && openVaults[i].mountpoint) {
        openFolderFor(openVaults[i].mountpoint)
        return
      }
    }
  }

  // Runs ONLY while panelOpen is true; 0 timers while idle/closed.
  Timer {
    id: panelRefreshTimer
    interval: 3000
    repeat: true
    running: root.panelOpen && root.probed && !root.needsSetup && !root.busy
    onTriggered: root.refreshStatus()
  }

  FileView {
    id: policyCheckView
    path: ""
    onLoaded: {
      root.policyFound = text().indexOf("dev.0xwulf.oppacrypt.open") !== -1
    }
    onLoadFailed: {
      root.policyFound = false
    }
  }

  FileView {
    id: vaultsFileView
    path: ""
    onLoaded: root.applyVaultsText(text())
    onLoadFailed: {
      // Missing vaults.json is normal on first run; treat as empty list.
      root.configuredVaults = []
      root.vaultsFileDamaged = false
      root.vaultsFileError = ""
      root.recomputeRows()
    }
  }

  Process {
    id: uidProc
    stdout: StdioCollector { id: uidOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        let n = parseInt(String(uidOut.text || "").trim(), 10)
        if (isFinite(n) && n >= 0) {
          root.currentUid = n
          root.recomputeRows()
        }
      }
    }
  }

  Process {
    id: versionProc
    stdout: StdioCollector { id: versionOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        let v = Model.parseVersionOutput(String(versionOut.text || ""))
        root.cliFound = v !== ""
        root.cliVersion = v
      } else {
        root.cliFound = false
        root.cliVersion = ""
      }
      root.probed = true
      if (!root.setupInfo.needed) {
        root.refreshStatus()
      }
    }
  }

  Process {
    id: statusProc
    stdout: StdioCollector { id: statusOut; waitForEnd: true }
    stderr: StdioCollector { id: statusErr; waitForEnd: true }
    onExited: function(exitCode) {
      root.refreshing = false
      if (exitCode !== 0) {
        root.statusError = Model.sanitizeText(String(statusErr.text || "")) || ("status exit " + exitCode)
        return
      }
      var parsed = Model.parseStatusJson(String(statusOut.text || ""))
      if (!parsed.ok) {
        root.statusError = parsed.error
        return
      }
      root.statusError = ""
      root.openVaults = parsed.data.open
      root.vaultStatuses = parsed.data.vaults
      root.recomputeRows()
      if (root._openFolderAfterStatus !== "") {
        let target = root._openFolderAfterStatus
        root._openFolderAfterStatus = ""
        root._openFolderForTarget(target)
      }
    }
  }
  property string _openFolderAfterStatus: ""

  Process {
    id: saveProc
    property string payload: ""
    property var nextVaults: []
    onStarted: {
      write(payload)
      payload = ""
      stdinEnabled = false
    }
    onExited: {
      payload = ""
    }
  }

  Process {
    id: existsProc
    onExited: function(exitCode) {
      var cb = root._existsCallback
      root._existsCallback = null
      if (typeof cb === "function") cb(exitCode === 0)
    }
  }

  // Privileged CLI execution (open, close, create).
  // Password travels exclusively over stdin and is cleared immediately on start and exit.
  Process {
    id: privProc
    stdout: StdioCollector { id: privOut; waitForEnd: true }
    stderr: StdioCollector { id: privErr; waitForEnd: true }
    onStarted: {
      if (root._secret !== "") {
        write(root._secret + "\n")
        root._secret = ""
      }
      stdinEnabled = false
    }
    onExited: function(exitCode) {
      root._secret = ""
      var op = root.activeOp
      var target = root.activeTarget
      var stderrText = String(privErr.text || "")

      if (op === "close-all") {
        if (exitCode === 4) {
          root._closeBusyNames = root._closeBusyNames.concat([target])
        }
        if (root._closeQueue.length > 0) {
          let nextTarget = root._closeQueue[0]
          root._closeQueue = root._closeQueue.slice(1)
          root._startQueuedClose(nextTarget)
          return
        }
        root._finishCloseAll()
        return
      }

      root.busy = false
      root.activeOp = ""
      root.activeTarget = ""
      root.awaitingPolkit = false

      var mapped = Model.mapExitCode(op, exitCode, stderrText)
      root.lastResult = {
        action: op,
        exitCode: exitCode,
        kind: mapped.kind,
        neutral: mapped.neutral,
        focusPassword: mapped.focusPassword,
        messageKey: mapped.messageKey,
        detail: mapped.detail
      }

      if (exitCode === 0 && op === "create" && root._pendingAddAfterCreate && root._pendingCreatePath !== "") {
        let newPath = root._pendingCreatePath
        let newLabel = root._pendingCreateLabel
        root._pendingAddAfterCreate = false
        root._pendingCreatePath = ""
        root._pendingCreateLabel = ""
        if (!root.vaultsFileDamaged) {
          root.addVault(newPath, newLabel, false)
        }
      } else {
        root._pendingAddAfterCreate = false
        root._pendingCreatePath = ""
        root._pendingCreateLabel = ""
      }

      if (exitCode === 0 && op === "open" && root.openFolderOnUnlock) {
        root._openFolderAfterStatus = target
      }

      root.operationFinished(op, exitCode, mapped.kind, mapped.focusPassword)
      root.refreshStatus()
    }
  }
}
