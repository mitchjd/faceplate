#!/bin/zsh
# Screenshots one page of the settings window over the fixed test deck, for the README's docs/settings.png.
# Usage: scripts/dev/settings-shot.sh [page]   page: general, display (default), look, effects or menuBar
# Writes build/dev/settings-<page>.png and restores your settings.
source "$(dirname "$0")/_deck.sh"
PAGE=${1:-display}
setup_deck "Head Unit" 0 1 60 1
open $APP --args -openSettings $PAGE; sleep 3
WIN=$(swift $DEV/winid.swift Faceplate 2>/dev/null | awk '$4 >= 400 && $5 >= 400' | tail -1 | cut -d' ' -f1)
[[ -z $WIN ]] && { echo "the settings window didn't open"; exit 1; }
screencapture -x -o -l$WIN $OUT/settings-$PAGE.png
echo $OUT/settings-$PAGE.png
