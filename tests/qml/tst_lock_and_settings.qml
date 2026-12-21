import QtQuick
import QtTest
import Quickshell
import "../.." as Plugin

TestCase {
  id: tc
  name: "OppacryptLockAndSettings"

  Component {
    id: serviceComp
    Plugin.Service {}
  }

  function makeService(settingsObj, openList, closeHandler) {
    Quickshell.reset()
    Quickshell.fileContents = {
      "/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy": "dev.0xwulf.oppacrypt.open"
    }
    Quickshell.processHandler = function(argv, stdin, proc) {
      if (argv[1] === "version") return { exitCode: 0, stdout: "oppacrypt-cli 0.6.2\n" }
      if (argv.indexOf("status") !== -1) {
        return {
          exitCode: 0,
          stdout: JSON.stringify({
            schema: 1,
            version: "0.6.2",
            open: openList || [],
            vaults: []
          })
        }
      }
      if (argv[2] === "close" && typeof closeHandler === "function") {
        return closeHandler(argv[3])
      }
      return { exitCode: 0, stdout: "" }
    }
    var svc = createTemporaryObject(serviceComp, tc, {
      settings: settingsObj || {},
      _uidOverride: 1000,
      _autoInit: false,
      _runDirOverride: "/nonexistent"
    })
    svc.probeEnvironment()
    return svc
  }

  function test_lockWithZeroAndDisabledSetting() {
    var closed = []
    var svcDisabled = makeService(
      { closeOnLock: false },
      [{ name: "v1", vault: "/home/alex/v1.vc", mountpoint: "/home/alex/Oppacrypt/v1", mapping: "oppacrypt-v1", fs: "exfat", read_only: false, uid: 1000 }],
      function(name) { closed.push(name); return { exitCode: 0 } }
    )
    svcDisabled.handleSessionLockedChanged(true)
    compare(closed.length, 0)

    var svcZero = makeService({ closeOnLock: true }, [], function(name) { closed.push(name); return { exitCode: 0 } })
    svcZero.handleSessionLockedChanged(true)
    compare(closed.length, 0)
  }

  function test_lockWithOneVaultAndUnlockDoesNothing() {
    var closed = []
    var svc = makeService(
      { closeOnLock: true },
      [{ name: "keys", vault: "/home/alex/keys.vc", mountpoint: "/home/alex/Oppacrypt/keys", mapping: "oppacrypt-keys", fs: "exfat", read_only: false, uid: 1000 }],
      function(name) { closed.push(name); return { exitCode: 0 } }
    )
    svc.handleSessionLockedChanged(true)
    compare(closed.length, 1)
    compare(closed[0], "keys")

    var countBeforeUnlock = Quickshell.startedProcesses.length
    svc.handleSessionLockedChanged(false)
    compare(Quickshell.startedProcesses.length, countBeforeUnlock)
  }

  function test_lockWithThreeVaultsOneBusyOneOtherUser() {
    var closedAttempts = []
    var notifications = []
    var openList = [
      { name: "v1", vault: "/home/alex/v1.vc", mountpoint: "/home/alex/Oppacrypt/v1", mapping: "oppacrypt-v1", fs: "exfat", read_only: false, uid: 1000 },
      { name: "busyv", vault: "/home/alex/busyv.vc", mountpoint: "/home/alex/Oppacrypt/busyv", mapping: "oppacrypt-busyv", fs: "exfat", read_only: false, uid: 1000 },
      { name: "bobv", vault: "/home/bob/bobv.vc", mountpoint: "/home/bob/Oppacrypt/bobv", mapping: "oppacrypt-bobv", fs: "exfat", read_only: false, uid: 2000 }
    ]
    var svc = makeService(
      { closeOnLock: true },
      openList,
      function(name) {
        closedAttempts.push(name)
        if (name === "busyv") return { exitCode: 4, stderr: "in use" }
        return { exitCode: 0 }
      }
    )
    svc.notificationRequested.connect(function() {
      notifications.push(svc.takeLockNotice())
    })

    svc.handleSessionLockedChanged(true)
    // Must close only uid 1000's two vaults (v1 and busyv), never bobv (uid 2000).
    compare(closedAttempts.length, 2)
    compare(closedAttempts[0], "v1")
    compare(closedAttempts[1], "busyv")
    // Busy vault stays open and produces a notification.
    compare(notifications.length, 1)
    verify(notifications[0] === "busyv")

    // Unlock does nothing.
    var procsBefore = Quickshell.startedProcesses.length
    svc.handleSessionLockedChanged(false)
    compare(Quickshell.startedProcesses.length, procsBefore)
  }

  function test_openFolderSettingDefaultOffAndOptInOn() {
    var openEntry = [{ name: "keys", vault: "/home/alex/keys.vc", mountpoint: "/home/alex/Oppacrypt/keys", mapping: "oppacrypt-keys", fs: "exfat", read_only: false, uid: 1000 }]

    // Default (openFolder: false): xdg-open NOT called on unlock.
    var svcOff = makeService({ openFolder: false }, openEntry)
    svcOff.openVault("/home/alex/keys.vc", "keys", "pw", false)
    compare(Quickshell.detachedCalls.length, 0)

    // Opt-in (openFolder: true): xdg-open called with mountpoint on unlock.
    var svcOn = makeService({ openFolder: true }, openEntry)
    svcOn.openVault("/home/alex/keys.vc", "keys", "pw", false)
    compare(Quickshell.detachedCalls.length, 1)
    compare(Quickshell.detachedCalls[0][0], "/usr/bin/xdg-open")
    compare(Quickshell.detachedCalls[0][1], "/home/alex/Oppacrypt/keys")
  }
}
