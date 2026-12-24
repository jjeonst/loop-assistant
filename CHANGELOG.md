# Changelog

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
