#!/bin/zsh
# Records Faceplate's menu bar item showing live bars, captures its menu, and composes them into
# build/dev/menubar.gif for the README (menubar.swift draws the rest of the menu bar). Restores your settings.
# Recent macOS draws menu bar items in Control Centre, so the item is recorded from the screen, cropped to it.
# The menu lists the apps on this Mac that have opened audio.
source "$(dirname "$0")/_deck.sh"
items() { swift -e '
import CoreGraphics
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
for w in list where (w[kCGWindowLayer as String] as? Int) == 25 || (w[kCGWindowOwnerName as String] as? String) == "Faceplate" {
    let b = w[kCGWindowBounds as String] as! [String: Any]
    print(w[kCGWindowNumber as String]!, w[kCGWindowLayer as String]!, b["X"]!, b["Y"]!, b["Width"]!, b["Height"]!, w[kCGWindowOwnerName as String]!)
}'; }
items > $OUT/tray-0.txt
DECK_EXTRA='{"deckHidden": true, "menuBarDisplay": "barsWhenHidden", "menuBarWidth": "wide", "source": {"system": {}}}' \
  setup_deck "Head Unit" 0 1 60 0
play_music
# Launched directly: `open` drops the arguments when Faceplate was running a moment ago.
($APP/Contents/MacOS/Faceplate -openMenu 7 >/dev/null 2>&1 &)
sleep 1.5
items > $OUT/tray-1.txt
# Faceplate's item is the menu bar item that appeared with it.
ITEM=(${=$(awk 'NR==FNR {seen[$1]=1; next} !seen[$1] && $2 == 25 {print $3, $4, $5, $6}' $OUT/tray-0.txt $OUT/tray-1.txt | head -1)})
[[ -z $ITEM ]] && { echo "couldn't find Faceplate's menu bar item"; exit 1; }
SCALE=$(swift -e 'import AppKit; print(Int(NSScreen.main!.backingScaleFactor))')
ffmpeg -v error -y -f avfoundation -capture_cursor 0 -framerate 30 -i "Capture screen 0:none" -t 4 \
  -vf "crop=$((($ITEM[3]+16)*SCALE)):$(($ITEM[4]*SCALE)):$((($ITEM[1]-8)*SCALE)):$(($ITEM[2]*SCALE))" \
  -c:v h264_videotoolbox -b:v 8M $OUT/tray-icon.mov
sleep 2.5
items > $OUT/tray-2.txt
MENU=$(awk '$2 >= 100 && $NF == "Faceplate" {print $1}' $OUT/tray-2.txt | head -1)
[[ -z $MENU ]] && { echo "the menu didn't open"; exit 1; }
screencapture -x -o -l$MENU $OUT/tray-menu.png
pkill -x Faceplate

# Compose: the still menu bar and menu, then the live icon over it, its sides feathered into the bar.
ffmpeg -v error -y -ss 1 -i $OUT/tray-icon.mov -frames:v 1 $OUT/tray-icon-still.png
POS=$(swift $DEV/menubar.swift $OUT/tray-menu.png $OUT/tray-icon-still.png $OUT/menubar-bg.png)
X=${POS% *} Y=${POS#* }
rm -rf $OUT/menubar-frames && mkdir $OUT/menubar-frames
ffmpeg -v error -y -loop 1 -i $OUT/menubar-bg.png -t 3.5 -i $OUT/tray-icon.mov -filter_complex \
  "[1]fps=10,format=rgba,geq=r='r(X,Y)':g='g(X,Y)':b='b(X,Y)':a='255*min(1,min(X,W-1-X)/14)'[ic];[0]format=rgba[bg];[bg][ic]overlay=${X}:${Y}:shortest=1,scale=640:-1:flags=lanczos,format=rgb24" \
  $OUT/menubar-frames/f%03d.png
# Built from PNG frames: going straight from the video turns the greys yellow.
ffmpeg -v error -y -framerate 10 -i $OUT/menubar-frames/f%03d.png \
  -vf "split[a][b];[a]palettegen=max_colors=255:stats_mode=full[p];[b][p]paletteuse=dither=none" $OUT/menubar.gif
echo $OUT/menubar.gif
