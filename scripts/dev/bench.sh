#!/bin/zsh
# Measures the deck's CPU with test music playing, then restores your settings.
# Usage: scripts/dev/bench.sh [frame rate 30|60] [runs]
# Head Unit, transparent, labels on, 600×200. Waits 8 s to settle, then measures CPU time over 20 s per run.
# GPU is the whole machine's average device utilization, for comparison with a baseline taken with the deck closed.
source "$(dirname "$0")/_deck.sh"
FPS=${1:-60} RUNS=${2:-2}
setup_deck "Head Unit" 0 1 $FPS 1
play_music
open $APP; sleep 8
PID=$(pgrep -x Faceplate)
seconds() { ps -o time= -p $PID | awk -F: '{print $1 * 60 + $2}'; }
for r in $(seq $RUNS); do
  T0=$(seconds); G=0
  for i in {1..20}; do
    G=$((G + $(ioreg -r -d 1 -c IOAccelerator | grep -o '"Device Utilization %"=[0-9]*' | head -1 | cut -d= -f2))); sleep 1
  done
  T1=$(seconds)
  echo "$FPS fps, run $r: CPU $(echo "scale=1; ($T1 - $T0) * 100 / 20" | bc)%, GPU $((G / 20))%"
done
