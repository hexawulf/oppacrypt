# Security Audit — oppacrypt — 2026-12-21

## 1. Executive summary

**Overall risk: Low.** The audit found no critical or high issue. The plugin's main security promises hold:
- No IPC call can open, unlock or create a vault or take a password.
- Passwords travel on stdin only.
- Every argument to the root CLI is validated.
- No shell script interpolates user data.
- All dynamic text is rendered as plain text.

The weak spot was **close-on-lock**. The audit found five ways a vault could stay open behind the lock screen while the user was not told, or was told by a toast that expired unseen. All five are fixed here. Smaller fixes cover the following:
- A password that outlived a cancelled create form.
- Helpers, including `pkexec`, found through `PATH`.
- Size caps that a symlink could skip.
- Hostile names that collided with JavaScript object keys.
- The release gate.

| Severity | Found (after merging duplicates) | Confirmed | Fixed in this PR | Deferred / manual | Not fixed (info) | Rejected |
|---|---|---|---|---|---|---|
| Critical | 0 | 0 | 0 | 0 | 0 | 0 |
| High | 0 | 0 | 0 | 0 | 0 | 0 |
| Medium | 1 | 1 | 1 | 0 | 0 | 0 |
| Low | 14 | 14 | 13 | 1 | 0 | 0 |
| Info | 12 | 12 | 2 | 3 | 7 | 0 |
| **Total** | **27** | **27** | **16** | **4** | **7** | **0** |

The swarm reported 29 findings. The independent verifier merged three groups of duplicates (29 → 26) and added one finding of its own (VERIFY-001).

**Top risks, in plain language**
1. **A vault could stay open behind the lock screen without a word** (LOGIC-001, AUTHZ-001, LOGGING-002, LOGIC-005). Causes: a hung status check while the panel was open, a stream of IPC close calls, a CLI that was not ready, or Cryptomator with no tray icon. The warning that should have told the user was a 5-second toast that ran out while the screen was locked (LOGGING-001).
2. **A typed password could be used after the user backed out** (SECRETS-001). A create form that was cancelled, closed or locked while its "does the file exist?" check was still running went on to start `pkexec … create` with the password.
3. **`pkexec` was looked up in `PATH`** (DEPS-001). The desktop session's `PATH` can put user-writable folders before `/usr/bin`, and `pkexec` gets the vault password on stdin.

**Manual actions required**
- **No secret was found** in the code or in any of the 48 commits on any branch, so nothing needs rotating.
- **Done on 2026-12-21, after the audit:**
  - A separate tag ruleset now restricts *creation* of `v*` tags to repository admins (CICD-003). The existing rules against deleting, moving or updating tags are unchanged and still have no bypass.
  - Immutable releases are on for this repo and for `oppacrypt-cli` (CICD-005, DEPS-002). This covers releases published from now on; the releases published before stay changeable.
  - The unpushed commit message with a local path was reworded before the 1.3.0 branch was first pushed (SECRETS-003). The rebuilt commits have the same trees, authors and dates.
  - The privileged end-to-end test (`tests/e2e/run.sh`) passed on this branch, and a real `/usr/bin/pkexec` close runs without a prompt.
- **Still open:**
  - DEPS-002 (done in 1.3.1): pin the `oppacrypt-cli` binary's SHA-256 in the setup command. This needs an installer option in the next CLI release. Attestation by default is not suggested, because it needs a logged-in `gh`.
  - CICD-005: consider allowing only SHA-pinned actions, and a CODEOWNERS file.

## 2. Scope & method

- **Commit audited:** `1466e8f` on the unreleased 1.3.0 integration branch. After the message-only reword of SECRETS-003, the same tree is commit `02eeb56`. That branch contains all of `main` (`31ddcae`, released 1.2.1) plus the 1.3.0 work. The verifier checked every finding against `main` too. 25 of 27 affect `main`; CICD-004 and SECRETS-003 exist only on the 1.3.0 branch.
- **Fixes:** made on `security/audit-2026-12-21`, branched from `main`, so they can ship as a 1.2.x release. The 1.3.0 branch picks them up when `main` is merged into it.
- **In scope:** all plugin QML/JS, the bash test and asset scripts, CI and release workflows, Dependabot, and `SECURITY.md`/`README.md` claims.
- **Out of scope:** the `oppacrypt-cli` repository and its polkit policy (only how the plugin calls them), Omarchy and Quickshell themselves, and the PNG assets.
- **Layers:** a swarm of 6 parallel auditors covered secrets; dependencies + CI/CD; authorization (IPC and privileged actions); injection and markup (the web layer's analogue here); crypto + business logic; and logging/privacy. One fresh verifier then re-checked every finding from the code and examined the gaps.
- **Layers skipped (they do not exist here):**
  - authn: no login or session; polkit authentication is in the CLI.
  - web/api: no HTTP surface; the IPC surface was covered under authz.
  - containers and infra: no Dockerfile, IaC, proxy or systemd unit.
  - llm: no LLM features.
- **Tools:**
  - gitleaks 8.28.0: all refs, 48 commits, no leaks; branch diff, no leaks.
  - trivy 0.77.0 `fs` (vuln, secret, misconfig): nothing to report.
  - shellcheck 0.11.0: clean.
  - actionlint 1.7.12: clean.
  - zizmor 1.33.1 (offline): 1 finding before, 0 after (CICD-002).
  - Qt `qmllint`: no unexpected warnings.
  - The project's own Node and QML test suites.
- **Unavailable:** semgrep, osv-scanner and trufflehog. There is no package manifest, so dependency scanners have nothing to read.
- **Limitations:**
  - A static audit plus unit and QML tests with stubbed processes cannot prove behaviour against a real hung FUSE/NFS mount, a real polkit agent or a live Wayland clipboard. Findings that rest on that behaviour were reproduced in the test harness or read from upstream source and marked as such.
  - The CLI's own checks (owner uid, device source, `O_NOFOLLOW`) were not audited.

## 3. Architecture & trust boundaries

The plugin runs inside the user's unprivileged desktop shell. It has no network listener and no server.

```mermaid
flowchart LR
  subgraph user["Same-user processes (untrusted for root and password)"]
    IPC["omarchy-shell IPC\nopen/close/toggle/closeVault/closeAll"]
    CFG["vaults.json, cryptomator.json,\nCryptomator settings.json"]
    TRAY["StatusNotifierItem\norg.cryptomator.Cryptomator"]
  end
  subgraph shell["Desktop shell process (plugin)"]
    UI["Panel + forms\n(password typed here)"]
    SVC["Service.qml\nCryptomatorBackend.qml"]
  end
  subgraph root["Root (polkit auth_admin)"]
    CLI["/usr/local/bin/oppacrypt-cli\nopen / close / create"]
  end
  IPC --> SVC
  CFG -->|size-probed, validated| SVC
  TRAY -->|menu text, compared only| SVC
  UI --> SVC
  SVC -->|"/usr/bin/pkexec, password on stdin"| CLI
  SVC -->|"status --json via timeout + caps"| CLI2["oppacrypt-cli status (unprivileged)"]
  SVC -->|"argv only"| HELP["/usr/bin/cryptomator, xdg-open, wl-copy"]
  SVC -->|"lock-time warning"| NOTE["omarchy-notification-send"]
```

## 4. Findings

Ordered by severity, then by layer. "Affects 1.2.1" means the released code on `main` has the issue too. Line numbers refer to the audited commit `1466e8f`; on `main` the same code sits a little higher in the file.

### [MEDIUM] LOGIC-001 — Close-on-lock never runs while the panel is open and the status check is slow or hung; no notification
- **Location:** `Service.qml:283-297`, `Service.qml:303-331`, `Service.qml:863-866`, `Service.qml:896-902`
- **CWE / OWASP:** CWE-362 / A04:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** closeOnLock enabled; panel open at lock time; status CLI taking longer than ~3 s per run (hung or very slow vault path). Local, no attacker; a same-user process could also force it but already has access to the mounted vault.
- **Verifier:** Reproduced. _statusDeferredWork serves _refreshAgain before _lockClosePending, and the 3 s panelRefreshTimer keeps re-arming _refreshAgain while a hung status run is in flight; _onStatusTimeout -> _statusDone -> refreshStatus even re-sets _refreshAgain because statusProc is still running. No attacker needed; close-on-lock (opt-in) silently fails for as long as the panel stays open, which is real impact limited by two preconditions (panel open at lock, status CLI hanging > 3 s, e.g. a vault path on a dead network mount). No Omarchy code closes plugin panels on session lock (grep of /usr/share/omarchy/shell for sessionLocked: only shell.qml/Bar.qml/PluginBarApi/lock/media). Medium kept.

**Evidence**

```text
function refreshStatus() {
  if (statusProc.running) { _refreshAgain = true; return }
  ...
}
function _onStatusTimeout() { ... _statusDone(Model.ERR_STATUS_TIMEOUT, true); if (statusProc.running) statusProc.signal(15) }
function _statusDeferredWork() {
  if (_refreshAgain) { _refreshAgain = false; refreshStatus(); return }   // checked FIRST
  if (_lockClosePending && !busy) { _lockClosePending = false; _lockCheckFailed = statusError !== ""; closeAllOwnedVaults(true) }
}
// handleSessionLockedChanged: _lockClosePending = true; refreshStatus()
Timer { id: panelRefreshTimer; interval: 3000; repeat: true
  running: root.panelOpen && root.probed && !root.needsSetup && !root.busy
  onTriggered: root.refreshStatus() }
```

**Exploit or failure scenario.** Failure scenario (no attacker needed): closeOnLock is on, an Oppacrypt vault is open, and the panel is left open (Omarchy's KeyboardPanel closes only on an outside click, not on session lock; /usr/share/omarchy/shell has no lock-driven panel close). The status CLI becomes slow or hangs - exactly the case STATUS_TIMEOUT_MS exists for, e.g. a configured vault file on an unreachable NFS/SMB/sshfs mount makes the CLI's stat() block. The screen locks (idle lock or by hand). Each status run lasts until the 10 s timeout; the 3 s panelRefreshTimer calls refreshStatus() during every run and re-arms _refreshAgain. When the run ends (timeout or exit), _statusDeferredWork sees _refreshAgain first, starts another status run and returns before the _lockClosePending branch. This repeats for as long as the panel stays open: the decrypted vault stays mounted behind the lock screen, and no 'could not close' notification is sent because _maybeEmitLockNotice is never reached. Reproduced with the project's QML harness and a scaled timeout (3.5 s > 3 s timer): after 30 s, 10 status runs, closed=[] and no notification, _lockClosePending=true; the same scenario with the panel closed closed the vault after ~2 timeout cycles (evidence (audit workspace), test (audit workspace)). Even with the panel closed the documented 'stopped after 10 seconds, close-on-lock goes on' takes two cycles (about 20-25 s with the real constants), because handleSessionLockedChanged's own refreshStatus() sets _refreshAgain when a status run is already in flight, and the timeout path then starts a new hung run before closing. A hung CLI is also re-spawned every cycle while the panel is open (processes stuck in D state on a dead mount accumulate - likely, not tested).

**Fix.** The pending lock close now runs before a repeated refresh, and the panel's refresh timer stops while the session is locked. Regression test: `tests/qml/tst_lock_hardening.qml`.

**Status:** Fixed in `86897cf` (test hook `36fc976`)

### [LOW] SECRETS-001 — Create-form password survives Cancel, panel close and screen lock in a pending path-check callback, and the create still runs
- **Location:** `components/CreateForm.qml:63-108`, `components/CreateForm.qml:110-116`, `components/CreateForm.qml:364-372`, `Service.qml:181-186`, `Service.qml:818-827`, `Service.qml:1184-1191`, `Service.qml:658-690`, `components/CreateForm.qml:63-116`, `Service.qml:849-874`
- **CWE / OWASP:** CWE-226 / A04:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes · **Merged:** SECRETS-001, LOGIC-002
- **Preconditions:** User submits the Create form and the panel is cancelled/closed or the screen locks before `test -e` exits. For a local disk that is a few milliseconds; the window is large when the target folder is on a slow or hung mount (network share, sleeping disk, stalled FUSE), because checkPathExists has no timeout. polkit admin authentication is still required for the create to happen. Affects released main (1.2.1) too: main:components/CreateForm.qml submitNow() L48-93 / onVisibleChanged L95, main:Service.qml checkPathExists L579, existsProc L876 have the same code.
- **Verifier:** Same root cause: CreateForm.submitNow keeps pw1/pw2 in the checkPathExists closure, and neither onVisibleChanged/Cancel nor Service.clearTransientState drops _existsCallback. Reproduced end to end with the real Service + VaultPanelContent. Low: no third party gets the password and polkit admin auth is still required, but the documented wipe-on-lock guarantee breaks and a privileged create prompt starts behind the lock (the lock handler's prompt cancel only covers an op already busy at lock time).

**Evidence**

```text
CreateForm.qml submitNow():
    let pw1 = pwField1.text
    ...
    checkingPath = true
    root.service.checkPathExists(pre.path, function(exists) {
      root.checkingPath = false
      let post = Model.validateCreateForm({... password: pw1, confirm: pw2 })
      if (!post.ok) { ...; return }
      root.clearPasswords()
      root.service.createVault(post.path, post.sizeArg, post.fsType, pw1, true, "")
    })

onVisibleChanged: { if (!visible) { clearPasswords(); checkingPath = false; errorMessage = "" } }   // does not cancel the callback

Service.qml:
  function clearTransientState() { _secret = ""; _pendingAddAfterCreate = false; _pendingCreatePath = ""; _pendingCreateLabel = "" }   // _existsCallback not cleared
  function checkPathExists(path, callback) { ... _existsCallback = callback; existsProc.command = ["test", "-e", path]; existsProc.launch() }   // no timeout
  existsProc.onExited: { var cb = root._existsCallback; root._existsCallback = null; if (typeof cb === "function") cb(exitCode === 0) }

PoC (qmltestrunner, fake service that holds the callback, then svc.wipeRequested() / Cancel button, then the callback fires):
  CREATED AFTER WIPE:   [["/home/alex/vaults/new.vc","16M","exfat","hunter2-secret-pw",true]]
  CREATED AFTER CANCEL: [["/home/alex/vaults/new2.vc","16M","exfat","cancelled-secret-pw",true]]
(evidence: (audit workspace), (audit workspace))
```

**Exploit or failure scenario.** 1) The user fills the New vault form and presses Create. The plugin runs `test -e <path>` and keeps the typed password in the JS closure of the callback. 2) Before `test -e` returns, the user presses Cancel / Escape, closes the panel, or the screen locks. The form fields are cleared and Service.clearTransientState() runs, but _existsCallback (and with it the password) is not dropped. 3) When `test -e` returns, the callback calls service.createVault(..., pw1, ...): _secret is set again, `pkexec oppacrypt-cli create --password-fd 0 ...` starts and a polkit prompt appears after the user cancelled or while the session is locked. The lock handler only kills an open/create that is already busy at lock time (Service.qml handleSessionLockedChanged), so this create is not stopped. If the user later answers the prompt (thinking it is for something else), a vault is created with a password the user chose to discard, and it is added to vaults.json. The password also lives in memory after the documented wipe points. This contradicts SECURITY.md 'Passwords left in a form: wiped from every field when the panel closes and when the screen locks, also before they were submitted' and README 'cleared immediately on ... panel close, and screen lock'. No other party receives the password; the impact is a broken wipe guarantee plus an unwanted privileged action prompt.

