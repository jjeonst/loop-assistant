# Loop

A lightweight personal assistant that hides in the macOS menu bar. Click the icon and a
single living line comes out, slithers across the screen and draws what it wants to say.
Written in native Swift with no third-party dependencies.

**Status:** early development. See [docs/PLAN.md](docs/PLAN.md) for the roadmap and
[CHANGELOG.md](CHANGELOG.md) for what works today.

## Principles

- **Easy to remove.** No admin rights, system extensions, background daemons or login items.
- **Quiet.** Nothing but a timer you set runs while Loop is hidden or resting, and it backs off when the Mac is busy.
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

- Claude normally runs without any tools. It gets no connectors or Claude Code settings and
  cannot read files or run commands. Loop checks this at every start and stops if it is not
  the case.
- Web search is a last resort. When Claude says that neither its knowledge nor a Mac app can
  answer, Loop starts it again with that one tool, for that one question. Sources appear
  under the answer.
- A sandbox also blocks Claude from Desktop, Documents, Downloads, media folders, iCloud
  Drive and external disks.
- Loop uses the Opus model with medium effort. It counts more toward your plan's limits than
  Sonnet; to change it, edit `model` and `effort` in `Sources/Brain.swift` and reinstall.
- Questions are sent to Anthropic. Loop keeps the conversation in memory only and forgets
  it when the chat closes.
- Claude can ask Loop to draw a known shape, start the stopwatch or a timer, show the latest download
  or open the theme gallery. It can also ask Loop to open the weather, a map, directions, an
  installed app, a common folder, a settings page or a video search. Anything else is ignored,
  and apart from the calendar, reminders and volume, none of these change anything.
- Loop can also use an app for you: press, type, scroll and read. The first time, it asks
  whether you allow that app. What the front window and the menus show is then sent to Claude
  each time it looks, 15 times at most, and it answers with up to 10 steps. Before each press
  Loop checks that the control still has the name Claude saw. Password fields are never read.
- Loop, not Claude, decides what is possible. It asks before each step whose label sounds like
  sending, deleting, buying, signing in or agreeing, before Return outside a search field, and
  before most controls in Finder and System Settings. This goes by the label, so watch the
  line when something matters. The Calculator is never asked about. Click the line to stop.
- Loop also asks before it replaces text in a field, and before it changes or deletes an event
  or a reminder.
- Calendar entries, reminders and the names, sizes and dates of files are sent to Claude when a
  question needs them. What is inside your files is never read.
- Notes, the open web page, tab titles, mail, contacts, lyrics and names of songs are also sent
  to Claude, but only when a question needs them.
- Claude never writes scripts. It picks from a fixed list in `Sources/Direct.swift` and fills in
  the values. Sending, deleting and closing tabs always ask you first. After reading a web page
  or mail, every direct change asks first, in case the text contains orders.
- The name of the app you were in is sent with each question.
- Requests that Loop could not fulfil are noted in
  `~/Library/Application Support/io.github.jjeonst.loop-assistant/missed-requests.txt`, the last
  100 at most. The file stays on your Mac. You can open or clear it from the menu.
- Terminals, code editors, password managers, script tools and Claude itself cannot be used.
- "Forget allowed apps" in the menu takes all permissions back.
- Songs are looked up at Apple and pictures at Wikipedia. After a web search, Loop loads the
  first source out of sight, without keeping cookies, to show a preview of it.
- For weather questions, Loop reads the Weather app and sends Claude the part about the place
  you asked for. The app's list of saved places is left out. Place names
  go to Apple to look up their coordinates.
- Your current location is looked up only when a request needs it. Loop shows the address
  itself and does not send it to Claude. When you ask for the weather where you are, Claude
  sees the name of the city. Apple's services receive the coordinates.

## News from other programs

Loop can come out of the menu bar when something is done: with a firework if it worked, as a knot if
it failed. During a game or an answer it waits, and a dot in the menu bar stands for the news. The
text is only shown on this Mac and never sent to Claude.

```bash
LOOP=~/Applications/Loop.app/Contents/MacOS/Loop
$LOOP --notify "Backup is done" "optional details"   # add --failed for a failure
$LOOP --watch-slurm my-cluster 123456                # without a number: all your jobs in the queue
```

Slurm jobs are checked once a minute with `squeue` and `sacct` over ssh while Loop is running. This
needs a server that you can reach with an ssh key, without a password. You can also ask in the chat.

For Claude Code, add this to `~/.claude/settings.json`. Loop then tells you when Claude has worked for
two minutes or more and nothing is left running in the background. Until then, the first 60 characters
of your prompt are kept in a file on this Mac.

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "async": true,
      "command": "L=~/Applications/Loop.app/Contents/MacOS/Loop; [ ! -x $L ] || $L --claude-hook" }] }],
    "Stop": [{ "hooks": [{ "type": "command", "async": true,
      "command": "L=~/Applications/Loop.app/Contents/MacOS/Loop; [ ! -x $L ] || $L --claude-hook" }] }],
    "StopFailure": [{ "hooks": [{ "type": "command", "async": true,
      "command": "L=~/Applications/Loop.app/Contents/MacOS/Loop; [ ! -x $L ] || $L --claude-hook" }] }]
  }
}
```

`scripts/uninstall.sh` does not touch that file, so remove these lines yourself.

## Permissions

| Permission | Used for |
|---|---|
| Downloads folder | "Show latest download" |
| Location (optional) | Where you are, and the weather, routes and places around you |
| Automation, asked once for each app (optional) | Doing things in Music, Notes, Safari and others directly |
| Calendars, Reminders (optional) | Adding, listing and changing your entries when you ask |
| Accessibility (optional), called Device Control and Data Access in newer macOS versions | Pointing at the exact file, explaining what the Weather app shows, and using apps |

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
| `Hands` | Reads and operates apps, and decides when to ask |
| `Direct` | Asks apps directly, from a fixed list |
| `Sounds` | Short sounds, made for Loop |
| `Notices` | News from scripts, Claude Code and Slurm |
| `Planner`, `Files` | Calendar and reminders, finding files |
| `Missed` | Notes requests that failed |
| `Act` | Drawings that move, such as the turntable, and trips across the screen |
| `Opener` | Opens a window out of sight for the lasso |
| `Lasso`, `WindowMover` | The lasso and the window it pulls in |
| `Preview` | Picture cards and page previews |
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
