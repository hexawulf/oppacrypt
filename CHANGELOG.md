# Changelog

All notable changes to the Oppacrypt Omarchy plugin are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.3.1] - 2026-12-30

### Security
- The install command for `oppacrypt-cli` now fixes the checksums of the
  binaries themselves (GHSA-4fc3-2c39-836h). Before, it fixed only the
  installer, and the installer compared the binary with the `SHA256SUMS` of the
  same release. Someone able to change that release could have replaced both.
  Now the installer stops before running a binary that is not the one named in
  this plugin. It is still `oppacrypt-cli` 0.6.2, so there is nothing to
  reinstall. To check an installed copy, compare
  `sha256sum /usr/local/bin/oppacrypt-cli` with the checksum for your CPU in the
  README.

## [1.3.0] - 2026-12-22

### Added
- The Cryptomator section now appears as soon as the Cryptomator app is
  installed, even before it lists any vault. With no vaults yet it shows a
  hint and two buttons: **Open vault…** picks an existing `.cryptomator`
  vault in the system file picker and opens it in Cryptomator, and
  **New vault…** opens Cryptomator so a new vault can be created there.
  Both close the panel so Cryptomator's window gets the keyboard. In the
  list, `o` opens a vault and `N` (Shift+n) starts a new one.
- Without Cryptomator installed, the empty panel shows one caption line
  explaining that Cryptomator vaults also show up here once the app is
  installed.
- The Add and Create forms have a **Browse…** button that fills the path
  field through the system file picker. The file picker uses the desktop's
  file chooser portal; without a portal the Browse… and Open vault… buttons
  are hidden.
- A **Close vaults when the screen locks** switch at the bottom of the panel
  (key `c`). It saves `closeOnLock` through Omarchy's `omarchy bar set`, so
  `shell.json` stays the one place the setting lives. If saving fails, the
  switch goes back and the panel says how to set it by hand.

### Fixed
- The file picker no longer logs "Cannot set as a selected file" on every
  Add and Open vault… pick.

### Security
- Reading `vaults.json`, `cryptomator.json` and Cryptomator's `settings.json`
  is now bounded by the read itself (GHSA-qj8r-xrhw-x4p7). The 1.2.1 size check
  ran before the read, so a file that grew after the check, or whose size could
  not be checked, was still read in full. Now each read opens the file once,
  reads only a regular file, stops one byte over the size limit and ends after
  5 seconds. A file that cannot be read safely is reported as unreadable and
  never overwritten.
- Closing vaults on screen lock can no longer be held back: not by a status
  check that hangs while the panel is open, not by close requests sent to the
  panel while the screen is locked, and not by Cryptomator running without its
  tray icon. When the tool is installed but not set up, the lock sends the
  "could not check" warning instead of doing nothing.
- The warning that a vault stayed open after the screen locked now stays until
  it is dismissed, so it is still there after unlocking.
- A password typed into the Create form is no longer used when the form is
  cancelled, closed or the screen locks while the path is still being checked.
- Password fields can no longer be selected or copied, also while the password
  is shown, so a password does not reach the clipboard or the primary selection.
- Every helper, `pkexec` included, is started by its full path under `/usr/bin`
  instead of being looked up in `PATH`.
- Vault and Cryptomator names such as `constructor` or `__proto__` are handled
  as plain names, and very long runs of `/` in paths no longer slow the panel
  down.
- Releases run the full CI first and are made only from tags on `main`.

## [1.2.1] - 2026-12-21

A hardening release. No new features; nothing to set up again.

### Security
- The status check that runs when the panel opens and before vaults close on
  screen lock is now bounded. It is stopped after 10 seconds (and killed with
  everything it started if it ignores the stop), its output is capped at
  256 KiB and its error output at 4 KiB, and the panel shows a timeout error.
  Closing vaults on screen lock goes on with the last known state instead of
  waiting.
- `vaults.json`, `cryptomator.json` and Cryptomator's `settings.json` are
  size-checked before they are read, also when they change while the shell
  runs. An oversized file is reported as damaged, never read in full and
  never overwritten.
- Saves use a temporary file with an unpredictable name in the same folder,
  removed on failure, and the Cryptomator labels are passed to the save on
  stdin instead of the command line.

## [1.2.0] - 2026-12-20

The first version that works on a real Omarchy desktop. It needs `oppacrypt-cli`
0.6.2: older versions refuse to run through the current `pkexec`.

### Added
- A GitHub icon in the panel header opens the project page in the browser.

