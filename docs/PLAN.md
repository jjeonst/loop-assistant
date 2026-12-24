# Project plan

## Overview

DK is a personal macOS assistant with an abstract red rune-circle look and a concise,
secretary-like tone. It is not a pet or mascot.

## Interface

- A small menu bar icon. No global shortcut and no launch at login.
- Clicking the icon opens a rotating rune circle with a text chat panel.
- The circle speeds up and emits sparks while working, and stays dim when idle.
- All glyphs are original designs.

## Features

| Feature | Behavior |
|---|---|
| Chat | Text only, answered by the locally installed Claude Code CLI |
| File search | Natural-language requests resolved through Spotlight |
| File organizing | Desktop and Downloads. Propose, approve, then move, with undo |
| Schedule | Apple Calendar and Reminders |

## Safety

- Claude Code gets no permission to edit files or run commands. It only returns
  proposals. The app performs approved moves itself.
- Files are never permanently deleted. Every move is logged and reversible.
- Animation pauses for games, full-screen apps, high CPU load and heat.
- Quit from the menu, or run the uninstall script to remove everything installed.
- Releases are tagged so an earlier version can be restored.

## Milestones

1. Repository and plan
2. Rune circle, menu bar icon, auto-pause, quit and uninstall
3. Chat
4. File search and organizing
5. Calendar and Reminders
6. Deferred: iPhone and iPad widgets
