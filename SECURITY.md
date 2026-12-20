# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| 1.0.x | :white_check_mark: |

## Reporting a Vulnerability

Please do **not** open public GitHub issues for security vulnerabilities.

Report vulnerabilities privately via GitHub Security Advisories (**Security → Advisories → Report a vulnerability**) or email `dev@0xwulf.dev` with reproduction steps, impact, and plugin + `oppacrypt-cli` versions.

## Threat Model

Oppacrypt runs inside Omarchy's unprivileged desktop shell (`omarchy-shell`) and delegates every privileged operation (`open`, `close`, `create`) to `/usr/local/bin/oppacrypt-cli` via `pkexec`.

### What polkit and the plugin protect against

- **Silent privilege escalation for mounting or creating vaults:** `dev.0xwulf.oppacrypt.open` and `dev.0xwulf.oppacrypt.create` require administrator authentication (`auth_admin`) on every invocation — credentials are not cached (`auth_admin`, not `auth_admin_keep`).
- **Root lending filesystem permissions to the desktop user:** `oppacrypt-cli` v0.6.0 detects `PKEXEC_UID` and runs in strict mode: only `open`, `close`, and `create` are permitted; paths must be absolute; mountpoints are fixed to `~/Oppacrypt/<name>` with `O_NOFOLLOW` and descriptor-bound `mount(2)`; vault files and creation parent directories are opened under the caller's own `fsuid`/`fsgid`/groups; and `close` verifies both the recorded owner `uid` and the mounted device source.
- **Untrusted binary substitution:** the CLI path `/usr/local/bin/oppacrypt-cli` and polkit policy path are read-only constants in `Service.qml` and cannot be overridden via `shell.json` settings or IPC.
- **Secret exposure via process listings or IPC:** passwords are piped exclusively on `stdin` (`--password-fd 0`), never placed in argv, environment variables, `vaults.json`, logs, notifications, clipboard, or IPC. No IPC method accepts a password or triggers `open` or `create`.
- **Untrusted text / markup injection:** all dynamic strings (vault labels, file paths, CLI `stderr`) are stripped of ASCII control characters and Unicode bidirectional overrides, displayed with `Text.PlainText`, and HTML-escaped before reaching Omarchy tooltips or notifications.
- **Passwords left in a form:** typed passwords are wiped from every field when the panel closes and when the screen locks, also before they were submitted.
- **Config and status bounds:** `vaults.json` is written atomically with mode `0600`, validated against strict size and key limits (64 KiB, 64 entries, 4096-byte paths, 64-character labels, known keys only), and never overwritten when damaged or unreadable. `status --json` output is capped at 256 KiB and validated field by field.

### What polkit and the plugin do NOT protect against

- **Malware or hostile processes running as your user while a vault is open:** once a vault is mounted under `~/Oppacrypt/<name>`, any process running under your UID can read and modify the decrypted files inside it. Close vaults when not in use, and consider enabling `closeOnLock`. A vault with open files cannot be closed and stays readable behind the lock screen; the plugin sends a notification that names it.
- **Compromised desktop shell or keylogger:** because the plugin runs inside the user's graphical session, a keylogger or another process able to inspect the session can capture passwords as you type them.
- **QML / JavaScript string memory retention:** JavaScript strings in Qt Quick/QML are immutable and garbage-collected; the plugin clears the input field and internal `_secret` property immediately on submit, failure, panel close, and screen lock, but QML cannot guarantee zeroing of previous string copies in process memory.
- **Lost passwords or ciphertext tampering:** VeraCrypt XTS provides confidentiality without tamper detection, and there is no password recovery mechanism. Keep checksummed backups of closed vault files.
