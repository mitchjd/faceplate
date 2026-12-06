# Faceplate

A floating car-stereo spectrum display for macOS and Windows. Both apps are Swift and share FaceplateCore, so every
feature is designed to be shared first.

## Build and test

- `swift run FaceplateCoreTests` runs the tests. `swift test` exits 0 here without running anything.
- `scripts/bundle.sh --open` builds, signs and opens `build/Faceplate.app`. Each rebuild makes macOS ask for
  audio permission again.
- `Package.swift` declares each host's own targets: the Mac app on macOS, `FaceplateWin32` and `FaceplateWindows` on
  Windows. The Windows code is never compiled on a Mac, so check it in CI.
- CI (`.github/workflows/build.yml`) builds, tests and packs both apps on every push to any branch and on every
  pull request. The repo is public, so standard runners are free. On Windows CI also runs
  `scripts/smoke-windows.ps1`: the packed app runs with only Windows' own folders on PATH, and its screenshots
  (one playing an effect, one after importing the example theme file, one with the tray menu open and one with
  the settings window open) and reports are in the `windows-smoke` artifact.
  `gh run download <id> -n windows-smoke` fetches them. The runner has no sound device, so audio capture fails there.
- `scripts/stats.sh` shows downloads per release file, stars and the last 14 days of traffic, and appends a dated
  line to `build/stats.csv`, since GitHub keeps traffic for 14 days only.
- Releasing: push a tag such as `v0.2.0`. CI publishes `Faceplate-v0.2.0-mac.zip`,
  `Faceplate-v0.2.0-windows-x64.zip` and their `SHA256SUMS.txt` as a GitHub release. The apps update from these, so
  keep the names. Neither app is signed by a paid certificate yet. CI signs the Mac app with a self-signed
  certificate (`scripts/mac-signing.sh`, from the `MAC_SIGNING_P12` and `MAC_SIGNING_PASSWORD` secrets) so updates
  keep the audio permission; without the secrets it signs ad hoc.

## Checking changes in the real app

Tests cover FaceplateCore. For anything visible or performance-related, check the running app with `scripts/dev/`.
Each script saves your settings, sets up a fixed test deck with generated music, and restores the settings after.

- `scripts/dev/shot.sh <name> [theme] [background 0|1|2] [glow] [window|wide|alpha]` saves a screenshot to
  `build/dev/`. Take one before a visual change and one after, then join them with
  `swift scripts/dev/stitch.swift a.png b.png out.png`.
- `swift scripts/dev/edges.swift build/dev/<alpha shot>.png` reports glow left at the window edges. All edges
  should read about 1 or less.
- Both scripts take `DECK_EXTRA='{"showSideMeters": true}'` to set other deck fields. They switch the power-on
  animation off. To catch an effect, launch with `open build/Faceplate.app --args -playEffect skyline`.
- `scripts/dev/effect-frames.sh <effect> <seconds…>` captures the deck at each time after an effect starts, such as
  `spiral 0.3 1.2 2`. `quit` in place of an effect quits the app and catches the power-off animation, `silence` launches with no
  music for the clock, and `title` posts a Music track change for the track title.
- `scripts/dev/demo.sh [bottom|right] [seconds] [theme]` records the deck against the edge of a made-up desktop
  (`backdrop.swift`), for the README's `docs/demo.gif`. The deck always sits on a screen edge, base against it.
- `scripts/dev/settings-shot.sh [page]` screenshots a settings page for the README's `docs/settings.png`.
- `scripts/dev/tray.sh` records the live menu bar icon and its menu for `docs/menubar.gif`. The menu lists this
  Mac's audio apps. `Faceplate -openMenu <seconds>` opens the menu by itself.
- `scripts/dev/bench.sh [30|60] [runs]` measures CPU. Reference on an M3 Pro: about 12–13% at 60 fps and about
  5% at 30 fps with music, and about 1% idle.

## Decisions

- **Named Faceplate, formerly NeonDeck.** NeonDeck was shared with several other projects, one of them a Windows
  desktop-gadgets app. The first launch after the rename reads NeonDeck's settings (the Mac's
  `local.neondeck.NeonDeck` defaults, Windows' `%APPDATA%\NeonDeck`) and saves them as Faceplate's, and Windows
  moves a NeonDeck Open at Login entry over. The Mac can't move another app's login item. Copy describes the look
  as inspired by 90s JDM head units, never a specific make or model.
- **The brand is drawn from code.** `scripts/brand/make.sh` draws the icon and wordmark with the app's own 5×7
  font on the perspective floor, into `docs/brand/`: the README's wordmark for light and dark pages,
  `Faceplate.icns` on a plain dark rounded square (macOS 26 puts any other shape inside a grey one) and a
  transparent `Faceplate.ico`, which `scripts/package-windows.ps1` links into the exe through `Faceplate.rc`.