**Fix.** The service drops a pending path check when it wipes transient state (panel close, lock), and the form ignores a check that started before its last wipe (Cancel, hide, reset). Regression tests: `tests/qml/tst_forms.qml`, `tests/qml/tst_probes.qml`.

**Status:** Fixed in `483af49`

### [LOW] DEPS-001 — pkexec, sh, test and xdg-open are resolved via PATH, and the live shell PATH has user-writable directories before /usr/bin (the vault password goes to whatever 'pkexec' is found)
- **Location:** `lib/Model.js:37-40, 406, 419, 428`, `Service.qml:28, 271-274, 825, 839`, `CryptomatorBackend.qml:204, 459, 556-558`, `components/VaultPanelContent.qml:365`, `SECURITY.md:24`, `Service.qml:27`, `lib/Model.js:402-431`, `Service.qml:1195-1203`, `Service.qml:28`, `Service.qml:200`, `Service.qml:839`, `CryptomatorBackend.qml:459`
- **CWE / OWASP:** CWE-426 / A08:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes · **Merged:** DEPS-001, SECRETS-002, AUTHZ-003
- **Preconditions:** Attacker already runs code as the same local user and the shell's PATH contains a user-writable directory before /usr/bin (true on the audit host). Such an attacker can also edit the user-owned plugin checkout under ~/.config/omarchy/plugins/ or the shell config, so this adds no new capability; it is a stealthier, persistence-friendly variant (no change in the plugin's git tree) and an inconsistency with the documented binary-substitution protection and with the absolute paths already used for timeout/bash/head/stat/busctl/mktemp/rm. Hence low, defence in depth.
- **Verifier:** Same root cause in all three: argv[0] of pkexec/sh/test/id/xdg-open/wl-copy is a bare name resolved via the shell's PATH, while timeout/bash/head/stat/busctl/mktemp/rm/oppacrypt-cli/cryptomator are absolute. Highest severity kept (low). Not higher: a same-user process that can write a PATH dir can equally edit the user-owned plugin QML or shell config and get the same password/admin-prompt phishing; this is a stealthier persistence variant and contradicts SECURITY.md 'Untrusted binary substitution'.

**Evidence**

```text
lib/Model.js:37-40 uses absolute paths for helpers: var TIMEOUT_BIN = "/usr/bin/timeout"; var BASH_BIN = "/usr/bin/bash"; ... but lib/Model.js:406 `var priv = launcher || "pkexec";` and Service.qml:28 `property string _privLauncher: "pkexec"` -> argv ["pkexec", "/usr/local/bin/oppacrypt-cli", "open", "--password-fd", "0", ...] (password written to stdin). Also Service.qml:272 ["sh","-c", 'umask 077 && mkdir -p ... cat > "$tmp" && chmod 0600 "$tmp" && mv -f ...'] (mktemp/rm absolute, sh/mkdir/cat/chmod/mv not), Service.qml:825 ["test","-e",path], Service.qml:839 and CryptomatorBackend.qml:459 ["xdg-open", mountpoint], CryptomatorBackend.qml:204 ["test","-x", ...]. Live omarchy-shell (quickshell) process PATH on the audit host: /usr/share/omarchy/bin:~/.local/state/omarchy/agent-accounts/bin:~/.local/share/mise/shims:/usr/local/sbin:/usr/local/bin:/usr/bin:~/.local/bin:... (two user-owned dirs ahead of /usr/bin). SECURITY.md:24 claims 'Untrusted binary substitution' protection but only lists oppacrypt-cli, cryptomator and the policy path.
```

