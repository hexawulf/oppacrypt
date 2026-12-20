import QtQuick
import Quickshell
import Quickshell.Io

// Real Quickshell E2E harness driving Service.qml's actual argv + stdin against
// oppacrypt-cli 0.6.2 through the test-only launcher.
Scope {
  id: root

  readonly property string cliBin: Quickshell.env("OPPACRYPT_CLI_BIN")
  readonly property string launcher: Quickshell.env("E2E_LAUNCHER")
  readonly property string vaultPath: Quickshell.env("E2E_VAULT_PATH")
  readonly property string vaultName: Quickshell.env("E2E_VAULT_NAME")
  readonly property string configPath: Quickshell.env("E2E_CONFIG_PATH")
  readonly property string policyPath: Quickshell.env("E2E_POLICY_PATH")
  readonly property string canaryFile: Quickshell.env("E2E_CANARY_FILE")
  readonly property string mountPoint: Quickshell.env("E2E_MOUNTPOINT")
  readonly property string stateSnapPath: Quickshell.env("E2E_STATE_SNAP")

  property string canaryPw: ""
  property int step: 0
  property string holderPid: ""

  FileView {
    id: canaryView
    path: root.canaryFile
    onLoaded: root.canaryPw = String(text() || "").trim()
  }

  function log(msg) {
    console.log("E2E:", msg)
  }

  function fail(msg) {
    console.error("E2E FAIL:", msg)
    Qt.exit(1)
  }

  Service {
    id: svc
    _cliBinaryOverride: root.cliBin
    _policyPathOverride: root.policyPath
    // This run is about oppacrypt-cli: leave an installed Cryptomator alone.
    _cmBinaryOverride: "/nonexistent-cryptomator"
    _privLauncher: root.launcher
    _configPathOverride: root.configPath
    _uidOverride: parseInt(Quickshell.env("E2E_UID") || "1000", 10)

    onOperationFinished: function(action, exitCode, kind, focusPassword) {
      root.log("step=" + root.step + " op=" + action + " rc=" + exitCode + " kind=" + kind + " focusPw=" + focusPassword)
      if (root.step === 1) {
        if (action !== "create" || exitCode !== 0) root.fail("create failed: rc=" + exitCode)
        root.step = 2
        // Wrong password test (expect exit 3, focusPassword=true)
        if (!svc.openVault(root.vaultPath, root.vaultName, "wrong-password-123", false)) {
          root.fail("openVault(wrong) returned false")
        }
      } else if (root.step === 2) {
        if (action !== "open" || exitCode !== 3 || kind !== "wrong-password" || !focusPassword) {
          root.fail("expected wrong-password (rc=3, focus=true), got rc=" + exitCode + " kind=" + kind)
        }
        root.step = 3
        // Open with real canary password
        if (!svc.openVault(root.vaultPath, root.vaultName, root.canaryPw, false)) {
          root.fail("openVault(real) returned false")
        }
      } else if (root.step === 3) {
        if (action !== "open" || exitCode !== 0) root.fail("open(real) failed: rc=" + exitCode)
        root.step = 4
        // Write file inside mounted vault, snapshot /run/oppacrypt, and start a busy-dir holder
        helperProc.command = [
          "bash", "-c",
          'set -euo pipefail; printf "e2e-data-verified\\n" > "$1/proof.txt"; cat "/run/oppacrypt/$2.json" > "$3"; (cd "$1" && exec sleep 30) </dev/null >/dev/null 2>&1 & echo $!',
          "e2e-write", root.mountPoint, root.vaultName, root.stateSnapPath
        ]
        helperProc.running = true
      } else if (root.step === 5) {
        if (action !== "close" || exitCode !== 4 || kind !== "busy") {
          root.fail("expected busy close (rc=4), got rc=" + exitCode + " kind=" + kind)
        }
        root.step = 6
        // Stop busy holder by exact PID after checking /proc/<pid>/cwd
        helperProc.command = [
          "bash", "-c",
          'pid="$1"; mp="$2"; cwd="$(readlink "/proc/$pid/cwd" 2>/dev/null || true)"; if [[ "$cwd" == "$mp" ]]; then kill "$pid" 2>/dev/null || true; sleep 0.2; fi',
          "e2e-stop-holder", root.holderPid, root.mountPoint
        ]
        helperProc.running = true
      } else if (root.step === 7) {
        if (action !== "close" || exitCode !== 0) root.fail("close after releasing holder failed: rc=" + exitCode)
        root.step = 8
        // Reopen and verify persisted data
        if (!svc.openVault(root.vaultPath, root.vaultName, root.canaryPw, false)) {
          root.fail("reopen returned false")
        }
      } else if (root.step === 8) {
        if (action !== "open" || exitCode !== 0) root.fail("reopen failed: rc=" + exitCode)
        root.step = 9
        helperProc.command = [
          "bash", "-c",
          'got="$(cat "$1/proof.txt")"; echo "READBACK:$got"; [ "$got" = "e2e-data-verified" ]',
          "e2e-readback", root.mountPoint
        ]
        helperProc.running = true
      } else if (root.step === 10) {
        if (action !== "close" || exitCode !== 0) root.fail("final close failed: rc=" + exitCode)
        root.log("ALL E2E STEPS PASSED")
        Qt.exit(0)
      }
    }
  }

  Process {
    id: helperProc
    stdout: StdioCollector { id: helperOut; waitForEnd: true }
    stderr: StdioCollector { id: helperErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.fail("helper step=" + root.step + " rc=" + exitCode + " err=" + String(helperErr.text || ""))
      }
      if (root.step === 4) {
        root.holderPid = String(helperOut.text || "").trim()
        root.log("wrote proof.txt and started busy holder pid=" + root.holderPid)
        root.step = 5
        if (!svc.closeVault(root.vaultName)) root.fail("busy closeVault returned false")
      } else if (root.step === 6) {
        root.step = 7
        if (!svc.closeVault(root.vaultName)) root.fail("real closeVault returned false")
      } else if (root.step === 9) {
        root.log(String(helperOut.text || "").trim())
        root.step = 10
        if (!svc.closeVault(root.vaultName)) root.fail("final closeVault returned false")
      }
    }
  }

  Timer {
    id: watchdog
    interval: 60000
    running: true
    onTriggered: root.fail("E2E watchdog timeout at step " + root.step)
  }

  Timer {
    id: startTimer
    interval: 200
    running: true
    onTriggered: {
      if (root.canaryPw === "") root.fail("canary password file not loaded")
      svc.probeAndRefresh()
      root.step = 1
      if (!svc.createVault(root.vaultPath, "4M", "exfat", root.canaryPw, true, "E2E Vault")) {
        root.fail("createVault returned false")
      }
    }
  }
}
