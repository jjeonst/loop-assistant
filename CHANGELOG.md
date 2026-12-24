# Changelog

## 0.5.0 - 2026-12-25

- Loop can use apps: it presses, types and reads, for example to play a song or add an event. It
  asks once per app, and every time before sending, deleting or buying. The line rings each
  control before it is pressed
- When a song is asked for, the line becomes a turntable: it scratches while the song is looked
  up and spins once it plays
- The line throws a lasso: it flies off the screen and pulls in windows, pictures and a
  preview of the page a web answer comes from
- Loop works out what is needed without being told which app to open: "Do I need an umbrella?"
  shows the weather, "I'm hungry" shows restaurants nearby
- Current location: shows where you are, and is used for weather, routes and places nearby
- Claude has no tools by default. Web search is turned on only for a question that needs it
- When Loop opens something, the line leaves its place, draws around the window and returns
- Asks Music, Notes, Safari, Chrome, Mail, Messages, Contacts, Photos, TextEdit and macOS directly
  instead of pressing their buttons, from a fixed list in `Sources/Direct.swift`. This is faster
  and more exact. Buttons are used only when there is no direct way or it fails
- A song title you type is searched as you wrote it, even when Claude does not know the song
- A song is only played when its title and artist fit, in the edition for your country. Before,
  the first search result was played, even when it was another song
- After reading a web page or mail, Loop asks before it changes anything
- Tell Loop to go away and it returns to the menu bar
- An app icon
- Short sounds when Loop appears, catches a window, a timer ends or a task is done or failed. The
  menu turns them off
- News from other programs: a firework when Claude Code finishes a long task or a Slurm job ends,
  a knot when it failed. Also `Loop --notify "text"` for your own scripts
- Loop tries a request in the app itself when it has no special way for it, instead of doing
  something similar: it reads open menus, right-clicks, and sets sliders, dates and times
- Calendar and reminders: add, list, move, check off and delete, with a question before changes
- Finds files by name, size and date, and points at them
- Volume and mute for the whole Mac, a timer that stops the music, web pages by address
- Knows which app you were in, so "this window" works
- Asks before it replaces text that is already in a field
- Requests that failed are kept in a small file on this Mac. See them in the menu
- Songs can wait their turn: "play it when this one ends" queues a song without interrupting
- Smarter answers: Claude Opus with more thinking, and songs guessed from a description
- A button that opens a menu is no longer clicked twice, which could start a song by mistake
- Windows stay out of sight until the lasso catches them
- Quick to use apps: several steps per look, pause, next and volume without any look at all
- Timer: an hourglass whose sand runs down, and a swinging bell with a sound at the end
- Moving drawings: the weather, turning calendar pages, a wheel of fortune that picks for you,
  a wave for the volume, a pen while typing, a paper plane for directions, a magnifying glass
  during a web search and a firework after longer work
- 26 new drawings, such as a map pin, a calendar, a book and a plane. Every answer and every
  opened app gets one that fits its topic
- The arrow only appears when it points at a file
- More settings pages, such as storage, network and software update

## 0.4.0 - 2026-12-25

- Loop opens things on the Mac when asked: the weather for a place, maps, directions, apps,
  common folders, settings and video searches. It moves beside the window it opened
- For the weather, Loop reads the Weather app and Claude explains what it shows
- As a last resort, chat searches the web and links its sources
- Weather drawings: sun, cloud, umbrella and snow
- The line glows like a neon tube, with a soft dark edge so it stands out on any wallpaper
- In chat, the dark card grows around the drawing once the line has settled

## 0.3.1 - 2026-12-25

- The arrow follows the Finder window and returns to the file after a drag. With the
  optional Accessibility permission it points at the file itself instead of the window
- Claude is kept out of personal folders by a sandbox, which also stops an unneeded
  request for access to Desktop
- Optional local signing certificate, so permissions survive new builds

## 0.3.0 - 2026-12-25

- Chat: click the menu bar icon and type. Answers come from the locally installed Claude
  Code CLI, which runs without tools and only while the chat is in use
- The line draws something that fits the answer, or starts the stopwatch, shows the latest
  download or opens the theme gallery when asked

## 0.2.0 - 2026-12-25

- Renamed from DK to Loop
- New look: one continuous line that comes out of the menu bar and draws each shape
- Modular drawing: shape library, line, stage, scenes and themes
- Drag the drawing to move it; it keeps its shape and Loop remembers the position
- "Show latest download" reveals the file in Finder and Loop points at the window
- Stopwatch drawn with one line per digit; click it to pause
- Fifteen themes based on places in the United States
- Theme gallery: a line for every theme comes in from the edges of the screen; the picked
  one returns to the menu bar and the others leave

## 0.1.0 - 2026-12-25

- Menu bar icon that opens an animated rune circle panel
- Automatic pause for heat, high CPU load, Low Power Mode, games and full-screen apps
- Manual pause and quit from the right-click menu
- Install and uninstall scripts
