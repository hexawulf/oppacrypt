# Changelog

All notable changes to the Oppacrypt Omarchy plugin are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and [Semantic Versioning](https://semver.org/).

## [Unreleased]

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
