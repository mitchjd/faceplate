#!/bin/zsh
# Records the deck over a made-up desktop (backdrop.swift) for the README, then restores your settings.
# Usage: scripts/dev/demo.sh [bottom|left] [seconds]
#   bottom: bars grow up, the deck in the scene's bottom right corner with its base on the bottom edge
#   left:   bars grow right, a tall column in the bottom left corner with its base on the left edge
# Writes build/dev/demo-<mode>.mov. The power-on animation plays at launch, then the test music.
# Needs screen recording permission for the terminal.
source "$(dirname "$0")/_deck.sh"
MODE=${1:-bottom} SECONDS_TO_RECORD=${2:-9}
# The scene: a 1200x720 point desktop. The deck sits against its edge, the way it's used on a real screen.
BX=156 BY=120 BW=1200 BH=720
case $MODE in
  bottom) DECK='"orientation": "up", "frame": {"x": '$((BX+BW-600))', "y": '$BY', "width": 600, "height": 200}' ;;
  left)   DECK='"orientation": "right", "frame": {"x": '$BX', "y": '$BY', "width": 200, "height": 600}' ;;
  *) echo "mode is bottom or left"; exit 1 ;;
esac
DECK_EXTRA='{'$DECK', "effects": {"enabled": false, "frequency": "often", "kinds": [], "powerOn": true}}' \
  setup_deck "Head Unit" 0 1 60 1
swift $DEV/backdrop.swift $BX $BY $BW $BH & BACKDROP_PID=$!
trap 'kill $BACKDROP_PID 2>/dev/null; restore' EXIT
sleep 2
play_music
# Screen pixels have their origin at the top left. Points times the backing scale.
SCALE=$(swift -e 'import AppKit; print(Int(NSScreen.main!.backingScaleFactor))')
SCREEN_H=$(swift -e 'import AppKit; print(Int(NSScreen.main!.frame.height))')
CROP="crop=$((BW*SCALE)):$((BH*SCALE)):$((BX*SCALE)):$(((SCREEN_H-BY-BH)*SCALE))"
ffmpeg -v error -y -f avfoundation -capture_cursor 0 -framerate 30 -i "Capture screen 0:none" \
  -t $SECONDS_TO_RECORD -vf $CROP -c:v h264_videotoolbox -b:v 20M $OUT/demo-$MODE.mov & FFMPEG_PID=$!
sleep 0.8
open $APP
wait $FFMPEG_PID
echo $OUT/demo-$MODE.mov