**Exploit or failure scenario.** 1) A process running as the desktop user (e.g. a malicious npm/pip postinstall or a compromised dev tool) drops an executable named `pkexec` into ~/.local/share/mise/shims/ (on PATH before /usr/bin in the shell's environment). 2) On the next 'Open' the plugin starts that file with the argv above and writes the vault password to its stdin. 3) The fake pkexec saves the password, shows a look-alike polkit dialog to harvest the administrator password, then execs the real /usr/bin/pkexec with the same argv and stdin so the vault opens normally and nothing looks wrong. Result: vault password plus admin (sudo) password, i.e. root. Same mechanism with a fake `sh` intercepts the labels/vaults.json payload (low value) and a fake `xdg-open` runs on every 'Open folder'.

**Fix.** Every helper is started by absolute path under `/usr/bin` through constants in `lib/Model.js` / `lib/Cryptomator.js`, including the tools inside the save scripts. `omarchy-notification-send` stays a PATH lookup on purpose (vault names only). `SECURITY.md` lists the helpers. Regression test: `tests/audit_exec.test.js` fails on any new bare program name.

**Status:** Fixed in `3ab4d8d`

### [LOW] DEPS-002 — oppacrypt-cli setup command pins the installer by commit and SHA-256, but the root-installed binary is only checked against SHA256SUMS from the same mutable release; attestation check is opt-in
- **Location:** `lib/Model.js:11`, `README.md:58-64`
- **CWE / OWASP:** CWE-494 / A08:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Compromise of the separate oppacrypt-cli release (out of scope repo); only affects new installs. The pinned installer and HTTPS already stop network attackers and corruption.
- **Verifier:** Confirmed: the setup command pins install.sh by commit + SHA-256 (hash matches), but install.sh verifies the binary only against SHA256SUMS from the same oppacrypt-cli release (attestation opt-in), and that release is not immutable. Needs compromise of the separate CLI repo.

**Evidence**

```text
lib/Model.js:11 INSTALL_COMMAND = '(cd "$(mktemp -d)" && curl -fsSLo install.sh https://raw.githubusercontent.com/hexawulf/oppacrypt-cli/a893638f.../install.sh && echo "a6cebdf8...b5f194  install.sh" | sha256sum -c - && OPPACRYPT_POLKIT=1 sh install.sh --version 0.6.2)'. Verified: installer at that commit matches the pinned hash (install.sh: OK). install.sh:267-311 downloads ${base}/v${version}/SHA256SUMS and the binary from the same GitHub release and compares them; install.sh:318 `gh attestation verify` only when OPPACRYPT_VERIFY_ATTESTATION=1. `gh api repos/hexawulf/oppacrypt-cli/releases/tags/v0.6.2` -> "immutable": false.
```

**Exploit or failure scenario.** An attacker who obtains contents:write on the oppacrypt-cli repo (leaked PAT, compromised maintainer session) replaces the v0.6.2 release assets oppacrypt-cli-linux-amd64 and SHA256SUMS together (releases are not immutable). Every new user who copies the setup-card command gets a binary that passes the SHA256SUMS check and is installed root-owned to /usr/local/bin and run as root through pkexec. The pinned installer hash does not cover the binary.

**Fix.** Recommended: Either add the per-arch binary SHA-256 to the install command (e.g. pass --sha256 <hash> or OPPACRYPT_SHA256) so the hash comes from this repo, or make attestation verification the default in the command (OPPACRYPT_VERIFY_ATTESTATION=1, which needs gh), and enable immutable releases on hexawulf/oppacrypt-cli (Settings -> Releases) so assets cannot be swapped after publish.

**Status:** Fixed in 1.3.1 (GHSA-4fc3-2c39-836h): the setup command pins the SHA-256 of the binary for each CPU, and the installer refuses to install the polkit policy without such a pin or the build attestation. Immutable releases on oppacrypt-cli enabled 2026-12-21 (new releases only)

### [LOW] AUTHZ-001 — IPC closeVault/closeAll lets a same-user process hold the service busy and starve close-on-lock with no notification
- **Location:** `Panel.qml:126-142`, `Service.qml:319-331`, `Service.qml:417-437`, `Service.qml:1229-1267`, `Service.qml:856-874`
- **CWE / OWASP:** CWE-667 / A04:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Attacker code runs as the desktop user (can reach the omarchy-shell IPC socket). Such a process can already read an open vault (accepted in SECURITY.md) and could also simply set closeOnLock=false in shell.json or edit the user-writable plugin QML, so the gain is only that the documented 'close or notify by name' guarantee fails silently. Affects released main (1.2.1) too: identical Panel.qml IPC (L125-140) and Service.qml _statusDeferredWork (L273-285).
- **Verifier:** Reproduced deterministically. Lock close runs only from _statusDeferredWork when !busy, and privProc.ended() for a plain 'close' only re-runs status, so a same-user IPC closeVault loop that wins the race each round starves it with no notice. Only helps a same-user process (which can already read the open vault or flip closeOnLock in shell.json), so low is the ceiling. Related to but distinct from LOGIC-001 (different starving condition: busy vs _refreshAgain); one fix (service pending lock close from ended() and before _refreshAgain) addresses both.

**Evidence**

```text
Panel.qml:132  function closeVault(name: string): void {
  if (root.service && typeof name === "string" && name !== "") { root.service.closeVault(name) } }

Service.qml:326  if (_lockClosePending && !busy) {   // close-on-lock runs only if no op is in flight
    _lockClosePending = false
    _lockCheckFailed = statusError !== ""
    closeAllOwnedVaults(true)
  }

Service.qml:427  busy = true; activeOp = "close"   // set by every IPC closeVault, any target
Service.qml:1267 root.refreshStatus()                // end of that op only re-arms another status run
```

**Exploit or failure scenario.** 1) User enables closeOnLock and has vault 'keys' open. 2) A hostile process running as the user loops `omarchy-shell hexawulf.oppacrypt closeVault zz` (a bogus name; close is polkit allow_active=yes, so no prompt). 3) Screen locks: handleSessionLockedChanged sets _lockClosePending and starts a status run. 4) Whenever a status run ends, an attacker close is in flight (busy=true), so _statusDeferredWork skips closeAllOwnedVaults; when the attacker's pkexec close ends, ended() only starts another status run, and the next queued IPC call makes busy true again before it ends. 5) For as long as the loop runs, 'keys' is never closed, and because closeAllOwnedVaults never runs, no 'could not close' notification is raised and _lockCheckFailed is never set. Reproduced in the project's QML harness ((audit workspace)): 5 rounds, close attempts ["zz" x5], 'keys' never targeted, notificationRequested emitted 0 times; once the loop stops, 'keys' is closed. In the live shell the attacker must win an event-loop race each round (IPC request queued before the status process exits), which a continuous stream of IPC calls makes likely.

**Fix.** `closeVault` and `closeAllOwnedVaults(false)` refuse while the session is locked (nobody can use the panel there, so such calls come over IPC). Regression test: `tests/qml/tst_lock_hardening.qml`.

**Status:** Fixed in `86897cf`

### [LOW] INJECTION-001 — Size-cap probe uses lstat semantics: a symlinked vaults.json / cryptomator.json / Cryptomator settings.json bypasses the 64 KiB / 256 KiB read caps
- **Location:** `FileSizeProbe.qml:19-24`, `Service.qml:224-236`, `CryptomatorBackend.qml:214-226, 234-245, 270-283, 655-664`, `FileSizeProbe.qml:19-37`, `CryptomatorBackend.qml:215-244`, `CryptomatorBackend.qml:271-282`, `CryptomatorBackend.qml:655-664`
- **CWE / OWASP:** CWE-59 / A04:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes · **Merged:** INJECTION-001, LOGIC-004
- **Preconditions:** Attacker can write the user's config files (same-user process, or synced/shared config dir that preserves symlinks). Impact is availability of the user's own desktop shell only; no privilege change, no secret exposure. SECURITY.md claims every read first stats the file and refuses it when it exceeds the cap, which this defeats.
- **Verifier:** Same root cause: FileSizeProbe runs `stat -c %s` (lstat semantics) and FileView then follows the symlink; plus stat-then-read TOCTOU. Availability of the user's own shell only; needs write access to the config dir (same user or a synced dir that keeps symlinks). Non-regular targets (/dev/zero) are refused by FileView, so only large regular files work; LOGIC-004's 'unbounded /dev/zero or FIFO read' is not reproduced (FileView loadFailed error 4).

**Evidence**

```text
FileSizeProbe.qml:22  statProc.command = ["/usr/bin/stat", "-c", "%s", path]   // no -L: GNU stat reports the size of the symlink itself
Service.qml:225  vaultsProbe.probe(configPath, function(size) { if (size > Model.MAX_VAULTS_BYTES) {...return} vaultsFileView.path = configPath })   // FileView (QFile) follows the link and reads the whole target
PoC ((audit workspace)): `stat -c %s big-link.json` -> 87; real Quickshell FileView on the same path -> FILEVIEW_LOADED_BYTES=268435456, peak RSS ~736 MB. FileView refuses non-regular targets (/dev/zero, FIFO -> 'Not a file'), so only large regular files work.
```

**Exploit or failure scenario.** 1) A same-user process (or a config-sync tool that restores symlinks) replaces ${XDG_CONFIG_HOME:-~/.config}/oppacrypt/vaults.json (or cryptomator.json, or ~/.config/Cryptomator/settings.json, which is watched and re-read on change) with a symlink to any large regular file the user can read, e.g. a multi-GB VeraCrypt container or video: `ln -sf ~/Videos/big.mkv ~/.config/oppacrypt/vaults.json`. 2) On the next panel open / settings change the probe reports the symlink length (< 100 bytes), passes the cap check, and FileView reads the full target into the shell process as a QString (2x the file size). 3) The whole omarchy-shell (bar, panels, notifications) stalls or is OOM-killed. A 256 MiB target was verified to load fully (~736 MB RSS). The text-level check in parseVaultsJson only runs after the full read. TOCTOU (swapping a small file for a big one between stat and read) is also possible but needs a race; the symlink is deterministic. Affects released main 1.2.1 too (FileSizeProbe.qml and the probe call sites are unchanged; git show main:FileSizeProbe.qml).

**Fix.** The size probe runs `stat -L`, so a symlink is measured by its target. Regression test: `tests/qml/tst_service.qml` (argv assertion); real `stat` checked by hand (link 54 bytes, target 300000).

**Status:** Fixed in `b5434f6`

### [LOW] INJECTION-002 — Quadratic regex /\/+$/ in path helpers lets a crafted Cryptomator settings.json freeze the shell GUI thread ~1.3 s per recompute
- **Location:** `lib/Cryptomator.js:74-78, 93-99, 190, 210, 467`, `lib/Model.js:120-123`, `CryptomatorBackend.qml:183-196`
- **CWE / OWASP:** CWE-1333 / A04:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Write access to the user's Cryptomator settings.json (same user / synced config) and the Cryptomator binary present. Availability only, own session.
- **Verifier:** Reproduced: /\/+$/ on slash runs not at the end is quadratic; a 254 KB settings.json within all caps costs ~1.3 s per parse and per mergeRows on the GUI thread, and recomputeRows runs on many tray/mount signals. Own-session availability only; needs write to ~/.config/Cryptomator (same user or synced config).

**Evidence**

```text
lib/Cryptomator.js:76  var trimmed = p.replace(/\/+$/, "");   // normalizePath
lib/Cryptomator.js:95  var trimmed = p.replace(/\/+$/, "");   // lastPathSegment
lib/Model.js:122       var trimmed = vaultPath.replace(/\/+$/, "");   // deriveVaultName
A run of N slashes NOT at the end makes the backtracking engine retry from every start position: O(N^2). Within the caps (path <= 4096 bytes, settings <= 256 KiB, 62 entries) PoC (audit workspace) -> 'settings.json 254703 ok true 62 parse 1288ms mergeRows 1290ms'; vaults.json within 64 KiB (15 entries) -> mergeRows 153 ms. Single 4095-byte path: 10 ms (benign paths: <1 ms).
```

**Exploit or failure scenario.** A same-user process (or a synced ~/.config/Cryptomator) writes settings.json with 62 entries like {"id":"idNN","path":"/" + "/".repeat(4080) + "vNN"}. All entries pass validation (absolute, no '..', <= 4096 bytes, file 254 KB < 256 KiB cap). parseSettingsJson costs ~1.3 s and Cryptomator.mergeRows ~1.3 s on the QML engine thread; CryptomatorBackend.recomputeRows() runs on every tray-menu signal (_onMenuStructureChanged is wired to ~10 signals per menu entry), mount refresh, label load and watched settings change, so the bar/panels/notifications of the whole shell stutter or hang for seconds repeatedly while Cryptomator's tray menu is alive. Measured in Node/V8; QML's V4 uses a backtracking (Yarr) engine with the same complexity. Affects released main 1.2.1 (lib/Cryptomator.js and deriveVaultName unchanged).

**Fix.** A linear helper replaces `/\/+$/` in every path helper. Regression test: `tests/audit_input.test.js` (3.6 s before, a few ms after).

**Status:** Fixed in `8fe95a1`

### [LOW] INJECTION-003 — Untrusted names used as keys of plain {} maps: vault names like 'constructor'/'toString' hide open vaults and make the panel pass `--name Object` to the root CLI
- **Location:** `lib/Model.js:537-567, 597-600`, `lib/Cryptomator.js:180-214, 424-440`, `components/VaultPanelContent.qml:125, 591`
- **CWE / OWASP:** CWE-1321 / A08:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** A vault file or Cryptomator id whose name equals an Object.prototype member; the name regexes ([A-Za-z0-9][A-Za-z0-9_-]{0,63} and [A-Za-z0-9_-]{1,64}) allow them. Impact is wrong UI state and a wrong --name argument, not code execution.
- **Verifier:** Reproduced: plain {} lookup maps resolve Object.prototype members. Effects are wrong UI state, hidden untracked open vaults and a wrong --name to the root CLI (strict mode still applies); no escalation. closeOnLock uses openVaults, not rows, so lock closing is unaffected.

