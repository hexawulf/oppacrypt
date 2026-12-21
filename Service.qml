pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel
import "lib/Model.js" as Model

// Shared Oppacrypt service (one instance per Omarchy shell).
// Owns all vault state, vaults.json persistence, and oppacrypt-cli processes.
// Asks once at startup what is open, then only when /run/oppacrypt changes.
// Zero timers and zero child processes run while nothing happens.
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
  property string _privLauncher: Model.PKEXEC_BIN
  property string _configPathOverride: ""
  property int _uidOverride: -1
  property bool _autoInit: true
  property string _runDirOverride: ""
  property string _cmBinaryOverride: ""
  property int _statusTimeoutMsOverride: 0

  readonly property string _effectiveCli: _cliBinaryOverride !== "" ? _cliBinaryOverride : cliPath
  readonly property string _effectivePolicy: _policyPathOverride !== "" ? _policyPathOverride : policyPath
  readonly property int _effectiveStatusTimeoutMs: _statusTimeoutMsOverride > 0 ? _statusTimeoutMsOverride : Model.STATUS_TIMEOUT_MS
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

  // Cryptomator backend (reads settings, observes tray menu, reads mountinfo on demand).
  readonly property alias cryptomator: cmBackend
  readonly property bool cryptomatorPresent: cmBackend.present
  readonly property var cryptomatorRows: cmBackend.rows
  readonly property bool cryptomatorTrayUsable: cmBackend.trayUsable
  readonly property bool cryptomatorLabelsDamaged: cmBackend.labelsFileDamaged
  readonly property string cryptomatorLabelsError: cmBackend.labelsFileError
  readonly property bool hasCryptomatorLockableOpen: cmBackend.hasLockableOpen

  // Vault configuration & live status.
  property var configuredVaults: []
  property bool vaultsFileDamaged: false
  property string vaultsFileError: ""
  property bool _vaultsLoaded: false
  property var openVaults: []
  property var vaultStatuses: []
  property var rows: []
  property int currentUid: _uidOverride >= 0 ? _uidOverride : -1
  readonly property int openCount: openVaults.length + cmBackend.openCount

  // Privileged operation state (strictly one at a time).
  property bool busy: false
  property string activeOp: ""
  property string activeTarget: ""
  property bool awaitingPolkit: false
  property var lastResult: null
  property string statusError: ""
  property bool statusTimedOut: false
  property bool refreshing: false
  property bool _statusReported: false

  // Internal transient state. Never persisted, logged, or exposed via IPC.
  property string _secret: ""
  property bool _pendingAddAfterCreate: false
  property string _pendingCreatePath: ""
  property string _pendingCreateLabel: ""
  property var _closeQueue: []
  property var _closeFailures: []
  property bool _refreshAgain: false
  property bool _lockClosePending: false
  property string _lockNotice: ""
  property bool _lockCheckFailed: false
  property bool _lockCheckFailedNotice: false
  property bool _promptCancelled: false
  property bool _closeAllForLock: false
  property bool _sessionLocked: false
  property bool _lockOppacryptDone: true
  property bool _lockCmDone: true
  property var _lockOppacryptFailedNames: []
  property var _lockCmStillOpenNames: []
  property var _existsRun: null

  signal operationFinished(string action, int exitCode, string kind, bool focusPassword)
  // A vault could not be closed on lock, or nobody knows. There is one panel
  // per monitor, so each asks takeLockNotice() and takeLockCheckFailed(), and
  // only the first gets an answer.
  signal notificationRequested()
  // The panel content must forget every typed password now.
  signal wipeRequested()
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
      wipeRequested()
    }
  }

  Component.onCompleted: {
    if (_autoInit) {
      probeAndRefresh()
    }
  }

  function clearTransientState() {
    _secret = ""
    // A pending path check may hold a form's password in its callback.
    _dropExistsRun()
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
      uidProc.command = [Model.ID_BIN, "-u"]
      uidProc.launch()
    }
    probeEnvironment()
    cmBackend.refreshAll()
  }

  function probeEnvironment() {
    policyCheckView.path = ""
    policyCheckView.path = _effectivePolicy
    if (!versionProc.running) {
      versionProc.command = [_effectiveCli, "version"]
      versionProc.launch()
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
    // Probe the size first: a file over the limit is never read in full.
    vaultsProbe.probe(configPath, function(size) {
      if (size > Model.MAX_VAULTS_BYTES) {
        root._vaultsLoaded = true
        root.configuredVaults = []
        root.vaultsFileDamaged = true
        root.vaultsFileError = Model.ERR_VAULTS_TOO_BIG
        root.recomputeRows()
        return
      }
      vaultsFileView.path = ""
      vaultsFileView.path = configPath
    })
  }

  function applyVaultsText(raw) {
    _vaultsLoaded = true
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
    if (vaultsFileDamaged || !_vaultsLoaded) return false
    if (configPath === "") return false
    if (saveProc.running) return false

    var slash = configPath.lastIndexOf("/")
    var dir = slash > 0 ? configPath.slice(0, slash) : "/"
    var payload = Model.serializeVaultsJson(nextVaults)
    saveProc.payload = payload
    saveProc.command = [
      Model.SH_BIN, "-c",
      'umask 077 && /usr/bin/mkdir -p "$1" && tmp="$(/usr/bin/mktemp "$1/.vaults.json.tmp.XXXXXX")" && /usr/bin/cat > "$tmp" && /usr/bin/chmod 0600 "$tmp" && /usr/bin/mv -f "$tmp" "$2" || { if [ -n "$tmp" ]; then /usr/bin/rm -f "$tmp"; fi; exit 1; }',
      "oppacrypt-save",
      dir,
      configPath
    ]
    saveProc.stdinEnabled = true
    saveProc.launch()
    return true
  }

  function refreshStatus() {
    if (!cliFound || setupInfo.needed) return
    if (statusProc.running) {
      _refreshAgain = true
      return
    }
    var paths = []
    for (let i = 0; i < configuredVaults.length; i++) {
      paths.push(configuredVaults[i].path)
    }
    refreshing = true
    _statusReported = false
    statusProc.command = Model.buildStatusCmdArgv(paths, _effectiveCli, _effectiveStatusTimeoutMs)
    statusProc.launch()
  }

  // The status wrapper (timeout(1) + bash + head cap) is stopped from here:
  // report the timeout at once so close-on-lock goes on with the last known
  // state, then ask the wrapper to terminate its whole process group.
  // timeout(1) escalates to KILL after its grace period if TERM is ignored.
  function _onStatusTimeout() {
    if (_statusReported || !statusProc.running) return
    _statusReported = true
    _statusDone(Model.ERR_STATUS_TIMEOUT, true)
    if (statusProc.running) statusProc.signal(15)
  }

  function _statusDone(error, timedOut) {
    refreshing = false
    statusError = error
    statusTimedOut = timedOut === true && error !== ""
    _statusDeferredWork()
  }

  // Work that must happen when a status run ends, however it ended: finish
  // close-on-lock, then run a refresh that was requested while one was in
  // flight. Close-on-lock goes first: a refresh that is asked for again and
  // again (or one that hangs each time) must never hold it back.
  function _statusDeferredWork() {
    // Close on lock with fresh knowledge, or with the last one if status failed.
    if (_lockClosePending && !busy) {
      _lockClosePending = false
      _lockCheckFailed = statusError !== ""
      closeAllOwnedVaults(true)
    }
    if (_refreshAgain) {
      _refreshAgain = false
      refreshStatus()
    }
  }

  function addVault(path, label, readOnly) {
    if (vaultsFileDamaged) return { ok: false, errorKey: "vaults.damaged" }
    var v = Model.validateAddForm(path, label, configuredVaults)
    if (!v.ok) return v
    var next = configuredVaults.concat([{ path: v.path, label: v.label, readOnly: readOnly === true }])
    var before = configuredVaults
    configuredVaults = next
    if (!saveVaultsConfig(next)) {
      configuredVaults = before
      return { ok: false, errorKey: "vaults.saveFailed" }
    }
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
    var before = configuredVaults
    configuredVaults = next
    if (!saveVaultsConfig(next)) {
      configuredVaults = before
      return false
    }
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
    privProc.launch()
    return true
  }

  function closeVault(target) {
    // Nobody can use the panel behind the lock screen, so a close request
    // there comes over IPC. Refuse it: it would keep the service busy and hold
    // back close-on-lock.
    if (_sessionLocked) return false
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
    privProc.launch()
    return true
  }

  function closeAllOwnedVaults(forLock) {
    if (!forLock) {
      if (_sessionLocked) return false
      if (busy || privProc.running) {
        return rejectWhileBusy("close-all")
      }
      cmBackend.lockAllOpen(false)
    } else if (busy || privProc.running) {
      return false
    }
    var targets = []
    if (cliFound && !setupInfo.needed) {
      for (let i = 0; i < openVaults.length; i++) {
        let ov = openVaults[i]
        let owned = currentUid < 0 ? (ov.uid !== null) : (ov.uid === currentUid)
        if (owned) targets.push(ov.name)
      }
    }
    if (targets.length === 0) {
      if (forLock) {
        _lockOppacryptDone = true
        _maybeEmitLockNotice()
      }
      return true
    }
    _closeQueue = targets.slice(1)
    _closeFailures = []
    _closeAllForLock = forLock === true
    return _startQueuedClose(targets[0])
  }

  function _startQueuedClose(target) {
    var argv
    try {
      argv = Model.buildCloseArgv(target, _privLauncher, _effectiveCli)
    } catch (e) {
      _closeFailures = _closeFailures.concat([{ name: target, code: 1, detail: "" }])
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
    privProc.launch()
    return true
  }

  function _finishCloseAll() {
    var failures = _closeFailures
    var wasLock = _closeAllForLock
    _closeQueue = []
    _closeFailures = []
    _closeAllForLock = false
    busy = false
    activeOp = ""
    activeTarget = ""
    awaitingPolkit = false
    if (failures.length > 0) {
      // Busy is the harmless reason; show any other one first.
      let worst = failures[0]
      for (let i = 0; i < failures.length; i++) {
        if (failures[i].code !== 4) { worst = failures[i]; break }
      }
      let mapped = Model.mapExitCode("close", worst.code, worst.detail)
      lastResult = {
        action: "close-all",
        exitCode: worst.code,
        kind: mapped.kind,
        neutral: mapped.neutral,
        focusPassword: false,
        messageKey: mapped.messageKey,
        detail: mapped.detail
      }
      if (wasLock) {
        _lockOppacryptFailedNames = failures.map(function(f) { return f.name })
        _lockOppacryptDone = true
        _maybeEmitLockNotice()
      }
      operationFinished("close-all", worst.code, mapped.kind, false)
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
      if (wasLock) {
        _lockOppacryptFailedNames = []
        _lockOppacryptDone = true
        _maybeEmitLockNotice()
      }
      operationFinished("close-all", 0, "ok", false)
    }
    refreshStatus()
  }

  function _maybeEmitLockNotice() {
    if (!_lockOppacryptDone || !_lockCmDone) return
    var all = _lockOppacryptFailedNames.concat(_lockCmStillOpenNames)
    _lockOppacryptFailedNames = []
    _lockCmStillOpenNames = []
    _lockCheckFailedNotice = _lockCheckFailed
    _lockCheckFailed = false
    if (all.length > 0) _lockNotice = all.join(", ")
    if (all.length > 0 || _lockCheckFailedNotice) notificationRequested()
  }

  function _onCryptomatorLockCheckFinished(stillOpen) {
    if (!_sessionLocked) return
    _lockCmStillOpenNames = Array.isArray(stillOpen) ? stillOpen : []
    _lockCmDone = true
    _maybeEmitLockNotice()
  }

  function unlockCryptomator(vaultId) {
    return cmBackend.unlockVault(vaultId)
  }

  function lockCryptomator(vaultId) {
    return cmBackend.lockVault(vaultId)
  }

  function showCryptomatorInApp(vaultId) {
    return cmBackend.showInApp(vaultId)
  }

  function openCryptomatorFolder(vaultId) {
    return cmBackend.openFolder(vaultId)
  }

  function setCryptomatorLabel(vaultId, label) {
    return cmBackend.setLabel(vaultId, label)
  }

  function takeLockCheckFailed() {
    var failed = _lockCheckFailedNotice
    _lockCheckFailedNotice = false
    return failed
  }

  function takeLockNotice() {
    var names = _lockNotice
    _lockNotice = ""
    return names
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
    privProc.launch()
    return true
  }

  function checkPathExists(path, callback) {
    if (!Model.isValidAbsolutePath(path)) {
      if (typeof callback === "function") callback(false)
      return
    }
    _dropExistsRun()
    // A process object per check: a stopped check still reports its exit
    // later, and that report must not answer the next one.
    // The run makes itself current and starts once it is complete.
    existsComp.createObject(root, { callback: callback, command: [Model.TEST_BIN, "-e", path] })
  }

  function _dropExistsRun() {
    _disposeExistsRun(_existsRun)
  }

  // Its callback is never called, its process is stopped, and a late exit is
  // ignored. Destroyed on the next turn of the event loop: a run can end
  // while it is still being created.
  function _disposeExistsRun(run) {
    if (!run) return
    if (_existsRun === run) _existsRun = null
    run.callback = null
    run.done = true
    if (run.running) run.running = false
    Qt.callLater(function() { run.destroy() })
  }

  function _existsFinished(run, exitCode) {
    if (run.done) return
    var cb = run.callback
    _disposeExistsRun(run)
    if (typeof cb === "function") cb(exitCode === 0)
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
    Quickshell.execDetached([Model.XDG_OPEN_BIN, mountpoint])
    return true
  }

  function handleSessionLockedChanged(locked) {
    var nowLocked = locked === true
    if (nowLocked === _sessionLocked) return
    _sessionLocked = nowLocked
    // Always wipe every password on lock. Unlocking only cancels a close that
    // has not started, so it cannot hit a vault opened after the lock.
    if (nowLocked) {
      clearTransientState()
      wipeRequested()
      if (closeOnLock) {
        _lockOppacryptFailedNames = []
        _lockCmStillOpenNames = []
        let oppActive = cliFound && !setupInfo.needed
        _lockOppacryptDone = !oppActive
        // Without a working CLI nothing can be closed. Say so when a vault
        // may be open: the CLI is installed, or one was seen open earlier.
        if (!oppActive && (cliFound || openVaults.length > 0)) _lockCheckFailed = true
        let cmRes = cmBackend.lockAllOpen(true)
        _lockCmDone = !cmRes.waiting
        if (!oppActive) _maybeEmitLockNotice()
        if (oppActive) {
          // Ask first what is open. While an operation runs, its end asks again.
          _lockClosePending = true
          refreshStatus()
          // A password prompt waits as long as nobody answers, and the open
          // vaults would wait with it. Once pkexec runs the CLI as root, the
          // signal no longer reaches it and the operation ends by itself.
          if (busy && (activeOp === "open" || activeOp === "create")) {
            _promptCancelled = true
            privProc.signal(15)
          }
        }
      }
    } else {
      _lockClosePending = false
      cmBackend.cancelLockCheck()
      _lockOppacryptDone = true
      _lockCmDone = true
      _lockOppacryptFailedNames = []
      _lockCmStillOpenNames = []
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
    running: root.panelOpen && root.probed && !root.needsSetup && !root.busy && !root._sessionLocked
    onTriggered: root.refreshStatus()
  }

  CryptomatorBackend {
    id: cmBackend
    autoInit: false
    _binaryOverride: root._cmBinaryOverride
    _labelsPathOverride: root._configPathOverride !== ""
      ? (root._configPathOverride.slice(0, Math.max(0, root._configPathOverride.lastIndexOf("/"))) + "/cryptomator.json")
      : ""
    onRowsChanged: root.vaultsChanged()
    onStateChangedNotice: function(messageKey) {
      root.lastResult = {
        action: "cryptomator",
        exitCode: 1,
        kind: "stale",
        neutral: false,
        focusPassword: false,
        messageKey: messageKey,
        detail: ""
      }
    }
    onLockCheckFinished: function(stillOpen) {
      root._onCryptomatorLockCheckFinished(stillOpen)
    }
    onSaveFailed: {
      root.lastResult = {
        action: "save",
        exitCode: 1,
        kind: "error",
        neutral: false,
        focusPassword: false,
        messageKey: "cryptomator.labelsSaveFailed",
        detail: ""
      }
    }
  }

  // The CLI keeps one file per open vault in /run/oppacrypt. The directory
  // appears with the first open after a boot, and a missing one cannot be
  // watched, so /run is watched for it. No timer, no process.
  FolderListModel {
    id: runWatch
    folder: "file://" + (root._runDirOverride !== "" ? root._runDirOverride : "/run")
    nameFilters: ["oppacrypt"]
    showFiles: false
    onCountChanged: root._stateChanged()
  }

  Loader {
    active: root._autoInit && runWatch.count > 0
    sourceComponent: FolderListModel {
      folder: runWatch.folder + "/oppacrypt"
      nameFilters: ["*.json"]
      showDirs: false
      onCountChanged: root._stateChanged()
    }
  }

  function _stateChanged() {
    // An operation of our own refreshes when it ends.
    if (_autoInit && probed && !busy) refreshStatus()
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
    onLoadFailed: function(error) {
      // A missing vaults.json is normal on first run. Any other failure means
      // there is a list we cannot see, and saving would destroy it.
      var missing = error === FileViewError.FileNotFound
      root._vaultsLoaded = missing
      root.configuredVaults = []
      root.vaultsFileDamaged = !missing
      root.vaultsFileError = missing ? "" : "unreadable"
      root.recomputeRows()
    }
  }

  Job {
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

  Job {
    id: versionProc
    stdout: StdioCollector { id: versionOut; waitForEnd: true }
    onFailedToStart: {
      root.cliFound = false
      root.cliVersion = ""
      root.probed = true
    }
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

  Job {
    id: statusProc
    stdout: StdioCollector { id: statusOut; waitForEnd: true }
    stderr: StdioCollector { id: statusErr; waitForEnd: true }
    onFailedToStart: root._statusDone("oppacrypt-cli could not start")
    onExited: function(exitCode) {
      // A timeout was already reported for this run; only finish deferred work.
      if (root._statusReported) {
        root._statusReported = false
        root._statusDeferredWork()
        return
      }
      // The wrapper caps the read at MAX_STATUS_BYTES + 1; anything over the
      // limit means the output was truncated and must not be parsed.
      var outText = String(statusOut.text || "")
      if (Model.utf8ByteLength(outText) > Model.MAX_STATUS_BYTES) {
        root._statusDone(Model.ERR_STATUS_TOO_BIG)
        return
      }
      // timeout(1): 124 = deadline reached, 137 = KILL after the grace period.
      if (exitCode === 124 || exitCode === 137) {
        root._statusDone(Model.ERR_STATUS_TIMEOUT, true)
        return
      }
      if (exitCode !== 0) {
        root._statusDone(Model.sanitizeText(String(statusErr.text || "")).slice(0, 240) || ("status exit " + exitCode))
        return
      }
      var parsed = Model.parseStatusJson(outText)
      if (!parsed.ok) {
        root._statusDone(parsed.error)
        return
      }
      root.openVaults = parsed.data.open
      root.vaultStatuses = parsed.data.vaults
      root.recomputeRows()
      if (root._openFolderAfterStatus !== "") {
        let target = root._openFolderAfterStatus
        root._openFolderAfterStatus = ""
        root._openFolderForTarget(target)
      }
      root._statusDone("")
    }
  }
  property string _openFolderAfterStatus: ""

  // Runs only while a status process is in flight; never while idle.
  Timer {
    id: statusTimeoutTimer
    interval: root._effectiveStatusTimeoutMs
    repeat: false
    running: statusProc.running
    onTriggered: root._onStatusTimeout()
  }

  FileSizeProbe {
    id: vaultsProbe
  }

  Job {
    id: saveProc
    property string payload: ""
    function failed() {
      payload = ""
      root.lastResult = {
        action: "save",
        exitCode: 1,
        kind: "error",
        neutral: false,
        focusPassword: false,
        messageKey: "vaults.saveFailed",
        detail: ""
      }
      // Show what is really on disk again.
      root.loadVaultsConfig()
    }
    onFailedToStart: failed()
    onStarted: {
      write(payload)
      payload = ""
      stdinEnabled = false
    }
    onExited: function(exitCode) {
      payload = ""
      if (exitCode !== 0) failed()
    }
  }

  Component {
    id: existsComp
    Job {
      id: existsRun
      property var callback: null
      property bool done: false
      onFailedToStart: root._existsFinished(existsRun, 127)
      onExited: function(exitCode) { root._existsFinished(existsRun, exitCode) }
      Component.onCompleted: {
        root._existsRun = existsRun
        existsRun.launch()
      }
    }
  }

  // Privileged CLI execution (open, close, create).
  // Password travels exclusively over stdin and is cleared immediately on start and exit.
  Job {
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
    // Same meaning as pkexec's own 127: it could not run.
    onFailedToStart: ended(127, "")
    onExited: function(exitCode) { ended(exitCode, String(privErr.text || "")) }

    function ended(exitCode, stderrText) {
      root._secret = ""
      var op = root.activeOp
      var target = root.activeTarget

      if (op === "close-all") {
        if (exitCode !== 0) {
          root._closeFailures = root._closeFailures.concat([{ name: target, code: exitCode, detail: stderrText }])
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

      var cancelled = root._promptCancelled && exitCode !== 0
      root._promptCancelled = false
      var mapped = Model.mapExitCode(op, exitCode, stderrText)
      root.lastResult = cancelled ? null : {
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
