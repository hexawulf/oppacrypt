pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import "lib/Cryptomator.js" as Cryptomator

// External-I/O backend for Cryptomator desktop vaults.
// Reads ~/.config/Cryptomator/settings.json (or ~/.Cryptomator/settings.json),
// observes the StatusNotifierItem tray menu via QsMenuOpener (zero polling),
// reads /proc/self/mountinfo on demand, manages custom labels in cryptomator.json,
// and launches /usr/bin/cryptomator or xdg-open directly without a shell.
Item {
  id: root
  visible: false

  property bool autoInit: true

  // Test-only harness overrides (never populated by settings or IPC).
  property string _binaryOverride: ""
  property string _settingsPathOverride: ""
  property string _fallbackSettingsPathOverride: ""
  property string _mountInfoPathOverride: ""
  property string _homeOverride: ""
  property string _labelsPathOverride: ""
  property var _launcherOverride: null
  property int _lockCheckDelayMs: 5000

  readonly property string _effectiveBinary: _binaryOverride !== "" ? _binaryOverride : Cryptomator.APP_BINARY
  readonly property string _effectiveHome: _homeOverride !== "" ? _homeOverride : Quickshell.env("HOME")
  readonly property string _effectivePrimarySettings: {
    if (_settingsPathOverride !== "") return _settingsPathOverride
    var paths = Cryptomator.settingsPathsForHome(_effectiveHome)
    return paths.length > 0 ? paths[0] : ""
  }
  readonly property string _effectiveFallbackSettings: {
    if (_fallbackSettingsPathOverride !== "") return _fallbackSettingsPathOverride
    var paths = Cryptomator.settingsPathsForHome(_effectiveHome)
    return paths.length > 1 ? paths[1] : ""
  }
  readonly property string _effectiveMountInfoPath: _mountInfoPathOverride !== ""
    ? _mountInfoPathOverride
    : "/proc/self/mountinfo"
  readonly property string _effectiveLabelsPath: _labelsPathOverride !== ""
    ? _labelsPathOverride
    : Cryptomator.labelsPathForEnv(Quickshell.env("XDG_CONFIG_HOME"), _effectiveHome)

  // Public state.
  property bool binaryFound: false
  property var settingsVaults: []
  property string settingsReason: ""
  readonly property bool present: binaryFound && settingsVaults.length > 0

  property var mounts: []
  property var labelsMap: ({})
  property bool labelsFileDamaged: false
  property string labelsFileError: ""
  property bool _labelsLoaded: false

  property var menuEntries: []
  property var rows: []
  property bool lockCheckPending: false
  // Vaults that were open when the screen locked. Only "locked" ends that.
  property var _lockWatch: ({})

  property string _lastMenuSig: ""
  property var _mountCallbacks: []
  property bool _inited: false

  // Find all tray items advertising org.cryptomator.Cryptomator.
  // Two or more items with that id means the tray is ambiguous / unusable.
  readonly property var _matchingTrayItems: {
    let out = []
    let vals = SystemTray.items && SystemTray.items.values ? SystemTray.items.values : []
    for (let i = 0; i < vals.length; i++) {
      let it = vals[i]
      if (it && it.id === Cryptomator.TRAY_ITEM_ID) out.push(it)
    }
    return out
  }
  readonly property int trayItemCount: _matchingTrayItems.length
  readonly property var activeTrayItem: binaryFound && trayItemCount === 1 ? _matchingTrayItems[0] : null
  readonly property bool trayUsable: trayItemCount === 1 && menuEntries.length > 0

  readonly property int openCount: {
    if (!present) return 0
    // Vaults with the same name can share one folder: one mount, one open vault.
    let seen = {}
    for (let i = 0; i < rows.length; i++) {
      if (rows[i] && rows[i].isOpen) seen[rows[i].mountpoint || rows[i].id] = true
    }
    return Object.keys(seen).length
  }
  readonly property bool hasLockableOpen: {
    if (!present) return false
    for (let i = 0; i < rows.length; i++) {
      if (rows[i] && rows[i].canClose) return true
    }
    return false
  }

  signal stateChangedNotice(string messageKey)
  signal lockCheckFinished(var stillOpenNames)
  signal saveFailed()

  Component.onCompleted: {
    _inited = true
    if (autoInit) {
      refreshAll()
    }
  }

  onActiveTrayItemChanged: {
    if (_inited) {
      _onMenuStructureChanged(true)
    }
  }

  onBinaryFoundChanged: recomputeRows()
  onPresentChanged: recomputeRows()

  function _launchDetached(argv) {
    let fn = root._launcherOverride
    if (typeof fn === "function") {
      fn(argv.slice(0))
      return
    }
    Quickshell.execDetached(argv)
  }

  function _findVaultById(vaultId) {
    if (typeof vaultId !== "string" || vaultId === "") return null
    for (let i = 0; i < settingsVaults.length; i++) {
      if (settingsVaults[i] && settingsVaults[i].id === vaultId) return settingsVaults[i]
    }
    return null
  }

  function _findRowById(vaultId) {
    for (let i = 0; i < rows.length; i++) {
      if (rows[i] && rows[i].id === vaultId) return rows[i]
    }
    return null
  }

  function _snapshotLiveMenu() {
    let entries = []
    let objects = []
    if (!activeTrayItem || !activeTrayItem.menu) {
      return { entries: entries, objects: objects }
    }
    for (let i = 0; i < subInst.count; i++) {
      let watcher = subInst.objectAt(i)
      let entry = Cryptomator.describeMenuEntry(watcher)
      if (!entry) continue
      entries.push(entry)
      objects.push(watcher)
    }
    return { entries: entries, objects: objects }
  }

  function _menuSignature(entries, itemCount) {
    let parts = [String(itemCount)]
    for (let i = 0; i < entries.length; i++) {
      let e = entries[i]
      parts.push((e.isSeparator ? "<sep>" : e.text) + "[" + e.children.length + ":" + e.children.join("|") + "]")
    }
    return parts.join(";")
  }

  function _onMenuStructureChanged(forceMounts) {
    var snap = _snapshotLiveMenu()
    menuEntries = snap.entries
    recomputeRows()
    var sig = _menuSignature(snap.entries, trayItemCount)
    var changed = sig !== _lastMenuSig
    _lastMenuSig = sig
    if ((changed || forceMounts === true) && (autoInit || settingsVaults.length > 0)) {
      refreshMounts(null)
    }
  }

  function recomputeRows() {
    if (!binaryFound || !Array.isArray(settingsVaults) || settingsVaults.length === 0) {
      rows = []
      return
    }
    rows = Cryptomator.mergeRows(
      settingsVaults,
      labelsMap,
      menuEntries,
      trayUsable,
      mounts,
      _effectiveHome
    )
  }

  function probeBinary() {
    if (_effectiveBinary === "") {
      binaryFound = false
      return
    }
    if (binCheckProc.running) return
    binCheckProc.command = [Cryptomator.TEST_BIN, "-x", _effectiveBinary]
    binCheckProc.launch()
  }

  function loadSettings() {
    if (_effectivePrimarySettings === "") {
      settingsVaults = []
      settingsReason = ""
      recomputeRows()
      return
    }
    // Probe the size first: a file over the limit is never read in full.
    primarySettingsProbe.probe(_effectivePrimarySettings, function(size) {
      if (size > Cryptomator.MAX_SETTINGS_BYTES) {
        root._settingsTooBig()
        return
      }
      fallbackSettingsView.path = ""
      primarySettingsView.path = ""
      primarySettingsView.path = root._effectivePrimarySettings
    })
  }

  function _settingsTooBig() {
    settingsVaults = []
    settingsReason = Cryptomator.ERR_SETTINGS_TOO_BIG
    recomputeRows()
  }

  // Watched reload, size-probed like the initial load.
  function _reloadWatchedSettings(view, probe) {
    var path = view.path
    if (path === "") return
    probe.probe(path, function(size) {
      if (size > Cryptomator.MAX_SETTINGS_BYTES) {
        root._settingsTooBig()
        return
      }
      view.reload()
    })
  }

  function _applySettingsText(raw) {
    var parsed = Cryptomator.parseSettingsJson(String(raw === undefined || raw === null ? "" : raw))
    if (!parsed.ok) {
      settingsVaults = []
      settingsReason = parsed.reason
      recomputeRows()
      return
    }
    settingsVaults = parsed.vaults
    settingsReason = ""
    recomputeRows()
    if (settingsVaults.length > 0 && mounts.length === 0) {
      refreshMounts(null)
    }
  }

  function loadLabels() {
    if (_effectiveLabelsPath === "") {
      _labelsLoaded = true
      labelsMap = {}
      labelsFileDamaged = false
      labelsFileError = ""
      recomputeRows()
      return
    }
    labelsProbe.probe(_effectiveLabelsPath, function(size) {
      if (size > Cryptomator.MAX_LABELS_BYTES) {
        root._labelsLoaded = true
        root.labelsMap = {}
        root.labelsFileDamaged = true
        root.labelsFileError = Cryptomator.ERR_LABELS_TOO_BIG
        root.recomputeRows()
        return
      }
      labelsFileView.path = ""
      labelsFileView.path = root._effectiveLabelsPath
    })
  }

  function _applyLabelsText(raw) {
    _labelsLoaded = true
    if (raw === "" || raw === undefined || raw === null) {
      labelsMap = {}
      labelsFileDamaged = false
      labelsFileError = ""
      recomputeRows()
      return
    }
    var parsed = Cryptomator.parseLabelsJson(String(raw))
    if (!parsed.ok) {
      labelsMap = {}
      labelsFileDamaged = true
      labelsFileError = parsed.error
      recomputeRows()
      return
    }
    labelsMap = parsed.labels
    labelsFileDamaged = false
    labelsFileError = ""
    recomputeRows()
  }

  function refreshMounts(callback) {
    if (typeof callback === "function") {
      _mountCallbacks = _mountCallbacks.concat([callback])
    }
    if (_effectiveMountInfoPath === "") {
      mounts = []
      recomputeRows()
      _flushMountCallbacks()
      return
    }
    mountInfoView.path = ""
    mountInfoView.path = _effectiveMountInfoPath
  }

  function _flushMountCallbacks() {
    let cbs = _mountCallbacks
    _mountCallbacks = []
    for (let i = 0; i < cbs.length; i++) {
      if (typeof cbs[i] === "function") cbs[i](mounts)
    }
  }

  function refreshAll() {
    probeBinary()
  }

  function _onBinaryProbed(found) {
    binaryFound = found
    if (found) {
      loadSettings()
      loadLabels()
      refreshMounts(null)
    } else {
      settingsVaults = []
      settingsReason = ""
      mounts = []
      recomputeRows()
    }
  }

  // Unlock a locked Cryptomator vault: click the single submenu entry when the
  // tray is usable, otherwise start ["/usr/bin/cryptomator", path] detached.
  function unlockVault(vaultId) {
    var vault = _findVaultById(vaultId)
    if (!vault || !present) return { ok: false, action: "", messageKey: "" }
    var row = _findRowById(vaultId)
    if (!row || row.state !== "locked") {
      stateChangedNotice("cryptomator.stateChanged")
      return { ok: false, action: "stale", messageKey: "cryptomator.stateChanged" }
    }
    if (trayUsable) {
      let snap = _snapshotLiveMenu()
      menuEntries = snap.entries
      let act = Cryptomator.findMenuAction(snap.entries, vault.menuName, "unlock", row.duplicateName)
      if (!act.ok || act.entryIndex < 0 || act.entryIndex >= snap.objects.length) {
        recomputeRows()
        stateChangedNotice("cryptomator.stateChanged")
        return { ok: false, action: "stale", messageKey: "cryptomator.stateChanged" }
      }
      let targetObj = snap.objects[act.entryIndex]
      let kids = (targetObj && targetObj.sub && targetObj.sub.children && targetObj.sub.children.values)
        ? targetObj.sub.children.values : []
      if (kids.length !== 1 || act.childIndex !== 0 || !kids[0]) {
        recomputeRows()
        stateChangedNotice("cryptomator.stateChanged")
        return { ok: false, action: "stale", messageKey: "cryptomator.stateChanged" }
      }
      kids[0].triggered()
      return { ok: true, action: "tray-unlock", messageKey: "" }
    }
    if (!binaryFound) {
      return { ok: false, action: "missing-binary", messageKey: "cryptomator.binaryMissing" }
    }
    _launchDetached([_effectiveBinary, vault.path])
    return { ok: true, action: "launch", messageKey: "" }
  }

  // Lock an unlocked Cryptomator vault: re-lookup the menu entry right now,
  // confirm it has exactly 2 children (Lock, Reveal), and click index 0 only.
  function lockVault(vaultId) {
    var vault = _findVaultById(vaultId)
    if (!vault || !present) return { ok: false, messageKey: "" }
    if (!trayUsable) {
      recomputeRows()
      stateChangedNotice("cryptomator.stateChanged")
      return { ok: false, messageKey: "cryptomator.stateChanged" }
    }
    var row = _findRowById(vaultId)
    var dup = row ? row.duplicateName : false
    var snap = _snapshotLiveMenu()
    menuEntries = snap.entries
    var act = Cryptomator.findMenuAction(snap.entries, vault.menuName, "lock", dup)
    if (!act.ok || act.entryIndex < 0 || act.entryIndex >= snap.objects.length) {
      recomputeRows()
      stateChangedNotice("cryptomator.stateChanged")
      return { ok: false, messageKey: "cryptomator.stateChanged" }
    }
    var targetObj = snap.objects[act.entryIndex]
    var kids = (targetObj && targetObj.sub && targetObj.sub.children && targetObj.sub.children.values)
      ? targetObj.sub.children.values : []
    if (kids.length !== 2 || act.childIndex !== 0 || !kids[0]) {
      recomputeRows()
      stateChangedNotice("cryptomator.stateChanged")
      return { ok: false, messageKey: "cryptomator.stateChanged" }
    }
    kids[0].triggered()
    return { ok: true, messageKey: "" }
  }

  // Show vault in Cryptomator for attention, unknown, or open-nolock states.
  function showInApp(vaultId) {
    var vault = _findVaultById(vaultId)
    if (!vault || !present || !binaryFound) {
      return { ok: false, messageKey: "cryptomator.binaryMissing" }
    }
    _launchDetached([_effectiveBinary, vault.path])
    return { ok: true, messageKey: "" }
  }

  // W1: launch Cryptomator with a vault path picked through the system
  // picker (Open vault…). argv only, detached, through the existing
  // launcher hook. The plugin never claims success: Cryptomator decides
  // what the path means (an unknown vault is added, a known one is
  // unlocked or revealed).
  function openVaultPath(path) {
    if (!binaryFound) return { ok: false, messageKey: "cryptomator.binaryMissing" }
    _launchDetached([_effectiveBinary, String(path)])
    return { ok: true, messageKey: "" }
  }

  // W1: launch Cryptomator with no argument (New vault…); its main window
  // is where vaults are created.
  function openNewVault() {
    if (!binaryFound) return { ok: false, messageKey: "cryptomator.binaryMissing" }
    _launchDetached([_effectiveBinary])
    return { ok: true, messageKey: "" }
  }

  // Re-read mountinfo before opening the folder; launch xdg-open only if the
  // vault's own expected mountpoint is currently mounted as fuse.fuse-nio-adapter.
  function openFolder(vaultId) {
    var vault = _findVaultById(vaultId)
    if (!vault || !present) return false
    var expected = Cryptomator.expectedMountPoint(vault, _effectiveHome)
    if (expected === "") return false
    refreshMounts(function(currentMounts) {
      var freshVault = _findVaultById(vaultId)
      if (!freshVault) return
      var mp = Cryptomator.expectedMountPoint(freshVault, _effectiveHome)
      if (mp === "" || !Array.isArray(currentMounts)) return
      if (currentMounts.indexOf(mp) !== -1) {
        _launchDetached([Cryptomator.XDG_OPEN_BIN, mp])
      }
    })
    return true
  }

  // Lock every Cryptomator vault currently in state "open".
  // When forLock is true, schedules a single-shot 5 s verification timer if any
  // Cryptomator vault is open.
  function lockAllOpen(forLock) {
    var attempted = 0
    var hadOpen = false
    if (!present) {
      return { attempted: 0, waiting: false }
    }
    let currentRows = rows.slice(0)
    let watch = {}
    for (let i = 0; i < currentRows.length; i++) {
      let r = currentRows[i]
      if (!r || !r.isOpen) continue
      hadOpen = true
      watch[r.id] = true
      if (r.state === "open") {
        let res = lockVault(r.id)
        if (res.ok) attempted += 1
      }
    }
    // Without a usable tray the rows come from the last mountinfo read, which
    // can be old: a vault unlocked in Cryptomator's own window since then is
    // not in it. The post-lock check re-reads mountinfo, so run it anyway.
    if (forLock === true && (hadOpen || !trayUsable)) {
      _lockWatch = watch
      lockCheckPending = true
      lockCheckTimer.restart()
      return { attempted: attempted, waiting: true }
    }
    return { attempted: attempted, waiting: false }
  }

  function cancelLockCheck() {
    if (lockCheckTimer.running) lockCheckTimer.stop()
    lockCheckPending = false
  }

  function _runPostLockCheck() {
    lockCheckPending = false
    refreshMounts(function() {
      var snap = _snapshotLiveMenu()
      menuEntries = snap.entries
      recomputeRows()
      let stillOpen = []
      for (let i = 0; i < rows.length; i++) {
        let r = rows[i]
        if (r && (r.isOpen || (_lockWatch[r.id] === true && r.state !== "locked"))) {
          stillOpen.push(r.label)
        }
      }
      lockCheckFinished(stillOpen)
    })
  }

  // Save a custom label for a Cryptomator vault into cryptomator.json (mode 0600).
  // Never overwrites a damaged/unreadable file. Empty label removes the override.
  function setLabel(vaultId, rawLabel) {
    if (labelsFileDamaged || !_labelsLoaded) {
      return { ok: false, errorKey: "cryptomator.labelsDamaged" }
    }
    var vault = _findVaultById(vaultId)
    if (!vault) {
      return { ok: false, errorKey: "cryptomator.labelsSaveFailed" }
    }
    // The unchanged original name is no label, or a later rename would not show.
    var row = _findRowById(vaultId)
    if (row && Cryptomator.sanitizeText(rawLabel) === row.defaultLabel) rawLabel = ""
    var v = Cryptomator.validateLabelInput(rawLabel)
    if (!v.ok) {
      return { ok: false, errorKey: v.errorKey }
    }
    if (_effectiveLabelsPath === "" || saveLabelsProc.running) {
      return { ok: false, errorKey: "cryptomator.labelsSaveFailed" }
    }
    let next = {}
    let keys = Object.keys(labelsMap || {})
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = labelsMap[keys[i]]
    }
    if (v.label === "") {
      delete next[vaultId]
    } else {
      next[vaultId] = v.label
    }
    var slash = _effectiveLabelsPath.lastIndexOf("/")
    var dir = slash > 0 ? _effectiveLabelsPath.slice(0, slash) : "/"
    var payload = Cryptomator.serializeLabelsJson(next)
    labelsMap = next
    recomputeRows()

    // The payload travels on stdin, never as an argv element (argv is visible
    // in the process list). mktemp gives an unpredictable name in the target
    // folder; the temp file is removed again if any step fails.
    saveLabelsProc.command = [
      Cryptomator.SH_BIN, "-c",
      'umask 077 && /usr/bin/mkdir -p "$1" && tmp="$(/usr/bin/mktemp "$1/.cryptomator.json.tmp.XXXXXX")" && /usr/bin/cat > "$tmp" && /usr/bin/chmod 0600 "$tmp" && /usr/bin/mv -f "$tmp" "$2" || { if [ -n "$tmp" ]; then /usr/bin/rm -f "$tmp"; fi; exit 1; }',
      "oppacrypt-save-cm-labels",
      dir,
      _effectiveLabelsPath
    ]
    saveLabelsProc.save(payload)
    return { ok: true, errorKey: "" }
  }

  // Single-shot post-lock timer: runs ONLY for 5 s after screen lock with open vaults.
  Timer {
    id: lockCheckTimer
    interval: root._lockCheckDelayMs
    repeat: false
    running: false
    onTriggered: root._runPostLockCheck()
  }

  // Observe Cryptomator's tray menu via signals (no timers, no polling).
  QsMenuOpener {
    id: topOpener
    menu: root.activeTrayItem ? root.activeTrayItem.menu : null
  }

  readonly property int _topMenuCount: topOpener.children && topOpener.children.values
    ? topOpener.children.values.length : 0
  on_TopMenuCountChanged: {
    if (_inited) _onMenuStructureChanged(false)
  }

  component MenuEntryWatcher: QtObject {
    id: entryDelegate
    required property var modelData
    property QsMenuOpener sub: QsMenuOpener {
      menu: entryDelegate.modelData && entryDelegate.modelData.hasChildren ? entryDelegate.modelData : null
    }
    readonly property int subCount: sub.children && sub.children.values ? sub.children.values.length : 0
    readonly property string entryText: entryDelegate.modelData ? String(entryDelegate.modelData.text || "") : ""
    readonly property bool entryHasChildren: !!(entryDelegate.modelData && entryDelegate.modelData.hasChildren)
    onSubCountChanged: root._onMenuStructureChanged(false)
    onEntryTextChanged: root._onMenuStructureChanged(false)
    onEntryHasChildrenChanged: root._onMenuStructureChanged(false)
    Component.onCompleted: root._onMenuStructureChanged(false)
  }

  Instantiator {
    id: subInst
    model: topOpener.children && topOpener.children.values ? topOpener.children.values : []
    delegate: MenuEntryWatcher {}
    onObjectAdded: root._onMenuStructureChanged(false)
    onObjectRemoved: root._onMenuStructureChanged(false)
  }

  Job {
    id: binCheckProc
    onFailedToStart: root._onBinaryProbed(false)
    onExited: function(exitCode) {
      root._onBinaryProbed(exitCode === 0)
    }
  }

  Job {
    id: saveLabelsProc
    property string payload: ""
    // Launch the prepared command with the payload on stdin. Kept inside this
    // block so no other part of the backend ever touches stdin.
    function save(payloadText) {
      payload = payloadText
      stdinEnabled = true
      launch()
    }
    function failed() {
      payload = ""
      root.loadLabels()
      root.saveFailed()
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
      // A refresh during the save has read the old file.
      else root.loadLabels()
    }
  }

  FileView {
    id: primarySettingsView
    path: ""
    watchChanges: true
    onFileChanged: root._reloadWatchedSettings(primarySettingsView, primarySettingsProbe)
    onLoaded: root._applySettingsText(text())
    onLoadFailed: function(error) {
      if (error === FileViewError.FileNotFound && root._effectiveFallbackSettings !== "") {
        // Probe the fallback before reading it, like the primary file.
        fallbackSettingsProbe.probe(root._effectiveFallbackSettings, function(size) {
          if (size > Cryptomator.MAX_SETTINGS_BYTES) {
            root._settingsTooBig()
            return
          }
          fallbackSettingsView.path = ""
          fallbackSettingsView.path = root._effectiveFallbackSettings
        })
      } else {
        root.settingsVaults = []
        root.settingsReason = error === FileViewError.FileNotFound ? "" : "unreadable settings"
        root.recomputeRows()
      }
    }
  }

  FileView {
    id: fallbackSettingsView
    path: ""
    watchChanges: true
    onFileChanged: root._reloadWatchedSettings(fallbackSettingsView, fallbackSettingsProbe)
    onLoaded: root._applySettingsText(text())
    onLoadFailed: function(error) {
      root.settingsVaults = []
      root.settingsReason = error === FileViewError.FileNotFound ? "" : "unreadable settings"
      root.recomputeRows()
    }
  }

  FileView {
    id: mountInfoView
    path: ""
    watchChanges: false
    onLoaded: {
      root.mounts = Cryptomator.parseMountInfo(String(text() || ""))
      root.recomputeRows()
      root._flushMountCallbacks()
    }
    onLoadFailed: {
      root.mounts = []
      root.recomputeRows()
      root._flushMountCallbacks()
    }
  }

  FileView {
    id: labelsFileView
    path: ""
    watchChanges: false
    onLoaded: root._applyLabelsText(text())
    onLoadFailed: function(error) {
      var missing = error === FileViewError.FileNotFound
      root._labelsLoaded = missing
      root.labelsMap = {}
      root.labelsFileDamaged = !missing
      root.labelsFileError = missing ? "" : "unreadable"
      root.recomputeRows()
    }
  }

  FileSizeProbe { id: primarySettingsProbe }
  FileSizeProbe { id: fallbackSettingsProbe }
  FileSizeProbe { id: labelsProbe }
}