**Evidence**

```text
lib/Model.js:536-541  var openByName = {}; ... openByName[openList[i].name] = openList[i];
lib/Model.js:554      var live = openByVault[cfg.path] || (st && st.name ? openByName[st.name] : null);   // openByName['constructor'] === Object (inherited)
lib/Model.js:556      var name = (live && live.name) || (st && st.name) || derived;                    // Object.name === 'Object'
lib/Model.js:599      if (matchedOpen[ov.name]) continue;                                               // matchedOpen['toString'] is truthy
lib/Cryptomator.js:188/213  if (seenIds[item.id] === true) continue; ... seenIds[item.id] = true;          // '__proto__' never dedupes
PoC (audit workspace) untracked open vault named toString/constructor/valueOf/hasOwnProperty -> rows shown=0 (normal name -> 1); configured closed /home/u/constructor.hc -> row.name="Object", label "Object", open argv ["pkexec","/usr/local/bin/oppacrypt-cli","open","--password-fd","0","--name","Object","/home/u/constructor.hc"]; settings.json with two id "__proto__" entries -> both accepted. Same output against main (ev-proto-main.log).
```

**Exploit or failure scenario.** (a) A vault file named constructor.hc (e.g. handed over on removable media / shared folder) is added; the CLI's status reports name 'constructor'; mergeRows resolves it through the inherited Object.prototype.constructor and shows the row as 'Object'; clicking Open sends `--name Object` to the root CLI, so it mounts at ~/Oppacrypt/Object (wrong mountpoint, and it collides with / blocks a real Object.hc vault). (b) Any vault opened outside the list (CLI directly, or by another user) whose name is toString, valueOf, constructor, hasOwnProperty, isPrototypeOf, propertyIsEnumerable or toLocaleString is silently dropped from the panel (no row, no Close/Add), while the bar counter still says it is open. (c) In Cryptomator settings.json, duplicate ids '__proto__' bypass the seenIds de-duplication, so two rows share one id and actions on the second act on the first. No privilege escalation: the CLI still enforces strict mode and closeOnLock uses openVaults (not rows), so lock-time closing is unaffected. Affects released main 1.2.1 (mergeRows and parseSettingsJson unchanged).

**Fix.** Maps keyed by untrusted names use `Object.create(null)`; the Cryptomator label lookup checks for an own property. Regression tests: `tests/audit_input.test.js`.

**Status:** Fixed in `bf3f9b7`

### [LOW] LOGIC-003 — A stopped probe process answers the next caller: existence check reports 'missing' and size probe reports 'unknown size'
- **Location:** `Service.qml:818-827`, `Service.qml:1184-1191`, `FileSizeProbe.qml:19-44`
- **CWE / OWASP:** CWE-362 / A04:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Two requests on the same helper while the first process is still running (slow test/stat, or bursts of change events). Same-user or synced-file writer for the size-cap effect.
- **Verifier:** Reproduced with real Quickshell 0.3.2, with one correction: exited(15) of a stopped Process is delivered asynchronously (after the assigning statement returns), not synchronously; because checkPathExists and FileSizeProbe.probe install the new callback before stopping the old run, the stale exit still reaches the new caller and the new run's real result is dropped. Effects as claimed: an existing create target can be reported missing (CLI O_EXCL is then the only guard) and an overlapping probe yields -1 (cap skipped). The repo's stub Process never emits exited on running=false, so tests cannot see it.

**Evidence**

```text
function checkPathExists(path, callback) {
  ...
  _existsCallback = callback                       // new callback stored first
  if (existsProc.running) existsProc.running = false  // real Quickshell emits exited(15) synchronously here
  existsProc.command = ["test", "-e", path]
  existsProc.launch()
}
Job { id: existsProc; onExited: function(exitCode) { var cb = root._existsCallback; root._existsCallback = null; if (typeof cb === "function") cb(exitCode === 0) } }

// FileSizeProbe.qml
function probe(path, callback) {
  _callback = callback
  if (statProc.running) statProc.running = false   // exited(15) -> _finish(15) -> NEW callback(-1)
  ...
}
```

**Exploit or failure scenario.** Real Quickshell emits Process.exited(15, CrashExit) synchronously when running is set to false on a started process (verified with /usr/sbin/qs offscreen, (audit workspace)). Both helpers store the new callback before stopping the old run, so the stopped run's exit is delivered to the NEW caller and the new run's real result is later discarded (callback already null). Verified with the real Service in Quickshell ((audit workspace), log (audit workspace)): checkPathExists('/mnt/slow/a.vc') with a slow test(1), then checkPathExists('/etc/passwd') 300 ms later -> the /etc/passwd callback got exists=false at t=305 ms. Effects: (1) Create form: submit path A (slow check), Escape (onVisibleChanged resets checkingPath), reopen Create, submit path B that already exists -> B is reported as missing, validateCreateForm passes and pkexec create runs on an existing file; only oppacrypt-cli's own O_EXCL refusal (separate repo) prevents an overwrite. (2) FileSizeProbe: two overlapping probes on one instance (e.g. burst of fileChanged events on Cryptomator settings.json, or two quick loadVaultsConfig calls) give the second caller size -1, which every caller treats as 'unknown, load the FileView' - the 64/256 KiB pre-read cap is skipped for that load. The project's stub Process (tests/qml/imports/Quickshell/Io/Process.qml onRunningChanged) does not emit exited on running=false, so the test suite cannot see this.

**Fix.** Each path check and size probe runs in a process object of its own; a replaced run is stopped, its callback dropped and its late exit ignored. Regression tests: `tests/qml/tst_probes.qml`.

**Status:** Fixed in `efe81e9`, `587394b`, `36fc976` (Qt 6.4 follow-up)

### [LOW] LOGIC-005 — Cryptomator close-on-lock decides from a stale mount list; a vault unlocked outside the plugin stays open without notification
- **Location:** `CryptomatorBackend.qml:468-493`, `CryptomatorBackend.qml:171-181`, `lib/Cryptomator.js:445-446`, `Service.qml:861-862`
- **CWE / OWASP:** CWE-367 / A04:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** closeOnLock enabled; Cryptomator tray item absent or ambiguous; vault unlocked after the plugin last read mountinfo.
- **Verifier:** Confirmed by code and Node: lockAllOpen(true) decides from the rows of the last mountinfo read and does not refresh mounts; without a usable tray, a vault unlocked after the last read is 'locked'/isOpen=false, so the post-lock check (which would re-read mountinfo) is never armed and no notice is sent. Mitigation in some cases: a settings.json change re-reads mountinfo only when mounts is empty.

**Evidence**

```text
function lockAllOpen(forLock) {
  ...
  let currentRows = rows.slice(0)          // rows built from the last mountinfo read
  for (...) { if (!r || !r.isOpen) continue; hadOpen = true; ... }
  if (forLock === true && hadOpen) { ...; lockCheckTimer.restart(); return { attempted, waiting: true } }
  return { attempted: attempted, waiting: false }   // no post-lock check, no notice
}
// lib/Cryptomator.js mergeRows: if (!usable) { rowState = mountedPath !== "" ? "open-nolock" : "locked" }
```

**Exploit or failure scenario.** Failure scenario: Cryptomator runs without a usable tray item (tray icon off, no SNI, or two items with the id org.cryptomator.Cryptomator - which any same-user process can register). In that mode row state comes only from `mounts`, and /proc/self/mountinfo is re-read only on panel open, settings load or a tray-menu change - none happens when the vault is unlocked in Cryptomator's own window. The user opens the panel once (vault locked), closes it, unlocks the vault in Cryptomator, then locks the screen with closeOnLock on. lockAllOpen(true) sees isOpen=false, returns waiting:false, the 5 s post-lock check (which would re-read mountinfo and name the vault) is never started, and no notification is sent; the vault stays mounted behind the lock screen. Reproduced: (audit workspace), log (audit workspace) rowState=locked, notes=[], lockCheckPending=false; one on-demand mountinfo read immediately shows open-nolock. In this mode the plugin cannot lock Cryptomator anyway, but SECURITY.md promises a notification that names a vault left readable behind the lock screen.

**Fix.** Without a usable tray the post-lock check always runs; it re-reads mountinfo and reports every mounted vault. Regression test: `tests/qml/tst_cryptomator_backend.qml`.

**Status:** Fixed in `4f8479f`

### [LOW] LOGGING-001 — Close-on-lock failure warning is a 5-second low-urgency toast that expires behind the lock screen
- **Location:** `Panel.qml:57-75`, `Service.qml:542-551`, `SECURITY.md:49`, `README.md:112`
- **CWE / OWASP:** CWE-223 / A09:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** closeOnLock is on, and a vault could not be closed or locked at lock time (file in use, tray icon off, status check failed). The Omarchy shell is the notification server (the default). The bar icon still shows the open state, so the user can still notice if they look for it.
- **Verifier:** Confirmed against the installed Omarchy receiver: omarchy-notification-send defaults urgency=low, the notifications Service gives Low toasts 5000 ms (0 = persistent only for Critical), and nothing in plugins/notifications reacts to the session lock, so a lock-time notice can expire behind the WlSessionLock; it remains in history and the bar icon still shows open.

**Evidence**

```text
Panel.qml:69-73
  Quickshell.execDetached([
    "omarchy-notification-send",
    Model.neutralizeMarkup(strings.t("notify.lockFailedTitle")),
    Model.neutralizeMarkup(strings.t("notify.lockFailedBody").arg(names))
  ])
(no -u/--urgency, no --sticky). The same call at Panel.qml:62-66 sends the 'could not check which vaults are open' notice.

Receiver (Omarchy shell, not this repo): /usr/bin/omarchy-notification-send defaults urgency="low", expire_timeout=-1. In the shell's notifications Service.qml:161-171, lowDuration = 5000 and durationFor() returns 5000 ms for Low (0 = wait only for Critical). Toast.qml:166-175 counts the time down with a plain QML Timer that pauses only while the deck is expanded; nothing in plugins/notifications checks the session lock. The lock itself is a WlSessionLock (plugins/lock/Service.qml:492), so no toast is visible while locked.
```

**Exploit or failure scenario.** 1. The user enables closeOnLock and keeps a vault open. A terminal or editor still has a file open inside ~/Oppacrypt/<name>, or Cryptomator's tray icon is off.
2. The user locks the screen and walks away. Service.handleSessionLockedChanged runs close-all: the CLI returns exit 4 (busy), or the Cryptomator vault is still mounted when the 5 s post-lock check runs. _maybeEmitLockNotice() fires notificationRequested(), and the panel sends 'Still open after the screen lock: <name>'.
3. The toast arrives while WlSessionLock covers the screen. Its 5 s low-urgency timer runs out before anyone can see it, so it goes straight to the notification history.
4. The user comes back, sees no warning and thinks closeOnLock worked. The decrypted vault stayed readable to every process under the user's UID for the whole lock period. SECURITY.md:49 and README.md:112 say that this notification is how the user finds out.

