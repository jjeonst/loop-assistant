#!/bin/bash
# Builds Loop and copies it to ~/Applications. Nothing else is installed.
set -euo pipefail
cd "$(dirname "$0")/.."
APP=$(./scripts/build.sh)
pkill -f "^$HOME/Applications/Loop.app/Contents/MacOS/Loop" || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Loop.app"
cp -R "$APP" "$HOME/Applications/Loop.app"
rm -rf "$(dirname "$APP")"
echo "Installed. Start it with: open ~/Applications/Loop.app"
