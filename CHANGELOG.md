# Changelog

All notable changes to the Oppacrypt Omarchy plugin are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0] - 2026-12-20

Adds native Cryptomator desktop vault integration alongside VeraCrypt-compatible
`oppacrypt-cli` vaults while keeping full rollback compatibility with v0.9.0.

### Added
- Pure Cryptomator model (`lib/Cryptomator.js`) with bounded parsing of
  `~/.config/Cryptomator/settings.json` (fallback `~/.Cryptomator/settings.json`),
  `/proc/self/mountinfo` (`fuse.fuse-nio-adapter` with single-pass octal unescaping),
  locale-independent tray menu matching, and `cryptomator.json` label validation,
  covered by the Node.js coverage gate (>= 95 % lines, >= 90 % branches).
- `CryptomatorBackend.qml` observing `org.cryptomator.Cryptomator` via
  `Quickshell.Services.SystemTray` and `QsMenuOpener` with zero polling, click-time
  re-verification, detached `/usr/bin/cryptomator <path>` cold-start/show launches,
  fresh mountinfo verification before `xdg-open`, and atomic mode-`0600` custom
  label persistence in `${XDG_CONFIG_HOME:-$HOME/.config}/oppacrypt/cryptomator.json`.
- **Cryptomator** panel section (`components/CryptomatorRow.qml`,
  `components/LabelForm.qml`, `components/VaultPanelContent.qml`) working both
  alongside Oppacrypt vaults and independently when `oppacrypt-cli` is not set up,
  with unified `↑↓`/`j k`/`Enter`/`Esc` keyboard navigation, panel auto-close on
  Unlock and "Show in Cryptomator", and combined open counts across bar icon,
  tooltip, header, and "Close all".
- Unified `closeOnLock` handling across both Oppacrypt and Cryptomator vaults
  with a single-shot 5 s post-lock verification timer (cancelled on early unlock)
  and at most one combined notification per screen lock across multiple monitors.
- Full English (`en`), German (`de`, using Cryptomator's `Sperren`/`Entsperren`),
  and Traditional Chinese (`zh-TW`, using Cryptomator's `鎖定`/`解鎖`) catalogs.
- SystemTray / QsMenuOpener QML test stubs with click auditing, v0.9.0 rollback
  byte-equality test (`tests/rollback.test.js`), extended 60 s idle check with
  positive-control verification, and offscreen dual-theme renders (`docs/screenshots/cryptomator-dark.png`).

### Unchanged
- `vaults.json` keeps its exact v0.9.0 schema and byte format so rolling back
  to v0.9.0 works without errors.
- Without Cryptomator installed, the panel looks and behaves identically to v0.9.0.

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