**Fix.** Both lock-time warnings are sent with `-u critical`; Omarchy keeps such a card until it is dismissed. Regression assertions in `tests/qml/tst_audit.qml` and `tests/qml/tst_cryptomator_backend.qml`.

**Status:** Fixed in `730228b`

### [LOW] LOGGING-002 — Close-on-lock does nothing for open Oppacrypt vaults when the CLI or policy check is not ready, and sends no notice
- **Location:** `Service.qml:856-875`, `Service.qml:283-284`, `Service.qml:439-462`
- **CWE / OWASP:** CWE-778 / A09:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** closeOnLock is on, a vault is mounted, and cliFound is false or setupInfo.needed is true at lock time. This is uncommon, but it can happen without any attacker.
- **Verifier:** Reproduced: when cliFound is false or setupInfo.needed at lock time, handleSessionLockedChanged sets _lockOppacryptDone=true and never sets _lockCheckFailed, so no close and no notice although openVaults/openCount still show a mounted vault.

**Evidence**

```text
Service.qml:859-863
  let oppActive = cliFound && !setupInfo.needed
  _lockOppacryptDone = !oppActive
  ...
  if (oppActive) { _lockClosePending = true; refreshStatus(); ... }
When oppActive is false, nothing sets _lockCheckFailed, so _maybeEmitLockNotice() never fires notificationRequested(). openVaults keeps its last-known contents (refreshStatus returns early at line 284), and openCount still counts those vaults.

Scratch probe (qmltestrunner with the repo's stub imports, (audit workspace)): closeOnLock=true, status reports vault 'keys' open (openCount=1), then `version` reports 0.6.1 (setupInfo.needed=true). After handleSessionLockedChanged(true): 'PROBE closeAttempts=0 notices=0 lockNotice="" lockCheckFailedNotice=false'.
```

**Exploit or failure scenario.** 1. The user has closeOnLock on and a vault mounted.
2. The setup check stops passing while the vault stays mounted. Examples: a plugin update raises MIN_CLI_VERSION; the user reinstalls the CLI or polkit policy; `oppacrypt-cli version` fails once during a panel-open probe (probeEnvironment runs on every panel open and sets cliFound=false on any non-zero exit).
3. The user locks the screen. No close is attempted. Unlike the status-failure path (Service.qml:328), the user gets no 'could not check which vaults are open' notice.
4. The vault stays decrypted behind the lock, and there is no record or warning. That is the exact case closeOnLock and the lock notice exist for.

**Fix.** When the CLI is installed (or a vault was seen open) but not ready, the lock sends the existing "could not check" notice. Regression tests: `tests/qml/tst_lock_hardening.qml`.

**Status:** Fixed in `86897cf`

### [LOW] LOGGING-003 — A revealed password can be copied to the Wayland primary selection by a mouse selection
- **Location:** `components/Field.qml:6-8`, `components/PasswordPrompt.qml:76-100`, `components/CreateForm.qml:255-290`
- **CWE / OWASP:** CWE-200 / A04:2021 · **Confidence:** likely · **Affects 1.2.1:** yes
- **Preconditions:** The user reveals the password and selects it with the mouse. The compositor supports primary selection (Hyprland does). Omarchy's clipboard history only watches the regular clipboard, so the selection is not saved to disk by default.
- **Verifier:** Confirmed: Field -> Omarchy Ui/TextField (Qt Quick Controls TextField, selectByMouse default true) switches echoMode to Normal when revealed, so mouse selection goes to the primary selection; additionally Ctrl+C/Ctrl+X copy the revealed password to the regular clipboard, which Omarchy's clipboard-history watcher captures because no x-kde-passwordManagerHint type is offered. Needs the user to reveal and select/copy.

**Evidence**

```text
PasswordPrompt.qml:80-81  password: true / revealed: root.revealed (toggle at :99). The Omarchy Ui/TextField maps this to echoMode: _masked ? TextInput.Password : TextInput.Normal and leaves Qt Quick Controls' selectByMouse at its default (true). Field.qml does not change it.
Qt qquicktextinput.cpp (6.10 branch), mouseReleaseEvent: `if (isMouse && QGuiApplication::clipboard()->supportsSelection()) { if (event->button() == Qt::LeftButton) d->copy(QClipboard::Selection);` and QQuickTextInputPrivate::copy() copies whenever m_echoMode == Normal. So the masked field is safe, and the revealed field is not.
```

**Exploit or failure scenario.** 1. The user clicks Show to check a long password, then drag-selects or double-clicks the text (for example to fix a typo).
2. Qt puts the selected password on the primary selection, which any focused Wayland client can read.
3. The panel wipe on close or lock clears the field, but not the primary selection. A later middle-click pastes the vault password into whatever has focus: a browser address bar, a chat window, or a terminal whose history is saved to disk. The selection also stays readable through wlr-data-control until something else is selected. SECURITY.md says passwords are never placed on the 'clipboard'.

**Fix.** Password fields (components/Field.qml) turn off mouse selection, ignore Copy, Cut and Select All, and drop any other selection, also while revealed. Regression test: `tests/qml/tst_password_field.qml`.

**Status:** Fixed in `6501b83`, `36fc976`, `225b999` (Qt 6.4 follow-ups)

### [LOW] CICD-001 — Workflow audit runs actionlint and zizmor from mutable Docker tags with old versions, so the required check gives weaker assurance than the local scan
- **Location:** `.github/workflows/ci.yml:125-129`
- **CWE / OWASP:** CWE-1357 / A08:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Image publisher compromise for the forged-pass case; the stale-version gap exists today.
- **Verifier:** Confirmed: ci.yml:128-129 pulls rhysd/actionlint:1.7.7 and ghcr.io/zizmorcore/zizmor:1.5.2 by tag, not digest, outside Dependabot's reach; the 'Workflow audit' check is required by protect-main. Impact limited to a forged/weak pass (read-only mount, no token).

**Evidence**

```text
docker run --rm -v "$PWD:/repo:ro" -w /repo rhysd/actionlint:1.7.7 -color
docker run --rm -v "$PWD:/repo:ro" -w /repo ghcr.io/zizmorcore/zizmor:1.5.2 --offline .github/workflows
```

**Exploit or failure scenario.** 1) The images are pulled by tag, not digest, and Dependabot does not track images inside run: steps, so they never update (local audit used actionlint 1.7.12 / zizmor 1.33.1; CI uses 1.7.7 / 1.5.2). zizmor 1.5.2 does not know setup-node's package-manager-cache default and passed release.yml on main, while 1.33.1 flags it - newer audits never reach the required 'Workflow audit' check. 2) If either tag were re-pushed by a compromised publisher, the container runs with the repo mounted read-only and no GITHUB_TOKEN in its environment (persist-credentials: false, contents: read), so the realistic impact is a forged pass of a required status check, not code or secret theft.

**Fix.** actionlint 1.7.12 and zizmor 1.33.1, pinned by image digest; both pass on this tree.

**Status:** Fixed in `08a1c84`

### [LOW] CICD-003 — Release gate is not at parity with CI: it can release any tagged commit without checking it is on main, and skips the lint job (manifest/symlink checks, qmllint)
- **Location:** `.github/workflows/release.yml:1-5, 15-69`, `.github/workflows/ci.yml:39-65`
- **CWE / OWASP:** CWE-1395 / A08:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Push access to tags (single admin today). Users install via `omarchy plugin add` (git clone of default branch), not from the release tarball, which limits the reach of a rogue release.
- **Verifier:** Confirmed: release gate (release.yml:15-69) has no ancestry-on-main check and lacks ci.yml's manifest/symlink validation and qmllint; tag ruleset restricts deletion/non_fast_forward/update but not creation, bypass list empty (so creation is open to anyone with write). Single-admin repo and git-clone install path limit reach.

**Evidence**

```text
on: push: tags: ["v*"]; gate runs version/CHANGELOG match, shellcheck, ./tests/run, contrast check, tarball - but not ci.yml's 'Validate manifest.json and plugin structure' (incl. `find . -type l` symlink check) or the qmllint step, and nothing like `git merge-base --is-ancestor "$GITHUB_SHA" origin/main`. Tag ruleset 'protect-release-tags' (refs/tags/v*) has rules deletion, non_fast_forward, update only - creation is not restricted. protect-main has a RepositoryRole admin bypass 'always'.
```

**Exploit or failure scenario.** Anyone able to push a tag (today only the single admin collaborator, or a stolen PAT/session with contents:write) can tag an unreviewed commit on any branch, e.g. one containing a symlink or a manifest change; the release gate passes because the unit/QML tests still pass, and the publish job produces an official GitHub release with a valid build-provenance attestation. The attestation proves 'built by this workflow from this tag', not 'reviewed and merged to main', so it gives no signal that the commit skipped the PR + required checks.

**Fix.** ci.yml is also a reusable workflow; the release runs it first, then checks that the tagged commit is on `main` (all six existing tags are), the version and the changelog. A targeted `zizmor: ignore[self-repository]` is on the one `uses: ./…` line, with the reason: actionlint 1.7.12 does not parse GitHub's new `$/` form yet.

**Status:** Fixed in `456ed43`; tag-creation ruleset added 2026-12-21 (admins may bypass)

### [INFO] SECRETS-003 — Unpushed commit message on integration/v1.3.0 contains an absolute operator home path
- **Location:** `(git commit message) 65db4f8 'docs: prepare 1.3.0 (manifest, changelog, README, SECURITY, screenshots)':commit body`
- **CWE / OWASP:** CWE-200 / A01:2021 · **Confidence:** confirmed · **Affects 1.2.1:** no
- **Preconditions:** Only if the branch is pushed with this commit unchanged. Released main (1.2.1) is not affected. No file content in any revision contains home paths, LAN IPs or internal hostnames (checked with git grep over all revs).
- **Verifier:** Confirmed: commit 65db4f8 body contains an absolute home path with the local user name; not on any remote branch; main's history has none. No file content in HEAD contains LAN IPs, internal hostnames or home paths.

**Evidence**

```text
git log --all --grep: 65db4f8 body: "... Old file backed up to /home/<user>/backups/oppacrypt-preview-1.2.0.png." (local username and backup directory layout). The commit is reachable from integration/v1.3.0, fix/v1.3.0-audit, fix/v1.3.0-review, wp/w4-docs; `git branch -r --contains 65db4f8` is empty, so it is not on GitHub yet.
```

**Exploit or failure scenario.** When integration/v1.3.0 is pushed or merged into main of the public repo, any GitHub reader sees the operator's local username and backup layout in the commit history. Low value alone, but it is the kind of internal detail the repo's own policy keeps out of public commits, and once pushed it cannot be removed without a history rewrite.

