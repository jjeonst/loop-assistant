#!/bin/bash
# Quits DK and removes everything it installed. This source folder is kept.
set -euo pipefail
ID=io.github.jjeonst.dk-assistant
pkill -f "^$HOME/Applications/DK.app/Contents/MacOS/DK" || true
rm -rf "$HOME/Applications/DK.app" \
       "$HOME/Library/Application Support/$ID" \
       "$HOME/Library/Caches/$ID" \
       "$HOME/Library/Saved Application State/$ID.savedState"
defaults delete "$ID" >/dev/null 2>&1 || true
rm -f "$HOME/Library/Preferences/$ID.plist"
echo "DK has been removed."
