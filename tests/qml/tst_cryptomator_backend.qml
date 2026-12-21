import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import "../.." as Plugin

Item {
  id: host
  width: 440
  height: 600

  TestCase {
    id: tc
    name: "CryptomatorBackend"

    readonly property string policyPath: "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy"
    readonly property string settingsPath: "/home/alex/.config/Cryptomator/settings.json"
    readonly property string fallbackPath: "/home/alex/.Cryptomator/settings.json"
    readonly property string mountPath: "/proc/self/mountinfo"
    readonly property string labelsPath: "/home/alex/.config/oppacrypt/cryptomator.json"

    Component { id: serviceComp; Plugin.Service {} }
    Component { id: panelComp; Plugin.Panel {} }

    Component {
      id: barComp
      QtObject {
        property bool sessionLocked: false
        property color barForeground: "#ffffff"
        property var shell: QtObject {
          property bool sessionLocked: false
          property var svc: null
          function serviceFor(id) { return id === "hexawulf.oppacrypt" ? svc : null }
        }
      }
    }

    function assertNoForbiddenClicks() {
      var forbidden = ["Show", "Preferences", "Lock All", "Quit", "Reveal"]
      for (var i = 0; i < SystemTray.clickedEntries.length; i++) {
        var c = SystemTray.clickedEntries[i]
        compare(c.isTopLevel, false, "Top-level menu entry was clicked: " + c.text)
        compare(c.stale, false, "Stale menu entry was clicked: " + c.text)
        compare(c.childIndex, 0, "Non-zero submenu child clicked: " + c.text)
        verify(forbidden.indexOf(c.text) === -1, "Forbidden entry clicked: " + c.text)
      }
    }

    function standardMenu(entries) {
      var out = [
        { text: "Show" },
        { text: "Preferences" },
        { isSeparator: true }
      ]
      for (var i = 0; i < entries.length; i++) out.push(entries[i])
      out.push({ isSeparator: true })
      out.push({ text: "Lock All" })
      out.push({ text: "Quit" })
      return out
    }

    function mountLine(mp, fstype) {
      var escaped = mp.replace(/\\/g, "\\134").replace(/ /g, "\\040")
      return "99 29 0:52 / " + escaped + " rw,nosuid,nodev - " + (fstype || "fuse.fuse-nio-adapter") + " /dev/fuse rw"
    }

    function makeEnv(opts) {
      Quickshell.reset()
      SystemTray.reset()
      var o = opts || {}
      var files = {}
      if (o.withCli !== false) {
        files[policyPath] = "dev.0xwulf.oppacrypt.open"
      }
      if (o.settings !== undefined) {
        files[settingsPath] = typeof o.settings === "string" ? o.settings : JSON.stringify(o.settings)
      }
      if (o.fallbackSettings !== undefined) {
        files[fallbackPath] = typeof o.fallbackSettings === "string" ? o.fallbackSettings : JSON.stringify(o.fallbackSettings)
      }
      if (o.mountInfo !== undefined) {
        files[mountPath] = o.mountInfo
      }
      if (o.labels !== undefined) {
        files[labelsPath] = typeof o.labels === "string" ? o.labels : JSON.stringify(o.labels)
      }
      Quickshell.fileContents = files

      Quickshell.processHandler = function(argv, stdin, proc) {
        if (argv[0] === "/usr/bin/test" && argv[1] === "-x") {
          return { exitCode: o.binaryPresent === false ? 1 : 0 }
        }
        if (argv[1] === "version") {
          if (o.withCli === false) return { exitCode: 127, stdout: "" }
          return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
        }
        if (argv.indexOf("status") !== -1) {
          return {
            exitCode: 0,
            stdout: JSON.stringify({
              schema: 1,
              version: "0.6.2",
              open: o.oppaOpen || [],
              vaults: []
            })
          }
        }
        if (argv[0] === "/usr/bin/pkexec" && typeof o.onPriv === "function") {
          return o.onPriv(argv, stdin, proc)
        }
        if (argv[0] === "/usr/bin/stat" && typeof o.onStat === "function") {
          return o.onStat(argv)
        }
        return { exitCode: 0, stdout: "" }
      }

      if (o.trayItems) {
        SystemTray.setItems(o.trayItems)
      }

      var svc = createTemporaryObject(serviceComp, tc, {
        _uidOverride: 1000,
        _autoInit: false,
        _runDirOverride: "/nonexistent",
        settings: o.serviceSettings || {}
      })
      svc.cryptomator._lockCheckDelayMs = o.lockDelayMs !== undefined ? o.lockDelayMs : 40
      if (o.launcherOverride) svc.cryptomator._launcherOverride = o.launcherOverride
      svc.probeAndRefresh()
      return svc
    }

    function test_allStatesAndActionsWithTray() {
      var locked = true
      var trayItem = null
      trayItem = SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
        {
          text: "Vault One",
          children: [{
            text: "Entsperren",
            onTriggered: function() {
              locked = false
              trayItem.setMenuEntries(standardMenu([
                { text: "* Vault One", children: ["Sperren", "Anzeigen"] },
                { text: "Busy Vault", children: [] },
                { text: "DupName", children: ["Entsperren"] },
                { text: "* DupName", children: ["Sperren", "Anzeigen"] }
              ]))
            }
          }]
        },
        { text: "Busy Vault", children: [] },
        { text: "DupName", children: ["Entsperren"] },
        { text: "* DupName", children: ["Sperren", "Anzeigen"] }
      ]))

      var launched = []
      var svc = makeEnv({
        settings: {
          directories: [
            { id: "v1", path: "/home/alex/vaults/Vault One", displayName: "Vault One" },
            { id: "v2", path: "/home/alex/vaults/Busy", displayName: "Busy Vault" },
            { id: "v3", path: "/home/alex/vaults/DupA", displayName: "DupName" },
            { id: "v4", path: "/home/alex/vaults/DupB", displayName: "DupName" }
          ]
        },
        mountInfo: mountLine("/home/alex/.local/share/Cryptomator/mnt/Vault One"),
        trayItems: [trayItem],
        launcherOverride: function(argv) { launched.push(argv) }
      })

      compare(svc.cryptomatorPresent, true)
      compare(svc.cryptomatorRows.length, 4)
      compare(svc.cryptomatorRows[0].state, "locked")
      compare(svc.cryptomatorRows[1].state, "attention")
      compare(svc.cryptomatorRows[2].state, "unknown")
      compare(svc.cryptomatorRows[2].duplicateName, true)
      compare(svc.cryptomatorRows[3].state, "unknown")
      compare(svc.openCount, 0)

      // Unlock Vault One through tray (translated German label "Entsperren", matched by count only!)
      var ures = svc.unlockCryptomator("v1")
      compare(ures.ok, true)
      compare(ures.action, "tray-unlock")
      compare(locked, false)
      compare(svc.cryptomatorRows[0].state, "open")
      compare(svc.cryptomatorRows[0].canOpenFolder, true)
      compare(svc.openCount, 1)

      // Open folder re-reads mountinfo and runs xdg-open on the exact mountpoint.
      compare(svc.openCryptomatorFolder("v1"), true)
      compare(launched.length, 1)
      compare(launched[0], ["/usr/bin/xdg-open", "/home/alex/.local/share/Cryptomator/mnt/Vault One"])

      // Show in Cryptomator for attention and unknown vaults launches exact argv.
      compare(svc.showCryptomatorInApp("v2").ok, true)
      compare(launched[1], ["/usr/bin/cryptomator", "/home/alex/vaults/Busy"])
      compare(svc.showCryptomatorInApp("v3").ok, true)
      compare(launched[2], ["/usr/bin/cryptomator", "/home/alex/vaults/DupA"])

      // Lock Vault One clicks child index 0 ("Sperren"), never Reveal.
      var lres = svc.lockCryptomator("v1")
      compare(lres.ok, true)
      compare(SystemTray.clickedEntries[SystemTray.clickedEntries.length - 1].text, "Sperren")

      // If mount disappears before openFolder, xdg-open is NOT called.
      Quickshell.fileContents[mountPath] = mountLine("/home/alex/.local/share/Cryptomator/mnt/Vault One", "ext4")
      var beforeLen = launched.length
      svc.openCryptomatorFolder("v1")
      compare(launched.length, beforeLen)

      assertNoForbiddenClicks()
    }

    function test_coldStartUsesExactArgvWithHostilePathChars() {
      var hostilePath = "/home/alex/vaults/my \"quoted\" $(whoami) vault"
      var launched = []
      var svc = makeEnv({
        settings: {
          directories: [{ id: "cold1", path: hostilePath, displayName: "Cold Vault" }]
        },
        mountInfo: "",
        trayItems: [],
        launcherOverride: function(argv) { launched.push(argv) }
      })

      compare(svc.cryptomatorPresent, true)
      compare(svc.cryptomatorTrayUsable, false)
      compare(svc.cryptomatorRows[0].state, "locked")

      var res = svc.unlockCryptomator("cold1")
      compare(res.ok, true)
      compare(res.action, "launch")
      compare(launched.length, 1)
      compare(launched[0].length, 2)
      compare(launched[0][0], "/usr/bin/cryptomator")
      compare(launched[0][1], hostilePath)
      compare(SystemTray.clickedEntries.length, 0)
    }

    function test_staleMenuEntryDoesNotClickAndShowsNotice() {
      var trayItem = SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
        { text: "* Vault One", children: ["Lock", "Reveal"] }
      ]))
      var svc = makeEnv({
        settings: {
          directories: [{ id: "v1", path: "/home/alex/v1", displayName: "Vault One" }]
        },
        mountInfo: mountLine("/home/alex/.local/share/Cryptomator/mnt/Vault One"),
        trayItems: [trayItem]
      })
      compare(svc.cryptomatorRows[0].state, "open")

      // Tray menu changes out from under the UI (vault became busy / 0 children).
      trayItem.setMenuEntries(standardMenu([
        { text: "Vault One", children: [] }
      ]))
      var res = svc.lockCryptomator("v1")
      compare(res.ok, false)
      compare(res.messageKey, "cryptomator.stateChanged")
      compare(svc.lastResult.messageKey, "cryptomator.stateChanged")
      compare(SystemTray.clickedEntries.length, 0)
    }

    function test_missingProgramAndFailedTestProcess() {
      var svc1 = makeEnv({
        binaryPresent: false,
        settings: { directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }] }
      })
      compare(svc1.cryptomatorPresent, false)
      compare(svc1.cryptomatorRows.length, 0)

      // Even if `test` itself cannot start, binaryFound stays false and nothing hangs.
      Quickshell.reset()
      SystemTray.reset()
      Quickshell.missingPrograms = ["/usr/bin/test"]
      Quickshell.fileContents = {}
      Quickshell.fileContents[settingsPath] = JSON.stringify({
        directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }]
      })
      var svc2 = createTemporaryObject(serviceComp, tc, { _uidOverride: 1000, _autoInit: false, _runDirOverride: "/nonexistent" })
      svc2.cryptomator.refreshAll()
      compare(svc2.cryptomator.binaryFound, false)
      compare(svc2.cryptomatorPresent, false)
    }

    function test_twoTrayItemsFallsBackToMountInfo() {
      var itemA = SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
        { text: "* One", children: ["Lock", "Reveal"] }
      ]))
      var itemB = SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
        { text: "* One", children: ["Lock", "Reveal"] }
      ]))
      var svc = makeEnv({
        settings: {
          directories: [
            { id: "v1", path: "/home/alex/v1", displayName: "One" },
            { id: "v2", path: "/home/alex/v2", displayName: "Two" }
          ]
        },
        mountInfo: mountLine("/home/alex/.local/share/Cryptomator/mnt/One"),
        trayItems: [itemA, itemB]
      })

      compare(svc.cryptomator.trayItemCount, 2)
      compare(svc.cryptomatorTrayUsable, false)
      compare(svc.cryptomatorRows[0].state, "open-nolock")
      compare(svc.cryptomatorRows[0].canOpenFolder, true)
      compare(svc.cryptomatorRows[1].state, "locked")
      compare(svc.openCount, 1)

      // Locking must refuse and never click either item.
      compare(svc.lockCryptomator("v1").ok, false)
      compare(SystemTray.clickedEntries.length, 0)
    }

    function test_appDisappearsWhileVaultIsOpen() {
      var item = SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
        { text: "* One", children: ["Lock", "Reveal"] }
      ]))
      var svc = makeEnv({
        settings: { directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }] },
        mountInfo: mountLine("/home/alex/.local/share/Cryptomator/mnt/One"),
        trayItems: [item]
      })
      compare(svc.cryptomatorRows[0].state, "open")
      compare(svc.openCount, 1)

      // App exits / tray icon disappears while FUSE mount is still active.
      SystemTray.setItems([])
      compare(svc.cryptomatorTrayUsable, false)
      compare(svc.cryptomatorRows[0].state, "open-nolock")
      compare(svc.cryptomatorRows[0].canOpenFolder, true)
      compare(svc.openCount, 1)

      // Later the mount disappears too; panel refresh notices locked.
      Quickshell.fileContents[mountPath] = ""
      svc.cryptomator.refreshMounts(null)
      compare(svc.cryptomatorRows[0].state, "locked")
      compare(svc.openCount, 0)
    }

    function test_settingsReplacedAndFallbackPath() {
      // Fallback ~/.Cryptomator/settings.json used when primary does not exist.
      var svcFb = makeEnv({
        fallbackSettings: { directories: [{ id: "fb1", path: "/home/alex/fb", displayName: "Fallback" }] }
      })
      compare(svcFb.cryptomatorPresent, true)
      compare(svcFb.cryptomatorRows[0].label, "Fallback")

      // Primary settings replaced via atomic rename (watchChanges -> fileChanged -> reload).
      var svc = makeEnv({
        settings: { directories: [{ id: "s1", path: "/home/alex/s1", displayName: "Initial" }] }
      })
      compare(svc.cryptomatorRows.length, 1)
      compare(svc.cryptomatorRows[0].label, "Initial")

      Quickshell.fileContents[settingsPath] = JSON.stringify({
        directories: [
          { id: "s1", path: "/home/alex/s1", displayName: "Initial" },
          { id: "s2", path: "/home/alex/s2", displayName: "Added" }
        ]
      })
      Quickshell.notifyFileChanged(settingsPath)
      compare(svc.cryptomatorRows.length, 2)
      compare(svc.cryptomatorRows[1].label, "Added")
    }

    function test_closeOnLockZeroAndOneVault() {
      // 0 vaults
      var svc0 = makeEnv({
        withCli: false,
        settings: { directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }] },
        trayItems: [SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
          { text: "One", children: ["Unlock"] }
        ]))],
        serviceSettings: { closeOnLock: true }
      })
      var notes0 = []
      svc0.notificationRequested.connect(function() { notes0.push(svc0.takeLockNotice()) })
      svc0.handleSessionLockedChanged(true)
      wait(70)
      compare(SystemTray.clickedEntries.length, 0)
      compare(notes0.length, 0)

      // 1 Cryptomator vault that locks cleanly -> 0 notifications
      var item1 = null
      item1 = SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
        {
          text: "* One",
          children: [{
            text: "Lock",
            onTriggered: function() {
              Quickshell.fileContents[mountPath] = ""
              item1.setMenuEntries(standardMenu([{ text: "One", children: ["Unlock"] }]))
            }
          }, "Reveal"]
        }
      ]))
      var svc1 = makeEnv({
        withCli: false,
        settings: { directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }] },
        mountInfo: mountLine("/home/alex/.local/share/Cryptomator/mnt/One"),
        trayItems: [item1],
        serviceSettings: { closeOnLock: true }
      })
      var notes1 = []
      svc1.notificationRequested.connect(function() { notes1.push(svc1.takeLockNotice()) })
      svc1.handleSessionLockedChanged(true)
      wait(80)
      compare(SystemTray.clickedEntries.length, 1)
      compare(SystemTray.clickedEntries[0].text, "Lock")
      compare(notes1.length, 0)
      assertNoForbiddenClicks()
    }

    function test_closeOnLockThreeVaultsBothKindsTwoPanels() {
      // 3 vaults across both kinds:
      // - Oppacrypt "oppa-busy" (fails close with exit 4)
      // - Cryptomator "CM-OK" (locks cleanly)
      // - Cryptomator "CM-Busy" (stays open when Lock clicked)
      var item = null
      item = SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
        {
          text: "* CM-OK",
          children: [{
            text: "Lock",
            onTriggered: function() {
              item.setMenuEntries(standardMenu([
                { text: "CM-OK", children: ["Unlock"] },
                { text: "* CM-Busy", children: ["Lock", "Reveal"] }
              ]))
            }
          }, "Reveal"]
        },
        { text: "* CM-Busy", children: ["Lock", "Reveal"] }
      ]))

      var svc = makeEnv({
        withCli: true,
        oppaOpen: [{
          name: "oppa-busy", vault: "/home/alex/oppa-busy.vc",
          mountpoint: "/home/alex/Oppacrypt/oppa-busy", mapping: "oppacrypt-oppa-busy",
          fs: "exfat", read_only: false, uid: 1000
        }],
        onPriv: function(argv) { return { exitCode: 4, stderr: "busy" } },
        settings: {
          directories: [
            { id: "c1", path: "/home/alex/cm-ok", displayName: "CM-OK" },
            { id: "c2", path: "/home/alex/cm-busy", displayName: "CM-Busy" }
          ]
        },
        mountInfo: mountLine("/home/alex/.local/share/Cryptomator/mnt/CM-Busy"),
        trayItems: [item],
        lockDelayMs: 50
      })

      // Mount TWO panels (two monitors) sharing the same service.
      var panels = []
      for (var i = 0; i < 2; i++) {
        var bar = createTemporaryObject(barComp, tc)
        bar.shell.svc = svc
        panels.push(createTemporaryObject(panelComp, host, { bar: bar, settings: { closeOnLock: true } }))
      }

      for (var j = 0; j < 2; j++) panels[j].bar.sessionLocked = true
      tryCompare(Quickshell, "detachedCalls", Quickshell.detachedCalls, 10)
      wait(100)

      // Exactly ONE notification sent across both monitors, naming BOTH vaults!
      compare(Quickshell.detachedCalls.length, 1)
      compare(Quickshell.detachedCalls[0].slice(0, 3), ["omarchy-notification-send", "-u", "critical"])
      verify(Quickshell.detachedCalls[0][4].indexOf("oppa-busy") !== -1)
      verify(Quickshell.detachedCalls[0][4].indexOf("CM-Busy") !== -1)
      verify(Quickshell.detachedCalls[0][4].indexOf("CM-OK") === -1)
      assertNoForbiddenClicks()
    }

    function test_closeOnLockWithoutOppacryptCliAndOpenNoLock() {
      // No oppacrypt-cli installed; 1 Cryptomator vault open-nolock (tray off).
      var svc = makeEnv({
        withCli: false,
        settings: { directories: [{ id: "nl1", path: "/home/alex/nl", displayName: "NoTrayVault" }] },
        mountInfo: mountLine("/home/alex/.local/share/Cryptomator/mnt/NoTrayVault"),
        trayItems: [],
        serviceSettings: { closeOnLock: true },
        lockDelayMs: 40
      })
      var notes = []
      svc.notificationRequested.connect(function() { notes.push(svc.takeLockNotice()) })
      compare(svc.needsSetup, true)
      compare(svc.cryptomatorRows[0].state, "open-nolock")

      svc.handleSessionLockedChanged(true)
      wait(90)
      compare(notes.length, 1)
      compare(notes[0], "NoTrayVault")
      compare(SystemTray.clickedEntries.length, 0)
    }

    // LOGIC-005 (security audit 2026-12-21): without a tray the rows come
    // from the last mountinfo read. A vault unlocked in Cryptomator's own
    // window since then must still be found, and reported, at lock.
    function test_closeOnLockWithoutTraySeesVaultMountedSinceLastRead() {
      var svc = makeEnv({
        withCli: false,
        settings: { directories: [{ id: "nl1", path: "/home/alex/nl", displayName: "NoTrayVault" }] },
        mountInfo: "",
        trayItems: [],
        serviceSettings: { closeOnLock: true },
        lockDelayMs: 40
      })
      var notes = []
      svc.notificationRequested.connect(function() { notes.push(svc.takeLockNotice()) })
      compare(svc.cryptomatorRows[0].state, "locked")
      // Unlocked in Cryptomator's window; the plugin has not looked since.
      var files = Quickshell.fileContents
      files[mountPath] = mountLine("/home/alex/.local/share/Cryptomator/mnt/NoTrayVault")
      Quickshell.fileContents = files
      compare(svc.cryptomatorRows[0].state, "locked")

      svc.handleSessionLockedChanged(true)
      tryVerify(function() { return notes.length === 1 }, 1000, "the open vault was not reported")
      compare(notes[0], "NoTrayVault")
      compare(SystemTray.clickedEntries.length, 0)
    }

    function test_unlockBeforeFiveSecondsCancelsCheck() {
      var item = SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
        { text: "* StayOpen", children: ["Lock", "Reveal"] }
      ]))
      var svc = makeEnv({
        withCli: false,
        settings: { directories: [{ id: "s1", path: "/home/alex/s1", displayName: "StayOpen" }] },
        mountInfo: mountLine("/home/alex/.local/share/Cryptomator/mnt/StayOpen"),
        trayItems: [item],
        serviceSettings: { closeOnLock: true },
        lockDelayMs: 120
      })
      var notes = []
      svc.notificationRequested.connect(function() { notes.push(svc.takeLockNotice()) })

      svc.handleSessionLockedChanged(true)
      compare(svc.cryptomator.lockCheckPending, true)
      wait(30)
      // Screen unlocks before the 5 s check fires.
      svc.handleSessionLockedChanged(false)
      compare(svc.cryptomator.lockCheckPending, false)
      wait(150)
      compare(notes.length, 0)
      assertNoForbiddenClicks()
    }

    function test_manualCloseAllCoversCryptomatorWithoutCli() {
      var item = SystemTray.makeTrayItem("org.cryptomator.Cryptomator", standardMenu([
        { text: "* VaultA", children: ["Lock", "Reveal"] }
      ]))
      var svc = makeEnv({
        withCli: false,
        settings: { directories: [{ id: "va", path: "/home/alex/va", displayName: "VaultA" }] },
        mountInfo: mountLine("/home/alex/.local/share/Cryptomator/mnt/VaultA"),
        trayItems: [item]
      })
      compare(svc.closeAllOwnedVaults(false), true)
      compare(SystemTray.clickedEntries.length, 1)
      compare(SystemTray.clickedEntries[0].text, "Lock")
      compare(svc.cryptomator.lockCheckPending, false)
      assertNoForbiddenClicks()
    }

    function test_asyncBinaryProbeAfterSettingsPopulatesRows() {
      Quickshell.reset()
      SystemTray.reset()
      var files = {}
      files[settingsPath] = JSON.stringify({
        directories: [{ id: "async1", path: "/home/alex/async-vault", displayName: "Async Vault" }]
      })
      Quickshell.fileContents = files
      var binProc = null
      Quickshell.processHandler = function(argv, stdin, proc) {
        if (argv[0] === "/usr/bin/test" && argv[1] === "-x") {
          binProc = proc
          return { async: true }
        }
        return { exitCode: 127, stdout: "" }
      }
      var svc = createTemporaryObject(serviceComp, tc, {
        _uidOverride: 1000,
        _autoInit: false,
        _runDirOverride: "/nonexistent"
      })
      svc.probeAndRefresh()
      compare(svc.cryptomatorPresent, false)
      compare(svc.cryptomatorRows.length, 0)
      verify(binProc !== null)
      // Binary probe finishes AFTER settings.json has already loaded.
      binProc.finish(0, "", "")
      compare(svc.cryptomatorPresent, true)
      compare(svc.cryptomatorRows.length, 1)
      compare(svc.cryptomatorRows[0].state, "locked")
    }

    // W3.2: Cryptomator's settings.json is size-probed before the FileView
    // reads it, on first load and on every watched change.
    // GHSA-qj8r-xrhw-x4p7: no FileView reads Cryptomator's settings; the
    // bounded reader reads at most MAX_SETTINGS_BYTES + 1 bytes, also after a
    // watched change.
    function test_settingsReadIsBounded() {
      var huge = JSON.stringify({ directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }] }) + " ".repeat(300000)
      var svc = makeEnv({ settings: huge })
      compare(svc.cryptomatorPresent, false)
      compare(svc.cryptomatorRows.length, 0)
      verify(svc.cryptomator.settingsReason.indexOf("256 KiB") !== -1, "oversized settings not reported: " + svc.cryptomator.settingsReason)
      verify(Quickshell.boundedReads.indexOf(settingsPath) !== -1, "the settings file was not read through the bounded reader")
      verify(Quickshell.fileLoads.indexOf(settingsPath) === -1, "the oversized settings file was read by a FileView")

      // Positive control: small settings are read, through the reader.
      var svc2 = makeEnv({ settings: { directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }] } })
      compare(svc2.cryptomatorPresent, true)
      verify(Quickshell.boundedReads.indexOf(settingsPath) !== -1, "the small settings file was not read through the bounded reader")

      // A watched change that grows over the limit is read bounded again.
      function settingsReads() { return Quickshell.boundedReads.filter(function(p) { return p === settingsPath }).length }
      var readsBefore = settingsReads()
      Quickshell.fileContents[settingsPath] = huge
      Quickshell.notifyFileChanged(settingsPath)
      verify(svc2.cryptomator.settingsReason.indexOf("256 KiB") !== -1, "oversized watched settings not reported")
      // Both services of this test watch the file, so each reads it again.
      verify(settingsReads() >= readsBefore + 1, "the watched change was not read through the bounded reader")
      verify(Quickshell.fileLoads.indexOf(settingsPath) === -1, "the watched file was read by a FileView")
    }

    // W1/A2: Open vault… launches exactly [/usr/bin/cryptomator, <path>],
    // argv only, detached, through the existing launcher hook.
    function test_openVaultPathLaunchesArgv() {
      var calls = []
      var svc = makeEnv({
        settings: { directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }] },
        launcherOverride: function(argv) { calls.push(argv.slice(0)) }
      })
      var res = svc.cryptomator.openVaultPath("/home/alex/vaults/personal.cryptomator")
      compare(res.ok, true)
      compare(calls.length, 1)
      compare(calls[0].length, 2)
      compare(calls[0][0], "/usr/bin/cryptomator")
      compare(calls[0][1], "/home/alex/vaults/personal.cryptomator")
    }

    function test_openVaultPathRefusesWhenBinaryMissing() {
      var calls = []
      var svc = makeEnv({
        binaryPresent: false,
        settings: { directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }] },
        launcherOverride: function(argv) { calls.push(argv.slice(0)) }
      })
      var res = svc.cryptomator.openVaultPath("/home/alex/v.cryptomator")
      compare(res.ok, false)
      compare(res.messageKey, "cryptomator.binaryMissing")
      compare(calls.length, 0, "nothing launched")
    }

    // W1: New vault… launches exactly [/usr/bin/cryptomator], no argument.
    function test_openNewVaultLaunchesNoArgument() {
      var calls = []
      var svc = makeEnv({
        settings: { directories: [] },
        launcherOverride: function(argv) { calls.push(argv.slice(0)) }
      })
      var res = svc.cryptomator.openNewVault()
      compare(res.ok, true)
      compare(calls.length, 1)
      compare(calls[0].length, 1)
      compare(calls[0][0], "/usr/bin/cryptomator")
    }

    // W1/A4: a settings file that appears after start still shows its vault
    // (watched reload), so a vault created in Cryptomator appears later.
    function test_settingsFileAppearingAfterStartShowsRow() {
      var svc = makeEnv({}) // no settings file at start
      compare(svc.cryptomatorInstalled, true)
      compare(svc.cryptomatorSettingsReason, "", "a missing settings file is not an error")
      compare(svc.cryptomatorRows.length, 0)
      Quickshell.fileContents[settingsPath] = JSON.stringify({
        directories: [{ id: "v1", path: "/home/alex/v1", displayName: "One" }]
      })
      Quickshell.notifyFileChanged(settingsPath)
      compare(svc.cryptomatorRows.length, 1, "the new vault row appears")
      compare(svc.cryptomatorRows[0].path, "/home/alex/v1")
    }
  }
}