**Fix.** Recommended: Before the first push of integration/v1.3.0, the operator decides whether to reword this local, never-published commit (or squash-merge the release PR so the body is rewritten). Do not rewrite anything already on GitHub.

**Status:** Resolved 2026-12-21: the message was reworded before the branch was first pushed (same trees, authors and dates)

### [INFO] SECRETS-004 — .gitignore has no patterns for env, key or alternative vault container files
- **Location:** `.gitignore:1-8`
- **CWE / OWASP:** CWE-538 / A05:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Developer mistake only. Same on main (1.2.1) (identical .gitignore).
- **Verifier:** Confirmed: .gitignore lacks .env, key, *.hc/*.tc and *.cryptomator patterns; no such file in any revision. Hygiene only.

**Evidence**

```text
# Never commit vault files, build artifacts, or local test output
*.vc
*.tmp
node_modules/
coverage/
dist/
release/
tests/look/out/
.DS_Store
```

**Exploit or failure scenario.** A developer running the operator E2E (`E2E_VAULT_DIR` is any directory) or testing by hand inside the clone creates a vault container named *.hc / *.tc (common VeraCrypt extensions; the plugin accepts any file name) or keeps a local .env / key file there; `git add` of a directory would stage it and push it to the public repo. No such file exists today in any revision.

**Fix.** `.gitignore` covers `*.hc`, `*.tc`, `.env*`, `*.pem`, `*.key`, `*.p12` and SSH private keys.

**Status:** Fixed in `b0ba67b`

### [INFO] DEPS-003 — CI toolchain uses floating versions (apt packages unpinned, node-version "24")
- **Location:** `.github/workflows/ci.yml:24-38, 75-96`, `.github/workflows/release.yml:23-44`
- **CWE / OWASP:** CWE-1357 / A08:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** n/a
- **Verifier:** Confirmed: unpinned apt packages and node-version "24" in ci.yml/release.yml; reproducibility note, no exploit path (signed archive, shipped artefact is git archive).

**Evidence**

```text
sudo apt-get install -y --no-install-recommends jq shellcheck qt6-declarative-dev-tools ... (no versions); actions/setup-node ... with: node-version: "24"
```

**Exploit or failure scenario.** No direct exploit: apt packages come from the signed Ubuntu archive and Node from the actions/node-versions manifest over HTTPS. The effect is non-reproducible gates (a new Qt or shellcheck release can change lint/test results between a tag's CI run and its release gate). The release tarball is git archive output, so no CI tool ends up in the shipped artefact.

**Fix.** Recommended: Optional: pin node-version to an exact version (e.g. "24.x.y") and accept apt floating as the Ubuntu archive is signed. No action required.

**Status:** Not fixed: info, below the fix threshold (low). Kept as a recommendation.

### [INFO] AUTHZ-002 — An imitated Cryptomator tray item that reports 'locked' overrides mountinfo, hides a mounted vault and skips it at screen lock without notice
- **Location:** `lib/Cryptomator.js:451-472`, `CryptomatorBackend.qml:70-83`, `CryptomatorBackend.qml:468-493`
- **CWE / OWASP:** CWE-345 / A04:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Same-user process and no genuine Cryptomator tray item. SECURITY.md already accepts that an imitated tray item can 'display a wrong vault state (or fail to lock)'; this note records that it also suppresses the lock-time notification even when /proc/self/mountinfo contradicts the menu. Affects released main (1.2.1) too (lib/Cryptomator.js unchanged, same line).
- **Verifier:** Confirmed by code and Node: Cryptomator.mergeRows gives rowState 'locked' from a single tray item even when the expected fuse.fuse-nio-adapter mountpoint is mounted, so isOpen=false and lockAllOpen(true) never arms the post-lock check. SECURITY.md already accepts wrong state from an imitated tray; the extra effect is the lost lock-time notice. Same-user only -> info.

**Evidence**

```text
lib/Cryptomator.js:470  // Unless the menu says "locked", a mounted vault is open ...
  var isOpen = rowState === "open" || (rowState !== "locked" && mountedPath !== "");

CryptomatorBackend.qml:478  if (!r || !r.isOpen) continue   // lockAllOpen: not open -> not watched
CryptomatorBackend.qml:486  if (forLock === true && hadOpen) { ... lockCheckTimer.restart() }
```

**Exploit or failure scenario.** Precondition: Cryptomator runs with a vault unlocked (fuse.fuse-nio-adapter mount at the expected mountpoint) and no Cryptomator tray item is registered (tray icon disabled, or not yet registered). A same-user process registers a StatusNotifierItem with id org.cryptomator.Cryptomator whose menu has an entry '<vault name>' with one child. trayItemCount==1, so the plugin trusts it: mergeRows gives state 'locked', isOpen=false even though mountinfo shows the vault mounted (node check (audit workspace) 'state locked isOpen false'; without the fake: 'open-nolock isOpen true'). The bar shows no open vault, and at screen lock lockAllOpen skips it (hadOpen=false), so no post-lock check and no 'still open' notification. The vault stays mounted and readable behind the lock while the user believes it is locked.

**Fix.** Recommended: When the expected mountpoint is mounted as fuse.fuse-nio-adapter, treat the vault as open for counting and for the lock-time check regardless of the menu (e.g. in lockAllOpen watch every row with mountedPath !== "" and let _runPostLockCheck report it if still mounted), or show a distinct 'state disagrees' row; and extend SECURITY.md to say the notification can be lost.

**Status:** Not fixed: info, below the fix threshold (low). Kept as a recommendation.

### [INFO] AUTHZ-004 — IPC closeVault and close-all have no plugin-side ownership check and default to 'owned' when the uid is unknown; they rely on the CLI's owner/device check
- **Location:** `Panel.qml:132-136`, `lib/Model.js:414-422`, `Service.qml:449-455`, `lib/Model.js:565-570`
- **CWE / OWASP:** CWE-863 / A01:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Same-user process. Defence-in-depth note only. Affects released main (1.2.1) too.
- **Verifier:** Confirmed: Service.closeVault forwards any valid name or absolute path from IPC to pkexec close without checking openVaults/ownership; unknown uid treated as owned in closeAllOwnedVaults and mergeRows. No escalation (the same process can call pkexec close itself; CLI checks owner uid + device). Option injection impossible (name regex starts alnum, paths start '/').

**Evidence**

```text
Panel.qml:133  if (root.service && typeof name === "string" && name !== "") root.service.closeVault(name)
lib/Model.js:416 if (!isValidVaultName(target) && !isValidAbsolutePath(target)) throw ...
Service.qml:452 let owned = currentUid < 0 ? (ov.uid !== null) : (ov.uid === currentUid)
lib/Model.js:567 if (typeof currentUid === "number" && currentUid >= 0) { ownedByOther = ... }
```

**Exploit or failure scenario.** Any same-user process can call `omarchy-shell hexawulf.oppacrypt closeVault <name|/abs/path>`; the plugin forwards it to `pkexec oppacrypt-cli close <target>` without checking that the target is open, configured or owned (the UI's canClose rule is not applied). When `id -u` has not answered (currentUid < 0), close-all treats every vault with a recorded uid as owned and the rows offer Close for other users' vaults. The only barrier is the CLI's documented strict-mode check of the recorded owner uid and device source. No escalation follows: close is polkit allow_active=yes, so the same process can run `pkexec /usr/local/bin/oppacrypt-cli close <target>` directly with the same result. Option injection is not possible: targets must match ^[A-Za-z0-9] or start with '/'.

**Fix.** Recommended: In Service.closeVault accept only names present in openVaults with uid === currentUid (and currentUid >= 0), and make closeAllOwnedVaults/mergeRows treat an unknown uid as 'not owned' (fail closed) instead of 'owned'.

**Status:** Not fixed: info, below the fix threshold (low). Kept as a recommendation.

### [INFO] CRYPTO-001 — New vaults accept any non-empty password (1 character); the 12-character minimum is advisory only
- **Location:** `lib/Model.js:694-714`, `components/CreateForm.qml:25`, `components/CreateForm.qml:299-309`
- **CWE / OWASP:** CWE-521 / A07:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** User chooses a short password.
- **Verifier:** Confirmed: validateCreateForm only rejects empty, >128-byte and mismatched passwords; weakPassword is advisory (lib/Model.js:694-714, CreateForm.qml:25,299-309). Policy choice.

**Evidence**

```text
if (pwBytes === 0) { return { ok: false, errorKey: "validation.passwordEmpty", ... } }
if (pwBytes > MAX_PASSWORD_BYTES) { ... }
if (pw1 !== pw2) { ... passwordMismatch }
return { ok: true, ..., weakPassword: pw1.length < PASSWORD_ADVISORY_MIN_CHARS }
// CreateForm: '// Advisory length warning (never blocks creation).'
```

**Exploit or failure scenario.** A user creates a vault with a 1-4 character password; the form shows an italic advisory line and creates the volume. Anyone who later obtains the vault file (backup, sync, stolen disk) can brute-force such a password offline regardless of the KDF. Empty and mismatched passwords are correctly refused (validateCreateForm), passwords travel on stdin only, both fields are masked (echoMode Password via the kit TextField), and no randomness-dependent code uses Math.random (temp files use mktemp). This is a policy choice, listed for completeness.

**Fix.** Recommended: Optionally enforce a minimum (e.g. 8-12 characters) or require an explicit 'use a weak password' confirmation before submit; keep the 128-byte maximum.

**Status:** Not fixed: info, below the fix threshold (low). Kept as a recommendation.

### [INFO] LOGGING-004 — Vault paths and names go in argv of unprivileged helpers, which other local users can see in the process list
- **Location:** `lib/Model.js:433-441`, `lib/Model.js:461-469`, `Service.qml:283-297`, `Service.qml:896-902`, `Panel.qml:69-73`, `CryptomatorBackend.qml:553-556`
- **CWE / OWASP:** CWE-214 / A04:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** A multi-user host without hidepid on /proc. Passwords are never exposed. Paths for pkexec open/close/create must stay in argv unless the CLI (out of scope) accepts them on stdin.
- **Verifier:** Confirmed: buildStatusArgv puts every configured vault path in argv of the status wrapper every 3 s while the panel is open; notification argv carries labels. Visible to other local users without hidepid. Passwords never in argv.

**Evidence**

```text
buildStatusArgv pushes every configured vault path into argv: [timeout, ..., bash, -c, script, oppacrypt-status, /usr/local/bin/oppacrypt-cli, status, --json, <path1>, <path2>, ...]. panelRefreshTimer (interval 3000) re-runs it every 3 s while the panel is open. The lock notice puts vault names/labels in argv of omarchy-notification-send and busctl. Meanwhile the vaults.json and cryptomator.json writers deliberately send their payload on stdin because 'argv is visible in the process list' (CryptomatorBackend.qml:553-555). /proc on this test host is mounted without hidepid.
```

**Exploit or failure scenario.** On a shared machine, another local user runs `ps -eo args` or a /proc/*/cmdline loop. This user's vault file paths (for example /home/alice/private/taxes-2026.vc) show up every 3 s while the panel is open, and vault labels show up when the lock notice is sent. This reveals that encrypted containers exist and where they are, which defeats the stated reason for sending the config payload on stdin.

