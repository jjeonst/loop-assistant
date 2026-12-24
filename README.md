# Loop

A lightweight personal assistant that hides in the macOS menu bar. Click the icon and a
single living line comes out, slithers across the screen and draws what it wants to say.
Written in native Swift with no third-party dependencies.

**Status:** early development. See [docs/PLAN.md](docs/PLAN.md) for the roadmap and
[CHANGELOG.md](CHANGELOG.md) for what works today.

## Principles

- **Easy to remove.** No admin rights, system extensions, background daemons or login items.
- **Quiet.** Nothing runs while Loop is hidden or resting, and it backs off when the Mac is busy.
- **You approve changes.** Files are only moved after approval, never permanently deleted,
  and every move can be undone.

## Install

Requires macOS 14 or later and the Xcode Command Line Tools.

```bash
./scripts/install.sh
open ~/Applications/Loop.app
```

Click the menu bar icon to call Loop and type a question, or to send it back. Right-click it for the latest
download, the stopwatch, themes, pause and quit. Drag the drawing to move it. Click the
arrow to dismiss it, or the stopwatch to pause it.

UI text is English by default. To use another language, create `local/strings.json`
with the keys from `Sources/Strings.swift` and reinstall.

## Chat

Chat uses the [Claude Code](https://claude.com/claude-code) CLI on your Mac and your own
Claude subscription. Sign in once:

```bash
claude auth login
```

- Claude gets one tool, web search. It runs without connectors or your Claude Code settings
  and cannot read files or run commands. Loop checks this at every start and stops if it is
  not the case.
- It searches only as a last resort, when neither its own knowledge nor a Mac app can answer.
  Sources appear under the answer.
- A sandbox also blocks Claude from Desktop, Documents, Downloads, media folders, iCloud
  Drive and external disks.
- Questions are sent to Anthropic. Loop keeps the conversation in memory only and forgets
  it when the chat closes.
- Claude can ask Loop to draw a known shape, start the stopwatch, show the latest download
  or open the theme gallery. It can also ask Loop to open the weather, a map, directions, an
  installed app, a common folder, a settings page or a video search. Anything else is ignored,
  and none of these change, send or delete anything.
- For weather questions, Loop reads the Weather app and sends Claude the part about the place
  you asked for. The list of saved places, including your current location, is left out. No
  other app is read. Place names go to Apple to look up their coordinates.

## Permissions

| Permission | Used for |
|---|---|
| Downloads folder | "Show latest download" |
| Accessibility (optional), called Device Control and Data Access in newer macOS versions | Pointing at the exact file, and explaining what the Weather app shows |

macOS asks again after every new build, because it treats each one as a different app. To
be asked only once, create a local signing certificate before installing:

```bash
./scripts/create-signing-identity.sh
```

## How the drawing works

| Module | Job |
|---|---|
| `ShapeLibrary` | Named one-stroke shapes: actions, digits, theme scenes |
| `Line` | Moves one line from any shape to any other |
| `Strand` | How a line looks: glow, tube and bright core |
| `Stage` | Overlay window, number of lines, position, dragging |
| `Scene` | Which shapes go where, including rows of digits |
| `Brain` | Talks to the Claude Code CLI and checks what it asks for |
| `Desk` | Opens apps, places, folders and settings |
| `WindowReader` | Finds a window and reads the Weather app |
| `ChatPanel` | Text field and answer under the drawing |
| `Theme` | Three colors and a scene for each place |

A new feature is usually a new shape or scene. The stopwatch, for example, is a row of
digits whose text changes every second.

## Remove

```bash
./scripts/uninstall.sh
```

This quits Loop and deletes the app and its settings. The source folder is kept.

## Go back to an earlier version

```bash
./scripts/uninstall.sh
git checkout v0.1.0
./scripts/install.sh
```

Version 0.1.0 was called DK and installs `~/Applications/DK.app`. Run its own
`uninstall.sh` before returning.

Return to the latest version with `git checkout main`.
