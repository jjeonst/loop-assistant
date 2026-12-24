#!/bin/bash
# Quits Loop and removes everything it installed. This source folder is kept.
set -euo pipefail
ID=io.github.jjeonst.loop-assistant
pkill -f "^$HOME/Applications/Loop.app/Contents/MacOS/Loop" || true
rm -rf "$HOME/Applications/Loop.app" \
       "$HOME/Library/Application Support/$ID" \
       "$HOME/Library/Caches/$ID" \
       "$HOME/Library/Saved Application State/$ID.savedState"
defaults delete "$ID" >/dev/null 2>&1 || true
rm -f "$HOME/Library/Preferences/$ID.plist"
echo "Loop has been removed."