**Fix.** Recommended: Document in SECURITY.md that vault paths and names appear in process arguments, and recommend hidepid=invisible on multi-user hosts. Or ask the CLI to accept status paths on stdin (CLI repo, out of scope) and pass them there. Consider dropping the names from the notification argv, since the body can say 'N vaults' and the panel lists the names.

**Status:** Not fixed: info, below the fix threshold (low). Kept as a recommendation.

### [INFO] LOGGING-005 — The E2E canary scan proves less than its PASS line claims
- **Location:** `tests/e2e/canary-scan.sh:13-30`, `tests/e2e/run.sh:64-113`, `tests/e2e/test-launcher.sh:8-17`, `tests/e2e/e2e_harness.qml:49-66`
- **CWE / OWASP:** CWE-1068 / A09:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** The operator relies on run.sh as release evidence.
- **Verifier:** Confirmed: canary-scan.sh greps only the artifact dir for CANARY_PW, not the second password the harness uses, and the harness loads Service.qml only (no Panel notifications/UI); test-launcher.sh appends `env | sort` of the operator's environment to launcher-trace.log (0700 mktemp dir, removed on exit; copied into the 0700 ctrl dir by canary-scan.sh and removed too).

**Evidence**

```text
canary-scan.sh:17 prints 'PASS: 0 occurrences of canary password in all E2E artifacts (argv, env, logs, vaults.json, /run/oppacrypt state)'. It greps only $ARTIFACTS (quickshell.log, vaults.json, run-state.json, launcher-trace.log), and only for CANARY_PW. The second password the harness sends over stdin, "wrong-password-123" (e2e_harness.qml:55), is never scanned. The harness loads Service.qml only: Panel.qml (notifications), the UI and lastResult.detail/statusError are never written to an artifact, so the 'notifications' and UI channels that SECURITY.md lists are not covered. The positive control (lines 19-30) appends the canary to a copied file and greps again. That only shows grep works, not that each channel would capture a leak. test-launcher.sh:16 writes the operator's whole inherited environment (`env | sort`) into launcher-trace.log. The file is in a 0700 mktemp dir that is removed on exit.
```

**Exploit or failure scenario.** No attack. Suppose a regression puts the password in a notification body, in lastResult.detail (for example the CLI echoing input on a failed open), or leaks only the wrong-password attempt. The E2E run would still print PASS for 'logs'. The operator would trust that result in the release checklist.

**Fix.** Recommended: Scan for both passwords the harness uses. Make the harness write lastResult and statusError to an artifact after every step. Add a Panel-level check that records the omarchy-notification-send argv (the QML stubs can intercept execDetached). Change the PASS text to the channels that are really scanned. Have test-launcher.sh record only the env keys that matter (or an allowlist) instead of `env | sort`.

**Status:** Not fixed: info, below the fix threshold (low). Kept as a recommendation.

### [INFO] CICD-002 — zizmor cache-poisoning on release.yml setup-node: no cache is actually used (no package.json); set package-manager-cache: false explicitly
- **Location:** `.github/workflows/release.yml:23-25`, `.github/workflows/ci.yml:75-77`
- **CWE / OWASP:** CWE-349 / A08:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** A future package.json with a packageManager field.
- **Verifier:** Confirmed: no package.json/lockfile in HEAD or main, so setup-node's default package-manager-cache never activates; latent only.

**Evidence**

```text
- uses: actions/setup-node@8fccf151e3ba8038c300f83b40c8fd1e94f9c5ce # v7.2.0
  with:
    node-version: "24"
setup-node action.yml at that SHA: package-manager-cache: 'Set to false to disable automatic caching. By default, caching is enabled when either devEngines.packageManager or the top-level packageManager field in package.json specifies npm as the package manager.' default: true. `git ls-files` (HEAD and main): no package.json / lockfile. No actions/cache or cache: input anywhere in .github.
```

**Exploit or failure scenario.** None today: with no package.json the automatic npm cache is never restored or saved, so a PR run cannot seed a cache that the tag-triggered release would restore. It would become live if a package.json with packageManager: npm were added later; a pull_request run could then write a poisoned cache that the release gate restores.

**Fix.** `package-manager-cache: false` on both setup-node steps; zizmor 1.33.1 reports no findings.

**Status:** Fixed in `a1de136`

### [INFO] CICD-004 — release.yml gate misses qml6-module-qtquick-dialogs that 1.3.0 now needs: the v1.3.0 tag release will likely fail its QML tests
- **Location:** `.github/workflows/release.yml:26-44`, `.github/workflows/ci.yml:91`, `Service.qml:1145`, `FilePicker.qml:3`
- **CWE / OWASP:** CWE-1357 / A08:2021 · **Confidence:** likely · **Affects 1.2.1:** no
- **Preconditions:** Tagging 1.3.0 from this branch. Could not run the gate locally (this host has no apt/Ubuntu image), hence 'likely'.
- **Verifier:** Confirmed by diff: ci.yml gained qml6-module-qtquick-dialogs in both jobs on this branch, release.yml did not; Service.qml now instantiates FilePicker (import QtQuick.Dialogs) and tests load Service.qml with no Dialogs stub, so the v1.3.0 gate will very likely fail. Not runnable here (no Ubuntu runner). Release-availability defect only.

**Evidence**

```text
git diff main..HEAD -- .github: ci.yml gained `qml6-module-qtquick-dialogs` in both jobs; release.yml is unchanged and its apt list has no qml6-module-qtquick-dialogs. Service.qml:1145 instantiates `FilePicker {`, and FilePicker.qml:3 `import QtQuick.Dialogs`; tests/qml/imports has no QtQuick.Dialogs stub.
```

**Exploit or failure scenario.** Not a vulnerability: a release-availability defect. Pushing v1.3.0 runs the gate on ubuntu-24.04 without the Dialogs module, qmltestrunner cannot load Service.qml, the gate fails and nothing is published. The pressure to 'just get the release out' is when people weaken gates.

**Fix.** Recommended: Add `qml6-module-qtquick-dialogs` to the release.yml gate apt list (and ideally share one install step/script between ci.yml and release.yml).

**Status:** Deferred — not on `main`. Resolved by `456ed43` once `main` is merged into the 1.3.0 branch: the release gate then runs ci.yml, which already installs the module

### [INFO] CICD-005 — Repository hardening gaps: mutable releases, actions allow-list 'all' without required SHA pinning, 0-approval PR rule with admin bypass, no CODEOWNERS, install path tracks main HEAD not signed tags
- **Location:** `.github/workflows/release.yml:71-110`, `README.md:74-85`
- **CWE / OWASP:** CWE-1357 / A08:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Maintainer credential compromise.
- **Verifier:** Confirmed via read-only GitHub API: v1.2.1 release immutable=false; actions allowed_actions=all, sha_pinning_required=false; protect-main 0 approvals with admin bypass; no CODEOWNERS. Repository settings, not code.

**Evidence**

```text
gh api repos/hexawulf/oppacrypt/releases/tags/v1.2.1 -> immutable: false; actions/permissions -> allowed_actions: all, sha_pinning_required: false; protect-main: required_approving_review_count 0, bypass RepositoryRole(admin) always; no CODEOWNERS file in tree; README.md:77 `omarchy plugin add https://github.com/hexawulf/oppacrypt.git --enable` and omarchy-plugin-update does `git fetch origin HEAD` - users run default-branch HEAD, while SHA256SUMS + attestation + signed tag (v1.2.1 tag verified: true) cover only the release tarball.
```

**Exploit or failure scenario.** No direct exploit. Single-maintainer repo: the main protection is the maintainer's account. Release assets could be swapped after publish by a token with contents:write; a future workflow could reference a tag-pinned action without CI stopping it; and the provenance work on the tarball does not protect the git-clone install path most users take.

**Fix.** Recommended: Enable immutable releases; set Actions 'Require actions to be pinned to a full-length commit SHA' (sha_pinning_required) and restrict allowed actions to GitHub-owned + selected; optionally document verifying a signed tag (`git -C ~/.config/omarchy/plugins/hexawulf.oppacrypt verify-tag v1.x.y`) for cautious users. CODEOWNERS is optional for a one-person repo.

**Status:** Partly done 2026-12-21: immutable releases enabled on both repositories (new releases only). SHA-pinned actions allow-list and CODEOWNERS remain recommendations

### [INFO] VERIFY-001 — E2E test launcher's octest-* guard accepts any argv element, then runs the whole argv as root via sudo -n
- **Location:** `tests/e2e/test-launcher.sh:19-39`
- **CWE / OWASP:** CWE-183 / A05:2021 · **Confidence:** confirmed · **Affects 1.2.1:** yes
- **Preconditions:** Operator runs tests/e2e/run.sh with a cached sudo ticket or NOPASSWD; a bug in the harness argv. Not shipped; not reachable from the plugin.
- **Verifier:** New finding from gap review of tests/e2e scripts that use sudo.

**Evidence**

```text
ok_target=0
for a in "$@"; do
  case "$(basename "$a")" in
    octest-*) ok_target=1 ;;
  esac
