# NeonDeck

A floating car-stereo spectrum display. The Mac app ships now. A Windows app is planned, written in Swift and
sharing NeonCore, so every feature is designed to be shared first.

## Build and test

- `swift run NeonCoreTests` runs the tests. `swift test` exits 0 here without running anything.
- `scripts/bundle.sh --open` builds, signs and opens `build/NeonDeck.app`. Each rebuild makes macOS ask for
  audio permission again.

## Architecture: shared core, thin platform layers

| Module | Platform | Holds |
| --- | --- | --- |
| `NeonCore` | all | Settings and `DeckConfig`, themes and looks, the analyzer and FFT, effects, and `DeckScene`, which decides what every frame shows |
| `NeonAudioMac` | macOS | Core Audio process taps. Windows counterpart: `NeonAudioWindows` (WASAPI process loopback) |
| `NeonRenderMetal` | macOS | Draws `DeckScene`'s items with Metal. Windows counterpart: `NeonRenderD3D` |
| `NeonDeck` | macOS | The app shell: window, menu bar item, menus, settings storage, Open at Login |

The boundary is `DeckScene` in NeonCore. Each frame it turns audio, effects and settings into `[DrawItem]`:
lit cells with their colors, and label text with positions, each in an already-rotated viewport. A renderer
draws exactly those items and decides nothing. That's why two platforms show the same picture.

## Rules for new features

1. **Put behavior in NeonCore.** Anything that decides what is shown, when, or in what color belongs there and
   gets a test, so both platforms get it from one implementation. This includes effects, readouts, layout,
   scheduling, presets and the shape of settings.
2. **NeonCore imports only Foundation** (and Synchronization). The test `neonCoreImportsOnlyPortableModules`
   enforces it. No AppKit, Metal, CoreAudio or Accelerate.
3. **Draw new visuals with the existing primitives** where possible: lit cells (`DrawItem.Content.cells`),
   label text, and the post-process glow. For example, a clock is drawn as segment cells, not as a new shader.
   A new `DrawItem.Content` case means writing a renderer for every platform, so add one only when the
   primitives can't express the feature, and keep it small.
4. **Platform layers stay thin.** Audio capture, window flags, menus, the settings window, hotkeys and the
   OS's "now playing" API are per platform. Keep their logic to calling the OS and mapping the results into
   NeonCore types. Put any rules about what to do with the results in NeonCore.
5. **Settings live in `DeckConfig`.** Menus and a future settings window only read and write it, so each
   platform's UI is just controls bound to shared state.
6. **Themes, looks and styles are data.** New look parameters go on `Look` or `SpectrumStyle`, with a tolerant
   decoder default, so saved settings and imported themes keep loading.

When a change can't follow these, say why in the change, and note what the Windows port would need.
