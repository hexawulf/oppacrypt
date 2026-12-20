<p align="center">
  <img src="assets/oppacrypt-512.png" alt="Oppacrypt" width="160">
</p>

<h1 align="center">Oppacrypt</h1>

<p align="center">
  <strong>Encrypted VeraCrypt-compatible vaults in the Omarchy bar.</strong><br>
  A keyboard-driven bar widget and panel backed by <a href="https://github.com/hexawulf/oppacrypt-cli">oppacrypt-cli</a> and polkit.
</p>

---

## Preview

<p align="center">
  <img src="preview.png" alt="Oppacrypt panel in matte-black theme" width="420">
</p>

| Light theme (`catppuccin-latte`) | Unlock prompt | Create vault |
|---|---|---|
| ![Light list](docs/screenshots/list-light.png) | ![Password prompt](docs/screenshots/password-dark.png) | ![Create form](docs/screenshots/create-dark.png) |

## What it does

Oppacrypt is the desktop face for [`oppacrypt-cli`](https://github.com/hexawulf/oppacrypt-cli). All cryptography, device-mapper setup, and mounting stay in `oppacrypt-cli`; the plugin lists your vaults and invokes `oppacrypt-cli` through `pkexec` with a strict polkit policy.

- **Bar icon:** a teal (`#008F8B`) padlock drawn in native QML shapes — shackle closed when all vaults are closed, shackle clearly open when at least one vault is open.
- **Vault management:** list configured vaults, add existing vaults, remove entries from the list (never deletes vault files on disk), open read-write or read-only, close, close all, open mounted folders, and create new fixed-size `exFAT` or `ext4` vaults.
- **Always current, idle when nothing happens:** the plugin asks `oppacrypt-cli` once at startup and then only when `/run/oppacrypt` changes, so vaults opened or closed in a terminal show up too. No timers and no child processes run in between.

## Requirements

- [Omarchy](https://omarchy.org) desktop shell (Quickshell / Qt 6)
- `oppacrypt-cli` **v0.6.0 or newer** installed at `/usr/local/bin/oppacrypt-cli`
- Polkit policy installed at `/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy`

## Install

### 1. Install `oppacrypt-cli` and its polkit policy

```bash
curl -fsSL https://raw.githubusercontent.com/hexawulf/oppacrypt-cli/main/install.sh | OPPACRYPT_POLKIT=1 sh
```

You can also verify the GitHub build attestation during install (`OPPACRYPT_VERIFY_ATTESTATION=1 OPPACRYPT_POLKIT=1`).

The polkit policy registers three actions for `/usr/local/bin/oppacrypt-cli`:

| Action | Subcommand | Active local session | Other sessions |
|---|---|---|---|
| `dev.0xwulf.oppacrypt.open` | `open` | `auth_admin` (every time) | `auth_admin` |
| `dev.0xwulf.oppacrypt.close` | `close` | `yes` (no prompt) | `auth_admin` |
| `dev.0xwulf.oppacrypt.create` | `create` | `auth_admin` (every time) | `auth_admin` |

### 2. Install the Omarchy plugin

```bash
omarchy plugin add https://github.com/hexawulf/oppacrypt.git --enable
```

If the CLI or polkit policy is missing or outdated, the panel displays a setup card with the exact install command to copy. The plugin never runs an installer on its own.

## Keyboard shortcuts

| Key | Action |
|---|---|
| `↑` / `↓` or `k` / `j` | Move selection through the vault list |
| `Enter` | Open (prompts for password) or close the selected vault |
| `a` | Add an existing vault to the list |
| `n` | Create a new vault |
| `r` | Refresh status |
| `Esc` | Close inline row menu → return to list → close panel |

Left-clicking the bar icon toggles the panel. Right-clicking does nothing.

## Settings

Configured in `~/.config/omarchy/shell.json` under `hexawulf.oppacrypt`:

| Setting | Type | Default | Description |
|---|---|---|---|
| `closeOnLock` | boolean | `false` | Close your open vaults when the screen locks. Vaults that cannot be closed, for example because a file is still open, stay open and trigger a notification. |
| `openFolder` | boolean | `false` | Open the vault's folder automatically after unlocking. Off by default because an open file manager keeps the vault busy and blocks closing. |

The CLI path (`/usr/local/bin/oppacrypt-cli`) is fixed and is **not** a user setting.

Your vault list is stored at `${XDG_CONFIG_HOME:-$HOME/.config}/oppacrypt/vaults.json` (mode `0600`) and stores only `path`, `label`, and `readOnly` — never passwords, hints, or PIMs.

## Security summary

- **No secrets in argv, env, logs, IPC, or disk:** passwords travel only over `stdin` (`--password-fd 0`) and are cleared from the UI field and service property on submit, failure, panel close, and screen lock.
- **Strict polkit boundary:** `oppacrypt-cli` in `pkexec` mode allows only `open`, `close`, and `create`, requires absolute paths, forbids custom mountpoints, performs file/directory opens with the caller's own `fsuid`/`fsgid`/groups, attaches loop devices and mounts by file descriptor, and restricts `close` to vaults owned by the calling UID.
- **Safe UI rendering:** every dynamic string is rendered with `Text.PlainText`, stripped of control and bidirectional override characters, and markup-neutralized before reaching Omarchy tooltips or notifications.
- **Limits:** see [SECURITY.md](SECURITY.md) for the complete threat model (including what polkit cannot protect against and QML string memory limits).

## Uninstall

```bash
# 1. Close all open vaults first
oppacrypt-cli status

# 2. Remove the Omarchy plugin
omarchy plugin remove hexawulf.oppacrypt

# 3. Remove oppacrypt-cli and its polkit policy (optional)
sudo rm /usr/local/bin/oppacrypt-cli /usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy
```

Your vault files remain untouched on disk and can always be opened directly with `oppacrypt-cli`, VeraCrypt, or `cryptsetup`.

---

MIT licence · **Oppacrypt `1.0.0`** · Erling Wulf Weinreich (0xWulf) · dev@0xwulf.dev