done
...
exec sudo -n env -i PATH=/usr/bin "PKEXEC_UID=${UID_NOW}" "SUDO_UID=${UID_NOW}" "SUDO_GID=$(id -g)" "$@"
```

**Exploit or failure scenario.** No external attacker. The guard is meant to stop the operator-run E2E from touching real vaults, but it passes as soon as ANY argument's basename starts with 'octest-' and does not check argv[0] (the binary run as root), the subcommand, or that the vault path is under E2E_VAULT_DIR. A harness or Service regression that emits e.g. `<cli> open --name octest-x /home/<user>/real.vc` or `<cli> close <real-name> octest-...` would run as root with the operator's cached sudo ticket. Today Service.qml builds the argv from E2E_VAULT_PATH/E2E_VAULT_NAME, so the guard holds in practice.

**Fix.** Recommended: Make the guard positional: require "$1" == "$OPPACRYPT_CLI_BIN", "$2" in {open,close,create,status}, and for open/create require the last argument to be under "$E2E_VAULT_DIR" with basename octest-*; for close require the target to equal "$E2E_VAULT_NAME" or the octest vault path. Keep env -i.

**Status:** Not fixed: info, below the fix threshold (low). Kept as a recommendation.

## 5. Route / endpoint access matrix

There are no HTTP routes. The table lists every action the plugin can trigger and the checks that run before it.

| Action | Trigger | Privilege | Checks before the action | Notes |
|---|---|---|---|---|
| Panel open / close / toggle | UI, IPC | user | none needed | Closing the panel wipes every password field and drops a pending path check |
| Close one vault | UI, IPC `closeVault(name)` | root via `/usr/bin/pkexec` (no password in an active session) | name `^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$` or absolute path; one operation at a time; **refused while the session is locked** | The CLI checks owner uid and device (AUTHZ-004) |
| Close all owned vaults | UI, IPC `closeAll()` | root via pkexec | owned = uid matches; **refused while locked** | |
| Close on lock | session lock | root via pkexec | `closeOnLock` setting; fresh or last-known status; **runs before any repeated refresh**; notice if not ready | Critical notification if anything stays open |
| Open (unlock) vault | UI only | root via pkexec, `auth_admin` | absolute path, valid name, password 1..N bytes on stdin only; path and name captured at click time | Never reachable over IPC |
| Create vault | UI only | root via pkexec, `auth_admin` | absolute path, size `^\d+[MG]$`, fs `exfat`/`ext4`, matching passwords, path must not exist (**check dropped on cancel, close or lock**) | Never reachable over IPC |
| Status | timer while panel open, events | user | `timeout` + byte caps on stdout/stderr; 10 s service timeout | Paths as argv elements (LOGGING-004) |
| Save vaults.json / cryptomator.json | UI | user | payload on stdin; `mktemp`, mode 0600, atomic `mv`; never over a damaged file | Tools by absolute path |
| Cryptomator unlock / lock | UI | user | live menu re-read; only child 0 clicked after a child-count check | Fake tray item can mislead the state (AUTHZ-002) |
| Cryptomator open folder | UI | user | mountinfo re-read; only the expected `fuse.fuse-nio-adapter` mountpoint | `/usr/bin/xdg-open`, one argv element |
| Open folder after unlock | after open | user | mountpoint must be in the CLI's open list | `/usr/bin/xdg-open` |
| Copy setup command | UI | user | fixed text | `/usr/bin/wl-copy -- <text>` |

## 6. Dependency summary

There is no package manifest, so no vulnerable packages were found.

The supply chain consists of:
- **GitHub Actions:** SHA-pinned; the pins were checked against their tags.
- **CI tools:**
  - The workflow audit images are now pinned by digest (CICD-001).
  - The apt packages and the Node 24 line float (DEPS-003, info).
- **`oppacrypt-cli`:** the installer is pinned by commit and SHA-256. The binary is only checked against the release's own `SHA256SUMS` (DEPS-002; since 1.3.1 the setup command pins the binary too).

Nothing was upgraded.

## 7. Positive observations

Keep these. They are why no finding reached high:
- Passwords go only to the root CLI's stdin (`--password-fd 0`). They are cleared from the service as soon as the process starts. They never reach argv, environment, files, logs, notifications or IPC.
- No IPC method takes a password or can open, unlock or create a vault.
- Every argument to the root CLI is validated: names by a strict pattern, paths absolute, size and filesystem from a fixed set. No argument can start with `-`.
- Inline `sh -c` scripts take user data only as positional arguments and stdin; nothing is interpolated.
- All dynamic text is `Text.PlainText`. Strings are stripped of control and bidi characters and HTML-escaped before tooltips and notifications.
- Config files are size-probed before reading, validated key by key, written atomically with mode 0600, and never overwritten when damaged.
- The status read has byte caps and a timeout with KILL escalation (fixed in 1.2.1).
- No timer or process runs while the panel is closed (60-second idle check passes).
- CI: SHA-pinned actions, `contents: read` by default, `persist-credentials: false`, no `pull_request_target`, signed tags, build provenance attestation.

## 8. Recommendations beyond this PR

- **DEPS-002 (done in 1.3.1).** Ship the binary's SHA-256 with the plugin: an installer option in the next CLI release, passed by the setup command. Attestation by default would need a logged-in `gh`. Immutable releases on `oppacrypt-cli` are on since 2026-12-21.
- **AUTHZ-002.** Let `/proc/self/mountinfo` win over a tray item that says "locked" for a vault that is mounted, or at least arm the post-lock check whenever a mount exists.
- **LOGGING-004.** Pass the status paths on stdin, not argv, if the CLI can accept them that way. Otherwise other local users can see them in the process list.
- **LOGGING-005 / VERIFY-001.** Make the end-to-end canary scan look for the wrong-password canary and the notification and error text too. Make `test-launcher.sh` check argv[0], the subcommand, and that the vault path is under the test directory.
- **CRYPTO-001.** Consider a hard minimum password length (the 12-character advice is only a warning today).
- **CICD-005.**
  - Immutable releases: on since 2026-12-21.
  - Limit allowed actions to SHA-pinned ones.
  - Add a CODEOWNERS file.
  - Users install from the default branch, not from release tarballs, so keep `main` exactly at the released tag.
- **DEPS-003.** Pin the Node version in CI if reproducibility matters more than freshness.

## 9. Out-of-scope observations

- `oppacrypt-cli` is outside this audit. Its owner-uid and device checks on `close`, `O_NOFOLLOW` mountpoints and fsuid-bound file opens are what keep the IPC close path (AUTHZ-004) and the picker's path handling safe. Audit it on its own.
- `omarchy-notification-send` is part of Omarchy, not this plugin. The plugin relies on it to treat the body as text.

## Appendix A — Rejected findings

None. The verifier confirmed all 27 findings. It corrected two claims, which are recorded in the findings: the unbounded `/dev/zero` or FIFO read in the old LOGIC-004 does not hold (FileView refuses non-files), and the stale probe exit arrives asynchronously, not synchronously.

### Gaps the verifier examined (no further finding unless noted)

- Panel.qml IpcHandler: only open/close/toggle/closeVault(name)/closeAll; no IPC path reaches openVault/createVault or any password; settings injection (syncSettings) cannot set _privLauncher/cliPath/policyPath/_cmBinaryOverride (SECURITY.md claim verified).
- VaultPanelContent keyboard handling (PanelKeyCatcher blocked in password/add/create/cm-label modes; list keys a/n/r/o/N; Enter -> activateSelected uses row.canClose/canOpen): no bypass of form validation found. Related: PasswordPrompt hides (and wipes) while service.busy, so a same-user IPC closeVault loop can also block unlocking (DoS, same-user, covered by AUTHZ-001 class; no separate finding).
- i18n catalogs used with .arg(): en/de/zh-TW have no markup and identical %N placeholders (script check); all .arg() results go to PlainText (Text.PlainText) or through Model.neutralizeMarkup before tooltips/notifications. No finding.
- Rendering: every dynamic Text in components/*.qml is PlainText (textFormat PlainText); tooltips/buttons use neutralizeMarkup; tray menu text is only compared, never displayed. No finding.
- Picker URL<->path: Service._pathToFileUrl percent-encodes each segment; Model.fileUrlToPath accepts only file:// with empty/localhost host, strict decodeURIComponent (malformed or UTF-8-encoded surrogates -> invalid), rejects control/bidi chars, relative, over-long and document-portal paths; '..' segments are accepted but harmless (root CLI opens under the caller's fsuid; Cryptomator gets one argv element). _pickerResolve/_pickerOverride are QML-only test hooks, not IPC. Robustness note only: a lone UTF-16 surrogate in a typed path would make encodeURIComponent throw in _pickerOpenWithFolder and leave _pickerBusy true until the next lock; not reachable by keyboard/clipboard input, no finding.
- Picker and lock: handleSessionLockedChanged cancels a pending pick (_pickerFinish) but leaves the portal dialog open; a later accept is ignored (_pickerBusy false). UX only.
- CryptomatorRow / CryptomatorBackend actions: unlock/lock re-snapshot the live menu and only trigger child 0 after child-count checks; vault names equal to top-level entries (Quit, Lock All, Show) cannot match (0 children); showInApp/unlock fallback/openVaultPath/openNewVault launch /usr/bin/cryptomator with at most one absolute-path argv element; openFolder re-reads mountinfo and xdg-opens only the expected fuse.fuse-nio-adapter mountpoint. Only the PATH lookup of xdg-open (DEPS-001) applies.
- Argv option injection into the root CLI: buildOpenArgv/buildCloseArgv/buildCreateArgv/buildStatusArgv accept only names matching ^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$ or paths starting with '/', size ^\d+[MG]$, fs exfat|ext4; passwords only on stdin (privProc.onStarted). No finding.
- sh -c save scripts (Service.qml:272, CryptomatorBackend.qml:557): user data only in $1/$2 (absolute paths) and payload on stdin; no interpolation. Only the bare sh/mkdir/cat/chmod/mv lookup (DEPS-001).
- assets/build.sh and tests/look/run.sh: dev-only, operate on operator-supplied images / copies of /usr/share/omarchy in mktemp dirs; no secrets, no network, no sudo. No finding.
- tests/e2e scripts with sudo: run.sh uses mktemp -d workspaces and env -i; test-launcher.sh guard is weak -> VERIFY-001 (info); env dump covered by LOGGING-005.
- closeOnLock dependency on a bar-widget instance: lock state and settings reach the service only through Panel.qml (bar.sessionLocked, syncSettings); without a Panel the setting is not applied at all, so there is no silent half-state. No finding.
- Secrets/history: gitleaks result not re-run; git grep over HEAD for LAN IPs, internal hostnames, home paths and gmail addresses -> no hits; only the commit message in SECRETS-003.
- Project test suite re-run unchanged: tests/run rc=0, QML 125 passed ((audit workspace)); repo HEAD still integration/v1.3.0 @ 1466e8f, git status clean.

## Appendix B — Raw tool output summary

| Tool | Version | Target | Result |
|---|---|---|---|
| gitleaks | 8.28.0 | `git --log-opts=--all` (48 commits) | no leaks |
| gitleaks | 8.28.0 | `origin/main..security/audit-2026-12-21` | no leaks |
| trivy fs | 0.77.0 | repository (vuln, secret, misconfig) | nothing to scan / clean |
| shellcheck | 0.11.0 | `tests/run`, `assets/build.sh`, `tests/e2e/*.sh`, `tests/look/run.sh` | clean |
| actionlint | 1.7.12 | `.github/workflows` | clean (before and after) |
| zizmor | 1.33.1, offline | `.github/workflows` | before: 1 high (low confidence) cache-poisoning → CICD-002; after: no findings (1 targeted ignore, see CICD-003) |
| qmllint | Qt 6 | shipped QML | 10 known host-property warnings in `Panel.qml`, 0 unexpected |
| Node tests | `tests/run` | 40/40 before → 49/49 after | coverage lines 99.69 → 99.70, branches 96.53 → 97.03, functions 100 |
| QML tests | `tests/run` | 92/92 before → 114/114 after | |
| contrast check | `tests/look/contrast-check.py` | | PASS |
| real shell | `tests/e2e/real-shell.sh` | full Omarchy shell in a sandbox | widget answers after add, reload and restart |
| idle check | `tests/e2e/idle-check.sh` | 60 s with the panel closed | 0 timers, 0 child processes, 0 CLI calls |

25 tests were added (9 Node, 16 QML). Each code fix has at least one test that fails on the code before it, and the rest are controls that pass on both. The CI and `.gitignore` changes were checked with actionlint and zizmor instead. The failing and passing logs are kept with the audit's working files.
