# Shared by shot.sh and bench.sh. Sourced, not run.
# Saves the user's settings, applies a fixed test setup, and restores them when the script exits.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DEV=$ROOT/scripts/dev
OUT=$ROOT/build/dev
APP=$ROOT/build/Faceplate.app
DOMAIN=local.faceplate.Faceplate
mkdir -p $OUT
[[ -f $OUT/music.wav ]] || python3 -I $DEV/make-test-music.py $OUT/music.wav >/dev/null
[[ -d $APP ]] || { echo "build the app first: scripts/bundle.sh"; exit 1; }

quit_deck() { pkill -x Faceplate; while pgrep -x Faceplate >/dev/null; do sleep 0.1; done; }
quit_deck
defaults export $DOMAIN $OUT/user.plist
MUSIC_PID=
restore() {
  [[ -n $MUSIC_PID ]] && kill $MUSIC_PID 2>/dev/null; pkill -x afplay 2>/dev/null
  quit_deck
  defaults import $DOMAIN $OUT/user.plist
  open -g $APP
}
trap restore EXIT

# setup_deck <theme name> <background 0 off|1 panel|2 unlit cells> <glow> <frame rate 30|60> <labels 0|1>
setup_deck() {
  python3 -I - $OUT "$@" "${DECK_EXTRA:-}" <<'PY'
import sys, plistlib, json
out, theme, bg, glow, fps, labels = sys.argv[1], sys.argv[2], {"1": "panel", "2": "grid"}.get(sys.argv[3], "off"), float(sys.argv[4]), int(sys.argv[5]), sys.argv[6] == "1"
extra = sys.argv[7] if len(sys.argv) > 7 else ""
p = plistlib.load(open(f"{out}/user.plist", "rb")); s = json.loads(p["settings"]); k = s["decks"][0]
spec = next(e for e in k["layout"] if "spectrum" in e["element"])["element"]
h = 0.13
k["layout"] = ([{"element": spec, "rect": {"x": 0, "y": h, "width": 1, "height": 1 - h}},
                {"element": {"frequencyLabels": {}}, "rect": {"x": 0, "y": 0, "width": 1, "height": h}}] if labels
               else [{"element": spec, "rect": {"x": 0, "y": 0, "width": 1, "height": 1}}])
k.update({"orientation": "up", "frame": {"x": 300, "y": 400, "width": 600, "height": 200}, "background": bg,
          "source": {"system": {}}, "opacity": 1, "theme": {"name": theme}, "frameRate": fps, "deckHidden": False,
          "lookAdjustments": {theme: {"glow": glow, "afterglow": 1, "scanlines": 1}}, "menuBarDisplay": "icon"})
k["effects"]["enabled"] = False
k["effects"]["intros"] = []
# DECK_EXTRA='{"showSideMeters": true}' sets any other deck field for this run.
k.update(json.loads(extra or "{}"))
p["settings"] = json.dumps(s).encode(); plistlib.dump(p, open(f"{out}/test.plist", "wb"))
PY
  defaults import $DOMAIN $OUT/test.plist
}

# MUSIC_VOLUME=0.05 plays the music quieter, to check the automatic gain.
play_music() { (while true; do afplay -v ${MUSIC_VOLUME:-1} $OUT/music.wav; done) & MUSIC_PID=$!; }
deck_window() { swift $DEV/winid.swift Faceplate 2>/dev/null | awk '$4 >= 200' | tail -1; }
