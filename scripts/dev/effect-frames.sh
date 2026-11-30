#!/bin/zsh
# Captures frames of one effect as it plays, to check an animation in the real app.
# Usage: scripts/dev/effect-frames.sh <effect> <seconds after start...>
#   effect  an EffectKind, such as spiral, "quit" to catch the power-off animation as the app quits,
#           "silence" to launch with no music, to catch the clock and demo mode,
#           or "title" to post a Music track change, to catch the track title
# Writes build/dev/<effect>-<seconds>.png for each time. DECK_EXTRA works as for shot.sh.
source "$(dirname "$0")/_deck.sh"
EFFECT=$1; shift
setup_deck "Head Unit" 1 1 60 1
[[ $EFFECT == silence ]] || play_music
if [[ $EFFECT == silence ]]; then open $APP; sleep 0.5
elif [[ $EFFECT == quit || $EFFECT == title ]]; then open $APP; sleep 3; else open $APP --args -playEffect $EFFECT; sleep 0.9; fi
WIN=(${=$(deck_window)})
[[ $EFFECT == quit ]] && osascript -e 'tell application "Faceplate" to quit' &
[[ $EFFECT == title ]] && osascript -l JavaScript -e 'ObjC.import("Foundation");
  $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately(
    "com.apple.Music.playerInfo", $(), $({"Player State": "Playing", "Name": "Midnight City"}), true)' >/dev/null
START=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
for t in "$@"; do
  perl -MTime::HiRes=time,sleep -e "my \$w = $START + $t - time; sleep(\$w) if \$w > 0"
  screencapture -x -o -l$WIN[1] $OUT/$EFFECT-$t.png
  echo $OUT/$EFFECT-$t.png
done
