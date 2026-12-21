# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| 1.3.x | :white_check_mark: |
| < 1.3 | :x: |

## Reporting a Vulnerability

Please do **not** open public GitHub issues for security vulnerabilities.

Report vulnerabilities privately via GitHub Security Advisories (**Security → Advisories → Report a vulnerability**) or email `dev@0xwulf.dev` with reproduction steps, impact, and plugin + `oppacrypt-cli` versions.

## Threat Model

Oppacrypt runs inside Omarchy's unprivileged desktop shell (`omarchy-shell`). Privileged operations for VeraCrypt-compatible vaults (`open`, `close`, `create`) are delegated to `/usr/local/bin/oppacrypt-cli` via `pkexec`. Cryptomator desktop vaults run strictly unprivileged and never involve passwords or polkit.

### What polkit and the plugin protect against

- **Silent privilege escalation for mounting or creating vaults:** `dev.0xwulf.oppacrypt.open` and `dev.0xwulf.oppacrypt.create` require administrator authentication (`auth_admin`) on every invocation — credentials are not cached (`auth_admin`, not `auth_admin_keep`).
- **Root lending filesystem permissions to the desktop user:** `oppacrypt-cli` v0.6.0 detects `PKEXEC_UID` and runs in strict mode: only `open`, `close`, and `create` are permitted; paths must be absolute; mountpoints are fixed to `~/Oppacrypt/<name>` with `O_NOFOLLOW` and descriptor-bound `mount(2)`; vault files and creation parent directories are opened under the caller's own `fsuid`/`fsgid`/groups; and `close` verifies both the recorded owner `uid` and the mounted device source.
- **Untrusted binary substitution:** `/usr/local/bin/oppacrypt-cli`, `/usr/bin/cryptomator`, and the polkit policy path are fixed constants in code and cannot be overridden via `shell.json` settings or IPC. Every helper the plugin starts is named by absolute path and never looked up in `PATH` (which can hold user-writable folders): `/usr/bin/pkexec`, which receives the vault password on stdin, and `sh` (with the `mkdir`, `mktemp`, `cat`, `chmod`, `mv` and `rm` its save scripts call), `test`, `id`, `stat`, `timeout`, `bash`, `head`, `xdg-open` and `wl-copy`, all under `/usr/bin`. The panel's close-on-lock switch runs `/usr/bin/omarchy-bar set hexawulf.oppacrypt closeOnLock true|false --json` under `timeout`: a fixed argv with no user text, so Omarchy, not the plugin, writes `shell.json`. The one exception is `omarchy-notification-send`, which only ever receives vault names.
- **Secret exposure via process listings or IPC:** Oppacrypt vault passwords are piped exclusively on `stdin` (`--password-fd 0`), never placed in argv, environment variables, `vaults.json`, `cryptomator.json`, logs, notifications, clipboard, or IPC. No IPC method accepts a password or triggers `open`, `unlock`, or `create`.
- **Untrusted text / markup injection:** all dynamic strings (vault labels, Cryptomator display names, file paths, CLI `stderr`) are stripped of ASCII control characters and Unicode bidirectional overrides, displayed with `Text.PlainText`, and HTML-escaped before reaching Omarchy tooltips or notifications.
- **Passwords left in a form:** typed Oppacrypt passwords are wiped from every field when the panel closes and when the screen locks, also before they were submitted. A password field cannot be selected, copied or cut, also while it is revealed, so a password never reaches the clipboard or the primary selection.
- **Untrusted paths from the file picker:** the **Browse…** and **Open vault…** buttons open the desktop's file chooser portal through a `FileDialog`. Portal availability is probed with a single argv-only `busctl --user get-property` call at startup and again on each panel open while the portal is not known to be there (never while idle); while a pick is open, an argv-only `GetNameOwner` call every 5 seconds cancels the pick if the portal has gone; without a portal the buttons are hidden and a pick cancels instead of opening a dialog that would hang. A picked path is validated before any use — the Add and Create forms keep their existing path checks, and a Cryptomator pick must be absolute, local (document-portal paths are rejected) and end in `.cryptomator` — and is only ever passed as a single argv element to the fixed binary paths listed below.
- **Config and status bounds:** `vaults.json` and `cryptomator.json` are written atomically (temporary file with an unpredictable name in the same directory, mode `0600`, rename) with the labels payload passed on stdin, never in argv; they are validated against strict size and key limits (64 KiB, 64 entries, 64-character labels, known keys only), and never overwritten when damaged or unreadable. Every read of these files and of Cryptomator's `settings.json`, including watched reloads, is bounded by the read itself, not by a size check made before it: a small reader under `timeout` opens the file once, reads it only if that open descriptor is a regular file (never a FIFO, device or directory), and reads at most one byte over the size cap from it, so a file that grows, is replaced or changes type after any check is still never read past the cap. A file that cannot be read safely (not regular, open failed, timed out after 5 seconds) is reported as unreadable, never as empty, and never overwritten. Quickshell's `FileView` only watches these files for changes and never reads them. The two files still read by `FileView` are not user-writable: `/proc/self/mountinfo`, generated by the kernel, and the root-owned polkit policy file. `status --json` output is capped at 256 KiB (stderr at 4 KiB) and Cryptomator's `settings.json` at 256 KiB, both validated field by field. A status check that runs longer than 10 seconds is reported as an error and stopped: `TERM` to its process group, then `KILL` after 5 seconds; closing vaults on screen lock goes on with the last known state.

