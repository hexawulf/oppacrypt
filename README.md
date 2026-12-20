<p align="center">
  <img src="assets/oppacrypt-512.png" alt="Oppacrypt" width="160">
</p>

<h1 align="center">Oppacrypt</h1>

<p align="center">
  <strong>Encrypted VeraCrypt-compatible and Cryptomator vaults in the Omarchy bar.</strong><br>
  A keyboard-driven bar widget and panel backed by <a href="https://github.com/hexawulf/oppacrypt-cli">oppacrypt-cli</a> (with polkit) and the Cryptomator desktop app.
</p>

---

## Preview

<p align="center">
  <img src="preview.png" alt="Oppacrypt panel with VeraCrypt-compatible and Cryptomator vaults, and the password prompt, in the matte-black theme" width="760">
</p>

| Light theme (`catppuccin-latte`) | Cryptomator section | Unlock prompt | Create vault |
|---|---|---|---|
| ![Light list](docs/screenshots/list-light.png) | ![Cryptomator section](docs/screenshots/cryptomator-dark.png) | ![Password prompt](docs/screenshots/password-dark.png) | ![Create form](docs/screenshots/create-dark.png) |

## What it does

Oppacrypt is the desktop face for [`oppacrypt-cli`](https://github.com/hexawulf/oppacrypt-cli) and also integrates with the **Cryptomator** desktop application. Both parts work independently — you can use Oppacrypt vaults alone, Cryptomator vaults alone, or both together in one panel. Without Cryptomator installed, the panel looks and behaves identically to v0.9.0.

- **Bar icon:** a teal (`#008F8B`) padlock drawn in native QML shapes — shackle closed when all vaults are closed, shackle clearly open when at least one vault of either kind is open.
- **Oppacrypt (VeraCrypt-compatible) vaults:** list configured vaults, add existing vaults, remove entries from the list (never deletes vault files on disk), open read-write or read-only, close, close all, open mounted folders, and create new fixed-size `exFAT` or `ext4` vaults via `oppacrypt-cli` and `pkexec`.
- **Cryptomator desktop vaults:** list vaults configured in Cryptomator, unlock them (closing the panel so Cryptomator's unlock window gets focus), lock them through Cryptomator's own tray menu, open mounted folders, and set optional Oppacrypt-only display labels without modifying Cryptomator's files.
- **Always current, idle when nothing happens:** Oppacrypt status updates when `/run/oppacrypt` changes, and Cryptomator state updates via StatusNotifierItem signals and watched settings changes. With the panel closed and nothing happening, zero timers and zero child processes run.

## Cryptomator integration

When `/usr/bin/cryptomator` is executable and Cryptomator's settings file lists at least one valid vault, a **Cryptomator** section appears below your Oppacrypt vaults (or below the setup card if `oppacrypt-cli` is not installed).

- **Passwords stay in Cryptomator:** Oppacrypt never asks for, reads, stores, or forwards a Cryptomator password, never requires root/polkit for Cryptomator, and never calls `cryptomator-cli`, `fusermount`, or Cryptomator's IPC socket.
- **Unlock, lock, and reveal:** Unlocking clicks Cryptomator's tray menu or launches `/usr/bin/cryptomator <vault-path>` directly when the app is not running, then closes the panel so Cryptomator's window receives keyboard input. Locking clicks Cryptomator's own Lock menu entry (no forced unmount; if files are busy, Cryptomator shows its own dialog). Opening a folder re-verifies `/proc/self/mountinfo` for a live `fuse.fuse-nio-adapter` mount first.
- **Custom display labels:** Open `⋯` → **Change label…** to give a Cryptomator vault a custom name in Oppacrypt. Labels are stored separately in `${XDG_CONFIG_HOME:-$HOME/.config}/oppacrypt/cryptomator.json` (mode `0600`) so Cryptomator's own files are never modified and `vaults.json` stays 100% compatible with v0.9.0.
- **Limits:**
  - Cryptomator's **tray icon** must be enabled in Cryptomator's preferences in order to lock vaults from Oppacrypt; without it, unlocked FUSE vaults still show as open with a folder button and a **Show in Cryptomator** action.
  - Cryptomator's tray menu is **not** a public stability-guaranteed API; Oppacrypt matches entries by vault name and submenu structure rather than translated text, and re-verifies entries at click time.
  - Two Cryptomator vaults with the **same name** cannot be told apart in that menu, so Oppacrypt does not unlock or lock them; rename one in Cryptomator.
  - Creating, adding, or removing Cryptomator vaults is done in Cryptomator itself, not from Oppacrypt.
  - Only the native/AUR installation at `/usr/bin/cryptomator` is supported; **Flatpak is not supported**.

## Requirements

- [Omarchy](https://omarchy.org) desktop shell (Quickshell / Qt 6), tested on 4.6.1, with horizontal and vertical bars
- For VeraCrypt-compatible vaults: `oppacrypt-cli` **v0.6.0 or newer** at `/usr/local/bin/oppacrypt-cli` and its polkit policy at `/usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy`
- For Cryptomator vaults (optional): Cryptomator desktop app at `/usr/bin/cryptomator` (for example from the AUR) with the tray icon enabled for locking

## Install

### 1. Install `oppacrypt-cli` and its polkit policy (for VeraCrypt-compatible vaults)

```bash
(cd "$(mktemp -d)" && curl -fsSLo install.sh https://raw.githubusercontent.com/hexawulf/oppacrypt-cli/3a86e9e608ce489ed3f2b97459665ee6c6109190/install.sh && echo "9b56c89d79c0281c792e4ff88f36b1ba1663a50fe0fa96ec293061dee857ea4e  install.sh" | sha256sum -c - && OPPACRYPT_POLKIT=1 sh install.sh --version 0.6.1 && sudo systemctl reload polkit)
```

This downloads the installer of `oppacrypt-cli` 0.6.1 at a fixed commit and runs it only if its checksum matches. The installer checks the binary against the release's `SHA256SUMS`, and uses `sudo` only to copy the binary and the policy into place. The last step makes polkit read the new policy. With the GitHub CLI installed, write `OPPACRYPT_VERIFY_ATTESTATION=1` before `OPPACRYPT_POLKIT=1` to also check the build attestation.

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

### Updating

```bash
omarchy plugin update hexawulf.oppacrypt
omarchy restart shell
```

The restart is needed because a running shell keeps the plugin code it has loaded. Open vaults stay open.

If `oppacrypt-cli` or the polkit policy is missing or outdated, the panel displays a setup card with the exact install command to copy. The plugin never runs an installer on its own. Your Cryptomator section works even when `oppacrypt-cli` is not installed.

## Keyboard shortcuts

| Key | Action |
|---|---|
| `↑` / `↓` or `k` / `j` | Move selection through both Oppacrypt and Cryptomator lists as one |
| `Enter` | Open/close Oppacrypt vault, or unlock/lock/show Cryptomator vault |
| `a` | Add an existing Oppacrypt vault to the list |
| `n` | Create a new Oppacrypt vault |
| `r` | Refresh status |
| `Esc` | Close inline row menu → return to list → close panel |

Left-clicking the bar icon toggles the panel. Right-clicking does nothing.

## Settings

Configured in `~/.config/omarchy/shell.json` under `hexawulf.oppacrypt`:

| Setting | Type | Default | Description |
|---|---|---|---|
| `closeOnLock` | boolean | `false` | Close open Oppacrypt vaults and lock open Cryptomator vaults when the screen locks. Vaults that stay open (for example because a file is in use or Cryptomator's tray icon is off) trigger one combined notification. |
| `openFolder` | boolean | `false` | Open an Oppacrypt vault's folder automatically after unlocking (Oppacrypt vaults only; Cryptomator has its own setting). Off by default because an open file manager keeps the vault busy and blocks closing. |
| `matchBar` | boolean | `false` | Draw the padlock in the bar's own text color instead of teal. Useful on a transparent bar, where that color follows the wallpaper. |

The CLI path (`/usr/local/bin/oppacrypt-cli`) and Cryptomator path (`/usr/bin/cryptomator`) are fixed and are **not** user settings.

Your Oppacrypt vault list is stored at `${XDG_CONFIG_HOME:-$HOME/.config}/oppacrypt/vaults.json` (mode `0600`, exact v0.9.0 format) and stores only `path`, `label`, and `readOnly`. Optional Cryptomator display labels are stored beside it in `cryptomator.json` (mode `0600`). Neither file ever stores passwords, hints, or PIMs.

## Security summary

- **No secrets in argv, env, logs, IPC, or disk:** Oppacrypt vault passwords travel only over `stdin` (`--password-fd 0`) and are cleared immediately on submit, failure, panel close, and screen lock. Cryptomator passwords never enter Oppacrypt at all.
- **Strict polkit boundary:** `oppacrypt-cli` in `pkexec` mode allows only `open`, `close`, and `create`, requires absolute paths, forbids custom mountpoints, performs file/directory opens with the caller's own `fsuid`/`fsgid`/groups, attaches loop devices and mounts by file descriptor, and restricts `close` to vaults owned by the calling UID.
- **Safe UI rendering:** every dynamic string is rendered with `Text.PlainText`, stripped of control and bidirectional override characters, and markup-neutralized before reaching Omarchy tooltips or notifications.
- **Limits:** see [SECURITY.md](SECURITY.md) for the complete threat model (including tray-item spoofing, what polkit cannot protect against, and QML string memory limits).

## Uninstall

```bash
# 1. Close all open vaults first
oppacrypt-cli status

# 2. Remove the Omarchy plugin
omarchy plugin remove hexawulf.oppacrypt

# 3. Remove oppacrypt-cli and its polkit policy (optional)
sudo rm /usr/local/bin/oppacrypt-cli /usr/local/share/polkit-1/actions/dev.0xwulf.oppacrypt.policy
```

Your vault files remain untouched on disk and can always be opened directly with `oppacrypt-cli`, VeraCrypt, `cryptsetup`, or Cryptomator.

---

Cryptomator is a trademark of Skymatic GmbH; Oppacrypt is an independent project.

MIT licence · **Oppacrypt `1.1.1`** · Erling Wulf Weinreich (0xWulf) · dev@0xwulf.dev