### Fixed
- The padlock never appeared in the bar of a real Omarchy desktop. The shell
  loads the plugin's service and its bar widget at the same time, and the widget
  failed with "Job is not a type". All earlier versions have this error. After
  an update, run `omarchy restart shell`: a running shell keeps the old code.
- Before and while the system popup asks for a password, the panel says that it
  wants the sudo password, not the vault password.
- The path field says that the path needs a file name, and the messages for a
  folder or an existing name say what to enter.
- After a first install, polkit did not know the new policy until its next
  restart. Both setup commands now make polkit read it.

## [1.1.0] - 2026-12-20

Ready for the Omarchy plugin marketplace.

### Added
- Setting `matchBar`: draws the padlock in the bar's own text color. On a
  transparent bar, that color follows the wallpaper. The default stays teal.

### Changed
- The install command for `oppacrypt-cli` no longer pipes a download into a
  shell. It fetches the installer of 0.6.1 at a fixed commit and runs it only if
  the checksum matches.
- If only the polkit policy is missing, the setup card shows a command that
  takes it from the installed `oppacrypt-cli`, without a download.
- The preview image shows both kinds of vaults.

## [1.0.1] - 2026-12-20

Fixes from a security audit. Please also update `oppacrypt-cli` to 0.6.1.

### Fixed
- `closeOnLock` waited for an open password prompt: if the screen locked while
  polkit asked for the admin password, the other vaults stayed open and nothing
  said so. The prompt is now cancelled and the vaults are closed.
- If Oppacrypt cannot check which vaults are open when the screen locks, a
  notification says so.

## [1.0.0] - 2026-12-20

Your Cryptomator vaults now appear in the panel next to your VeraCrypt-compatible
ones.

### Added
- **Cryptomator section:** lists the vaults set up in the Cryptomator desktop app,
  with Unlock, Lock and a button for the open folder. It also works without
  `oppacrypt-cli`. Oppacrypt never sees a Cryptomator password: Cryptomator asks
  for it in its own window.
- **Own labels:** give a Cryptomator vault another name in Oppacrypt under
  `⋯` → **Change label…**. Cryptomator's own files are never changed.
- The padlock, the open count, **Close all** and the keyboard cover both kinds.
- `closeOnLock` also locks Cryptomator vaults when the screen locks. One
  notification names every vault that stayed open, for example because a file is
  in use.
- All new texts in English, German and Traditional Chinese.

### Notes
- Locking needs Cryptomator's tray icon (Cryptomator's settings). The Flatpak
  version is not supported.
- Two Cryptomator vaults with the same name cannot be told apart in its menu, so
  Oppacrypt does not unlock or lock them.
- `vaults.json` is unchanged: you can go back to 0.9.0 at any time. Without
  Cryptomator, the panel looks and works as in 0.9.0.

## [0.9.0] - 2026-12-20

First public release of the Oppacrypt Omarchy shell plugin (`hexawulf.oppacrypt`).

### Added
- Shared `Service.qml` and bar widget `Panel.qml` (`hexawulf.oppacrypt`) for
  listing, adding, removing, opening (read-write and read-only), closing,
  closing all, and creating VeraCrypt-compatible vaults via
  `/usr/local/bin/oppacrypt-cli` (>= 0.6.0) and `pkexec`.
- Native QML bar padlock symbol (`components/OppacryptIcon.qml`) in fixed
  teal `#008F8B` with distinct closed and open shackle silhouettes at 12, 14,
  16 and 24 px, plus metadata-free PNG assets built from the Oppacrypt avatar.
- Full keyboard navigation (`↑`/`↓`/`j`/`k`, `Enter`, `a`, `n`, `r`, `Esc`),
  setup card with copyable install command, inline password prompt with
  reveal toggle and polkit `yielding`, working spinner, and clear feedback
  for exit codes `3`, `4`, `126`, `127`, and general errors.
- Atomic mode-`0600` `${XDG_CONFIG_HOME:-$HOME/.config}/oppacrypt/vaults.json`
  with strict size/schema validation and no-overwrite protection for damaged
  files.
- One status check at startup, then one whenever `/run/oppacrypt` changes, so
  vaults opened or closed in a terminal are shown. No timers and no child
  processes while nothing happens.
- Optional closing of your vaults on screen lock, with a notification that
  names every vault that stayed open.
- Comprehensive Node.js coverage suite (`lib/Model.js`), stubbed QML test
  suite runnable on plain Ubuntu without Omarchy/Quickshell, offscreen
  dual-theme visual & WCAG contrast checks, real Quickshell E2E + canary
  password scan, and SHA-pinned GitHub Actions CI and tag-driven releases.
