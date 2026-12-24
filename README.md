# DK Assistant

A lightweight personal assistant that lives in the macOS menu bar. Click the red
rune circle to open it. Written in native Swift with no third-party dependencies.

**Status:** early development. See [docs/PLAN.md](docs/PLAN.md) for the roadmap and
[CHANGELOG.md](CHANGELOG.md) for what works today.

## Principles

- **Easy to remove.** No admin rights, system extensions, background daemons or login items.
- **Quiet.** Nothing animates while the panel is closed, and it backs off when the Mac is busy.
- **You approve changes.** Files are only moved after approval, never permanently deleted,
  and every move can be undone.

## Install

Requires macOS 14 or later and the Xcode Command Line Tools.

```bash
./scripts/install.sh
open ~/Applications/DK.app
```

Click the menu bar icon to open or close the panel. Right-click it to pause the
animation or quit.

UI text is English by default. To use another language, create `local/strings.json`
with the keys from `Sources/Strings.swift` and reinstall.

## Remove

```bash
./scripts/uninstall.sh
```

This quits DK and deletes the app and its settings. The source folder is kept.

## Go back to an earlier version

```bash
git checkout v0.1.0
./scripts/install.sh
```

Return to the latest version with `git checkout main`.