- **Swift, not Rust.** A Rust and wgpu prototype (`../neondeck-rs`, findings in its README) drew the same look
  but used about 17% CPU against Swift's 12% at 60 fps. Nearly all of the difference was wgpu's per-frame
  overhead. Windows is Swift sharing FaceplateCore, with Direct3D drawing.
- **The Windows platform layer is C++ behind a C header.** `FaceplateWin32` (`include/faceplatewin32.h`) holds the Win32
  window and tray, Direct3D 11 through DirectComposition, and WASAPI. COM is far simpler from C++ than through
  Swift's vtable imports, and `dcomp.h` is C++ only. It decides nothing: `FaceplateWindows` (Swift) runs the
  rules and passes `DeckScene`'s items in. Its HLSL is the Metal shaders line for line, and the blur replaces MPS.
- **A 90s JDM head unit is the reference.** Key frames from a video of one running are in `build/dev/reference/`
  (git-ignored, so local only). The purple there is the unlit grid, not a separate backdrop. The red marks are
  the bass trail and DSP scene pictures. Trail marks step right at a steady pace and keep their height, which a
  time-versus-position plot shows and single frames hide. The head unit's own pictures aren't copied: ours are original.
  The video is `~/Documents/projects/videos/snapgram.io_is32uw43jnis.mp4`. Plotting one column's pixels over time
  shows its display moves in ticks: bars climb and fall one segment per frame and hold still between moves.
- **The display moves in ticks.** `SpectrumStyle.tick` updates the bars at 30 Hz, a bar moves only once its level is
  a whole segment away, and `riseRate` makes hits climb segment by segment. Automatic gain (`autoGainDB`) turns
  audio up or down so the louder half of the bands sits at 60% of the height at any volume, and `slopeDB` tilts the spectrum so treble shows.
- **The gradient is per row, per theme.** With Gradient on (the default), `Theme.shaded` gives every lit segment
  one flat color by its row: a theme's `lit` at the front row fading up to its `litTop`, and any other color,
  effects included, fading toward white. Each segment stays flat, so the gradient steps from row to row, which
  is why Head Unit has 24×16 segments, not more.
- **Background is Off, Unlit Cells or Panel.** Unlit Cells draws FaceplateCore's unlit grid only. Panel also draws
  the theme's dark glass, which the renderer shapes from a grid mask: segments and labels draw into a second
  target marking where they are, lit or not, and its blur is the panel. So the panel follows the floor and
  never moves with the bars. The Windows renderer does the same.
- **Bigger decks show a finer grid.** Scaling only the segments also scales their rounded corners and halos,
  which reads as blur. `GridDensity` steps the bands with the deck's length and the rows with its height (×1.25,
  ×1.5, ×2 from 1.25, 1.5 and 2 times Medium), and the trail steps faster to cross in the same time. The saved
  style stays as designed: platforms draw `drawnLayout` and analyze with `drawnSpectrumStyle`. Bands narrower
  than an FFT bin interpolate between bins, so bass bands don't move in pairs.
- **Settings window.** The menu bar keeps the everyday options (`SettingsLayout.trayMenu`). Everything else is in
  the settings window. Both are drawn from `SettingsLayout.pages(for:)` in FaceplateCore, so Windows shows the same
  settings in the same order with its own controls. The pages take the config because they list what the user
  imported. Open a page directly with `open build/Faceplate.app --args -openSettings effects` (quit the app first,
  or the arguments are ignored), or `Faceplate.exe -openSettings effects`. Windows' window is Win32 controls in
  `settings.cpp`, laid out from rows `SettingsWindow.swift` describes; it rebuilds a page only when its rows change,
  and otherwise just updates values, so a dragged slider isn't rebuilt under the pointer.
- **Shared files.** Themes, display styles and scene pictures import from JSON (`FaceplateFile`, format in
  `docs/themes/README.md`). Every field falls back to Head Unit's and is clamped, so no file can make the deck
  unreadable or slow. Imported themes and styles live on `DeckConfig`, pictures in `EffectSettings`, and the platforms
  only supply the open and save dialogs. Both apps take `-importFile <path>` (it changes saved settings), and
  `-playEffect` plays an imported picture by name.
- **Text is effects drawn in segments.** The clock, track titles and the logo intro are `EffectKind`s that carry
  their text (`ActiveEffect.text`), drawn with `SegmentFont`'s 5×7 dots as lit cells, so no renderer changed.
  They hide the bars while they play and switch afterglow off, which smears moving letters. The scheduler owns
  everything that plays over the floor: random effects (timed to beats and drops from `PulseDetector`), intros,
  the clock and demo mode in silence, titles from `.trackChanged`, and power-off at quit.
