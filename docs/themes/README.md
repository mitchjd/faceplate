# Faceplate theme files

A Faceplate file holds themes, display styles and scene pictures to share. It's JSON, named like
`Neon.faceplate.json`. Import one from **Settings › Display › Import…**. Export saves the current theme as it
looks now, glow tweaks included, in a file you can share.

[sunset-strip.faceplate.json](sunset-strip.faceplate.json) has one of each. Import it to try it.

Every part of a file is optional, and so is nearly every field. Anything left out takes the Head Unit theme's
value, so a theme can be as short as this:

```json
{ "themes": [{ "name": "Neon", "lit": "#FF3CC8" }] }
```

Values out of range are pulled into range, so no file can make the deck unreadable or slow. Importing a theme,
style or picture with the same name as one you imported before replaces it. A name a built-in one uses gets
"(Imported)" added.

## Themes

Colors are `"#RRGGBB"`, or `"#RRGGBBAA"` with an alpha.

| Field | What it colors |
| --- | --- |
| `name` | The name in the Theme menu. |
| `lit` | The bars. With the gradient on, the front row's color. |
| `litTop` | Optional. The bars' top row with the gradient on. Without it, `lit` fades toward white. |
| `peak` | The peak caps. |
| `ghost` | The unlit grid, shown with the background on. Its alpha stays at 0.25 or below. Defaults to `lit`, faint. |
| `background` | The glass panel behind the floor, with Background set to Panel. |
| `trail` | The bass trail, scene pictures and the power-on show. |
| `accents` | Two colors for light shows such as Wave and Scanner. |
| `meter` | Three side-meter colors, from the bottom up. |
| `glow` | Each segment's own halo, 0 to 1.5. |
| `look` | The finish, below. |

`look` holds `bloom` (the wide halo, 0 to 2), `bloomRadius` (its width in points, up to 32), `cornerRadius`
(0 square to 1 round), `hotCore` (how much segments whiten in the middle, 0 to 1), `afterglow` (seconds a
segment takes to fade, up to 1), `scanlines` and `glass` (0 to 1).

## Display styles

How the spectrum is measured and drawn. Bigger decks still step up to a finer grid.

| Field | Meaning | Range |
| --- | --- | --- |
| `name` | The name in the Display Style menu. | |
| `bands`, `rows` | Bars across, and segments up each bar. | 4–96, 4–48 |
| `tilt` | 0 is a flat grid. Higher narrows the far edge of the floor. | 0–0.9 |
| `minHz`, `maxHz` | The frequencies at the left and right edges. | 20–20,000 |
| `floorDB` | The level that shows as an empty bar. | −120 to −20 |
| `slopeDB` | Decibels per octave added above 1 kHz and taken off below it, so treble shows. | −6 to 9 |
| `autoGainDB` | The most audio is turned up or down, so bars fill the same share of the height at any volume. 0 is off. | 0–40 |
| `attackTime` | Seconds for bars to rise. | |
| `riseRate` | The fastest bars climb, in full bars per second. 0 leaves it to `attackTime`. | 0, 0.5–100 |
| `tick` | Seconds between display updates. Bars move a whole segment at a time. 0 is every frame. | 0, 1/120–0.25 |
| `decayPerSecond` | How fast bars fall, in full bars per second. | |
| `peakHold`, `peakFallPerSecond` | How long peak caps hold, and how fast they fall. | |
| `gapX`, `gapY` | The dark gap between segments, as a share of each one. | 0–0.8 |
| `cutPeakHold`, `cutDecayPerSecond` | How peak caps hang and bars drop when the music cuts out. | |
| `trailStep` | Seconds between bass trail steps. 0 stops the trail. | 0–1 |

## Scene pictures

A picture in segments that rises behind the bars now and then, in the theme's trail color. `rows` lists the
picture top row first: `#` lights a segment and anything else stays dark. Up to 16 rows of up to 64. The
picture stretches across the back of the floor, so about three times as wide as it is tall looks right.

```json
{ "scenes": [{ "name": "Palms", "rows": ["..#....#..", ".###..###.", "##########"] }] }
```

Imported pictures can be switched on and off under **Settings › Effects › Scene Pictures**, and played from
**Play Now**.