### Cryptomator integration boundary

- **No password, no root:** the plugin never prompts for, reads, stores, or passes a Cryptomator password, never invokes `pkexec` or root for Cryptomator, and never calls `cryptomator-cli`, `fusermount`, or Cryptomator's IPC socket. Passwords are entered solely in Cryptomator's own unlock window.
- **What the plugin reads:**
  - `~/.config/Cryptomator/settings.json` (fallback `~/.Cryptomator/settings.json`), read-only, capped at 256 KiB and 64 vaults, ignoring unknown keys.
  - `/proc/self/mountinfo` (on demand only), accepting exclusively `fuse.fuse-nio-adapter` mountpoints.
  - StatusNotifierItem menu entries published under `org.cryptomator.Cryptomator` via `Quickshell.Services.SystemTray`.
  - `${XDG_CONFIG_HOME:-$HOME/.config}/oppacrypt/cryptomator.json` for optional Oppacrypt-only display labels.
- **What the plugin starts:**
  - `test -x /usr/bin/cryptomator` at startup and panel open to check presence.
  - `["/usr/bin/cryptomator", "<vault-path>"]` detached (never through a shell), using only a validated path: either taken directly from the currently parsed `settings.json`, or picked in the system file picker and checked to be absolute, local (never a document-portal path) and to end in `.cryptomator`.
  - `["/usr/bin/cryptomator"]` with no argument (the **New vault…** button), detached, so vault creation happens in Cryptomator's own window.
  - `["xdg-open", "<mountpoint>"]` detached only after re-reading `/proc/self/mountinfo` and confirming the vault's own expected mountpoint is mounted as `fuse.fuse-nio-adapter`.
  - Tray actions re-query the live menu right before clicking and only click a submenu's first child (`childIndex === 0` after verifying 1 child for unlock or 2 children for lock); top-level entries (`Show`, `Preferences`, `Lock All`, `Quit`) and `Reveal` are never clicked.
- **Tray item imitation:** any process running as the same local user can register a StatusNotifierItem with id `org.cryptomator.Cryptomator`. Because no secret is ever sent over the tray interface, an imitated tray item can at most display a wrong vault state (or fail to lock); if two items advertise that id simultaneously, Oppacrypt treats the tray as unusable and falls back to `/proc/self/mountinfo`.

### What polkit and the plugin do NOT protect against

- **Malware or hostile processes running as your user while a vault is open:** once a vault is mounted under `~/Oppacrypt/<name>` or `~/.local/share/Cryptomator/mnt/<name>`, any process running under your UID can read and modify the decrypted files inside it. Close and lock vaults when not in use, and consider enabling `closeOnLock`. A vault with open files cannot be closed/locked and stays readable behind the lock screen; the plugin sends a notification that names it and stays on screen until dismissed.
- **Compromised desktop shell or keylogger:** because the plugin runs inside the user's graphical session, a keylogger or another process able to inspect the session can capture passwords as you type them.
- **QML / JavaScript string memory retention:** JavaScript strings in Qt Quick/QML are immutable and garbage-collected; the plugin clears the input field and internal `_secret` property immediately on submit, failure, panel close, and screen lock, but QML cannot guarantee zeroing of previous string copies in process memory.
- **Lost passwords or ciphertext tampering:** VeraCrypt XTS provides confidentiality without tamper detection, and there is no password recovery mechanism. Keep checksummed backups of closed vault files.