- **Updates come from GitHub releases.** `UpdateFlow` in FaceplateCore checks the latest release at launch and
  daily (`checksForUpdates`), picks the platform's zip, checks it against `SHA256SUMS.txt` with its own SHA-256
  (no CryptoKit on Windows) and says what the menu and settings show. Nothing installs until the user picks it.
  The Mac unpacks with ditto, checks the bundle's id, version and signature, swaps it in with `replaceItemAt` and
  relaunches once the old process has quit. Windows fetches with WinHTTP, unpacks with its own `tar.exe`, renames
  each running file to `.old` (Windows allows renaming, not overwriting), moves the new one in, rolls back on
  failure, and starts the new exe with `-waitFor <pid>`; the next launch deletes the `.old` files. Its version is
  `version.txt` beside the exe. Builds made outside a release (0.0.0, `dev`) never update. Both apps take
  `-installUpdate <zip>` to install a local zip without a release, and CI's Windows smoke test uses it.
- **Track titles need each OS's "now playing".** macOS 15.4 closed MediaRemote to other apps, so the Mac listens
  for Music's and Spotify's distributed notifications (`NowPlayingWatcher`), and other players' titles don't
  show. Windows reads the system media controls through WinRT's COM interfaces in `nowplaying.cpp`.

## Known issues and next steps

- Safari and other WebKit apps play audio through a shared WebKit process, so they can't be picked on their own.
- The window can shift 1–3 pt between launches.
- On the Mac, Size › Resize… outlines the deck and takes clicks even when it's click-through, so its edges can
  be dragged. Windows already resizes from its edges but has no such mode for a click-through deck yet. It would
  need the C layer to draw an outline and to stop being click-through while the mode is on.
- Windows' settings window follows the light theme only, and is checked only by CI's smoke screenshot so far.
- The Windows app is checked only by CI's smoke test so far. Audio capture, per-app capture, click-through
  (layered window plus DirectComposition) and DPI changes across monitors still need a real PC.
- Track titles on Windows are checked only by CI compiling them. The smoke report says whether a track plays.
- Updating on Windows is checked only by CI's smoke test, which installs the packed zip over a copy of the app.
  A real download and the confirmation dialog still need a real PC. Updating needs the app's folder to be one the
  user can change, so a copy extracted into Program Files can't update itself.
- Roadmap: Resize… on Windows for a click-through deck.

## Architecture: shared core, thin platform layers

| Module | Platform | Holds |
| --- | --- | --- |
| `FaceplateCore` | all | Settings and `DeckConfig`, themes and looks, the analyzer and FFT, effects, and `DeckScene`, which decides what every frame shows |
| `FaceplateAudioMac` | macOS | Core Audio process taps |
| `FaceplateRenderMetal` | macOS | Draws `DeckScene`'s items with Metal |
| `Faceplate` | macOS | The app shell: window, menu bar item, menus, settings storage, Open at Login |
| `FaceplateWin32` | Windows | C++: the deck window and tray icon, Direct3D drawing of `DeckScene`'s items, WASAPI loopback (all audio, or one process tree) |
| `FaceplateWindows` | Windows | The app shell in Swift: deck controller, tray menu, settings in `%APPDATA%\Faceplate`, Open at Login |

The boundary is `DeckScene` in FaceplateCore. Each frame it turns audio, effects and settings into `[DrawItem]`:
lit cells with their colors, and label text with positions, each in an already-rotated viewport. A renderer
draws exactly those items and decides nothing. That's why two platforms show the same picture.

## Rules for new features

1. **Put behavior in FaceplateCore.** Anything that decides what is shown, when, or in what color belongs there and
   gets a test, so both platforms get it from one implementation. This includes effects, readouts, layout,
   scheduling, presets and the shape of settings.
2. **FaceplateCore imports only Foundation** (and Synchronization). The test `faceplateCoreImportsOnlyPortableModules`
   enforces it. No AppKit, Metal, CoreAudio or Accelerate.
3. **Draw new visuals with the existing primitives** where possible: lit cells (`DrawItem.Content.cells`),
   label text, and the post-process glow. For example, a clock is drawn as segment cells, not as a new shader.
   A new `DrawItem.Content` case means writing a renderer for every platform, so add one only when the
   primitives can't express the feature, and keep it small.
4. **Platform layers stay thin.** Audio capture, window flags, menus, the settings window, hotkeys and the
   OS's "now playing" API are per platform. Keep their logic to calling the OS and mapping the results into
   FaceplateCore types. Put any rules about what to do with the results in FaceplateCore.
5. **Settings live in `DeckConfig`, and their layout lives in `SettingsLayout`.** A new setting is a field on
   `DeckConfig` plus an item in `SettingsLayout`. The menu and settings window draw the layout and only read and
   write the config, so each platform's UI is just controls bound to shared state. Only what needs the OS, such
   as the running-app list, is a `PlatformSetting` each platform draws itself.
6. **Themes, looks and styles are data.** New look parameters go on `Look` or `SpectrumStyle`, with a tolerant
   decoder default, so saved settings and imported themes keep loading.

When a change can't follow these, say why in the change, and note what the Windows port would need.
