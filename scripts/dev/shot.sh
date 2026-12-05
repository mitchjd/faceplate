#!/bin/zsh
# Screenshots the deck in a fixed setup with test music playing, then restores your settings.
# Usage: scripts/dev/shot.sh <name> [theme] [background 0|1|2] [glow] [mode]
#   theme  a built-in theme name, default "Head Unit"
#   background  0 off, 1 panel, 2 unlit cells only
#   glow   the Glow slider, 1 = 100%
#   mode   window: the deck only (default)
#          wide:   30 pt around it, to see glow past the edges
#          alpha:  the window alone with its transparency, for edges.swift
# DECK_EXTRA='{"showSideMeters": true}' sets other deck fields for the shot.
# Writes build/dev/<name>.png. The first launch after a rebuild may wait on the audio permission prompt.
source "$(dirname "$0")/_deck.sh"
NAME=$1 THEME=${2:-Head Unit} BG=${3:-0} GLOW=${4:-1} MODE=${5:-window}
setup_deck "$THEME" $BG $GLOW 60 1
play_music
open $APP; sleep 3
set -- ${=$(deck_window)}
case $MODE in
  wide)  screencapture -x -R $(($2-30)),$(($3-30)),$(($4+60)),$(($5+60)) $OUT/$NAME.png ;;
  alpha) screencapture -x -o -l$1 $OUT/$NAME.png ;;
  *)     screencapture -x -R $2,$3,$4,$5 $OUT/$NAME.png ;;
esac
echo $OUT/$NAME.png
