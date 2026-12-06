<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/wordmark-dark.png">
    <img src="docs/brand/wordmark-light.png" alt="Faceplate" width="820">
  </picture>
</p>

<p align="center"><strong>The glowing spectrum display from a 90s car stereo, floating on your screen.</strong></p>

Remember the head units with the neon-blue graphic equalizer that danced to every song? Faceplate puts that display on your desktop. It listens to whatever your computer is playing, whether that's Spotify, YouTube, a game or everything at once, and draws it as lit segments with glowing peak caps on a perspective floor. Its look is inspired by the late-90s JDM head units, with their light shows, bass trails and dot-matrix readouts.

<p align="center"><img src="docs/demo.gif" alt="Faceplate on a desktop: first the Head Unit theme in the bottom-left corner with bars growing up, then the Magenta theme as a column in the top-right corner with bars growing left. Each plays the power-on animation, then the bars, peak caps and bass trail move to the music."></p>

The deck lives at the edge of your screen, its base against the edge and the bars growing in. The background is off here, so only the light floats over your windows.

## Where it's at

- **macOS and Windows:** [download it](#download) or build it yourself. Both apps share one core (audio analysis, effects, themes, settings, and what every frame shows), so the display and the settings are the same on both.
- **Next up:** Resize… on Windows. See [What's next](#whats-next).

## Features

- **Listens to any app, or all of them.** Show all system audio, or pick a single app from the menu bar. If you choose Spotify, the bars follow only Spotify, even while a YouTube video plays.
- **The head-unit look.** Segmented bars with a neon glow that bleeds into neighboring segments, a short afterglow when they switch off, white peak caps that hold and then fall, a red bass trail that carries the beat across the floor from left to right, and faint scanlines. When the music stops suddenly, the bars collapse and the peak caps hang in place, then blink out one by one.
- **A different intro each time.** At launch and when you switch sources, one of three intros plays at random: the power-on show, a spiral that spins out from the middle, or FACEPLATE scrolling across in dot-matrix letters. Quitting plays a power-off: the floor folds to a line and shrinks to a point.
- **A clock when it's quiet.** When nothing is playing, the time decodes in from flickering dots and shows in dot-matrix segments, in 12- or 24-hour style. Each new minute rolls the digits that change, like an odometer. Music brings the bars straight back.
- **Track titles.** When a new song starts, its title scrolls across the deck once, the way head units showed CD text. On a Mac this works with Music and Spotify. On Windows it works with any player that shows up in the volume flyout.
- **Floats over everything.** It stays on top of your other windows, on every desktop and over full-screen apps. Drag it anywhere. Turn on click-through and you can work underneath it.
- **Transparent by default.** Only the bars float over your desktop. Set Background to Unlit Cells to show the display's purple unlit grid behind the bars, or to Panel to put it on dark glass shaped like the floor, so the deck stays readable over any wallpaper.

  <p align="center"><img src="docs/faceplate.png" alt="Faceplate on its own with the background off: cyan bars, white peak caps, a red bass trail and frequency labels"></p>

- **Extras.** Side meters climb green, amber and red up both sides of the floor, and the bass trail streams out of the left one. Scene pictures (a skyline, mountains, a sunset) appear behind the bars now and then.
- **Any size.** Pick Small to Extra Large, or drag the edges to any size. Bigger decks show more, finer segments, so they stay crisp instead of blurring.
- **Fits on the side of your screen.** Rotate the bars to grow up, down, left or right, then park a tall column at the edge of your display.

- **Tuck it into the menu bar.** Hide the deck when you want your screen back. The menu bar icon turns into a tiny live spectrum with peak caps, so the music still has its lights.
- **Light shows that follow the music.** Every so often a wave, a scanner sweep, a sparkle or a ripple passes through in accent colors, like the demo animations on old stereos. They land on the beat, and a drop in the music can bring one in early. Choose how often they play and which styles you like, or turn them off.
- **Demo mode.** Like a stereo in a showroom: after two minutes of silence, the deck plays its effects in turn with the clock between them. Pick a longer delay, or turn it off, in Settings.
- **A settings window.** The menu bar keeps the everyday controls. Everything else, from opacity to effects, is in Settings.
- **Themes.** Head Unit cyan, Amber VFD, Green VFD and Magenta. Each theme has its own colors and its own glow, afterglow and scanlines, tuned so its segments stay crisp.
- **Share themes.** Import themes, display styles and scene pictures from a file, or export the theme you've tuned to share it. Files are plain JSON, so you can write your own: [docs/themes](docs/themes/README.md) explains the format and has an example to try.
- **Tune the glow.** Sliders adjust the glow, afterglow and scanlines to taste. Each theme remembers its own settings, and Reset to Theme Default puts them back.
- **Frequency labels.** An optional strip under the bars marks 60 Hz up to 16K, the way the real units did.
- **Light on your battery.** When nothing is playing, Faceplate stops redrawing, and the clock costs nothing while it sits still. A 30 fps Battery Saver mode is in Settings. With the deck hidden and the plain menu bar icon, Faceplate stops listening altogether.

**Coming from NeonDeck?** Faceplate is its new name. The first launch picks up your NeonDeck settings, and on Windows its Open at Login entry. On a Mac, turn Open at Login on again in Settings, and you can delete the old NeonDeck app.

## Requirements

- **Mac:** macOS 15 (Sequoia) or later, with Metal graphics. Every Mac that runs macOS 15 has it.
- **PC:** 64-bit Windows 10 or 11 with DirectX 11 graphics. Picking a single app to listen to needs Windows 11, or a recent Windows 10 update.

## Download

Get the latest version from the [Releases page](https://github.com/mitchjd/faceplate/releases/latest).

**On a Mac**, download `Faceplate-…-mac.zip`, open it, and drag Faceplate into your Applications folder.
The app isn't notarized by Apple yet, so the first time you open it macOS says it can't check it for malicious
software. Click **Done**, then open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
When Faceplate asks to record system audio, click **Allow**.

**On a PC**, download `Faceplate-…-windows-x64.zip`, right-click it and choose **Extract All**, then open the
`Faceplate` folder and run `Faceplate.exe`. Keep the files next to it: they're what it needs to run. The app isn't
signed yet, so Windows SmartScreen may warn about an unrecognized app. Click **More info**, then **Run anyway**.

### Updating

Faceplate checks for a new version when it starts and once a day. When there is one, the menu shows
**Install Update…**. Choose it, and Faceplate downloads the new version, checks it arrived whole, replaces itself
and restarts, with your settings as they were. You can also check from **Settings > General > Updates**, or turn
the daily check off there. On a Mac, keep Faceplate in your Applications folder so it can replace itself.

Versions before 0.5.0 can't update themselves: download 0.5.0 by hand once, and it updates from then on.

## Build it yourself

On a Mac it takes a couple of minutes.

1. Install Apple's command line developer tools, if you don't have them:

   ```sh
   xcode-select --install
   ```

2. Get the code and build the app:

   ```sh
   git clone https://github.com/mitchjd/faceplate.git
   cd faceplate
   scripts/bundle.sh --open
   ```

   This builds `build/Faceplate.app` and opens it. Drag it into your Applications folder if you'd like to keep it.

3. **Allow audio access.** The first time Faceplate opens, macOS asks whether it may record system audio. Click **Allow**. Faceplate needs this permission to see what's playing. It doesn't record or save any audio.

On Windows, install [Swift for Windows](https://www.swift.org/install/windows/), then run
`scripts\package-windows.ps1` from the repository folder. It builds the app and packs it into `build\Faceplate`.

## Using Faceplate

Faceplate lives in your menu bar, and it has no Dock icon. While the deck is hidden, its icon becomes a tiny live spectrum in the theme's colors. Click it for the everyday controls:

<p align="center"><img src="docs/menubar.gif" alt="Faceplate's menu bar icon showing live cyan bars, with its menu open: Show Deck, Listen To and the apps playing audio, Theme, Background, Click Through, Settings and Quit" width="480"></p>


| Menu item | What it does |
| --- | --- |
| **Hide Deck / Show Deck** | Put the deck away, or bring it back. While it's hidden, the menu bar icon can show live bars. |
| **Listen To** | All system audio, or one app. Apps playing right now show a ♪. |
| **Theme** | Switch between the built-in themes. |
| **Show Background** | Show the dark glass panel and unlit grid, or float the bars on their own. |
| **Click Through** | Let clicks pass through to the windows underneath. Turn it off here when you want to move the deck again. |
| **Settings…** (⌘,) | Open the settings window for everything else. |

The settings window has five pages:

<p align="center"><img src="docs/settings.png" alt="The settings window's Display page: theme, background, frequency labels, bass trail, side meters, clock and track titles" width="540"></p>

| Page | What's on it |
| --- | --- |
| **General** | Listen To, Always on Top, Click Through, opacity, size, orientation, Open at Login and frame rate. |
| **Display** | The theme, the background, frequency labels, the bass trail, side meters, the clock and track titles, and importing and exporting themes. |
| **Look** | Sliders for glow, afterglow and scanlines. Each theme keeps its own. |
| **Effects** | How often random effects play (or Off) and whether they follow the music, which styles and scene pictures, demo mode, the intros and power-off animation, and Play Now. |
| **Menu Bar** | A plain icon, live bars while the deck is hidden (the default), or live bars all the time, and how wide the live bars are. |

Checkboxes in the menu stay open when you click them, so you can change several things at once.

**On Windows**, Faceplate lives in the notification area by the clock. Click its icon, or right-click the deck,
for the same menu, and choose **Settings…** for the settings window, with the same pages.
If the icon is hidden, click the arrow by the clock to find it.
Running `Faceplate.exe` again while it's running brings back a hidden deck.

**Tips**

- Drag the deck from anywhere on its bars to move it.
- Faceplate remembers its position, size and settings between launches.
- Before turning on **Open at Login**, move Faceplate into your Applications folder, so macOS opens it from a place that won't change.
- If the deck is hidden and you can't find the Faceplate icon (a full menu bar hides icons that don't fit), open Faceplate again from your Applications folder and the deck comes back.
- If the app you picked closes, Faceplate shows all system audio until you open that app again, then switches back to it by itself.

## Privacy

Faceplate analyzes audio on your Mac as it plays, turning it into bar heights. It doesn't record, save or send audio anywhere. The only time it connects to the internet is to ask GitHub for the latest release and download it, which you can turn off in **Settings > General > Updates**. It sends nothing about you or your Mac beyond what any web request carries.

## Known limitations

- **Safari and some other apps can't be picked on their own yet.** Safari, Raycast and other apps built on Apple's WebKit play sound through a shared system process, so Faceplate can't tell them apart. Choose **All System Audio** to see them. Chrome, Spotify, Music and most other apps work fine.
- **Track titles on a Mac come only from Music and Spotify.** Since macOS 15.4, other apps can't read what the system says is playing, and only those two players announce their tracks to other apps.
- **Rebuilding asks for permission again.** If you build Faceplate from source more than once, macOS treats each build as a new app and asks for audio access again. Releases are all signed with the same certificate, so updating keeps the permission, except the first update from 0.4.0 or earlier, which asks once more.

## What's next

- **Resize… on Windows**, so a click-through deck's edges can be dragged, as they can on the Mac.

## Contributing

Ideas, bug reports and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how. Faceplate is a Swift package whose Mac and Windows apps share most of their code:

- **FaceplateCore** holds everything both platforms share: settings, themes, audio analysis, effects, and what each frame of the display shows.
- **FaceplateAudioMac** captures the audio.
- **FaceplateRenderMetal** draws the display.
- **Faceplate** is the Mac app itself.
- **FaceplateWin32** captures audio, draws the display and runs the windows and tray icon on Windows, in C++.
- **FaceplateWindows** is the Windows app itself.

New features go into FaceplateCore wherever they can, so they work on every platform. [CLAUDE.md](CLAUDE.md) explains the rules.

Run the tests with:

```sh
swift run FaceplateCoreTests
```

The command line tools run tests this way instead of `swift test`, because `swift test` doesn't run them there.
On Windows, `swift test` works.

For debugging audio capture, `swift run FaceplateProbe list` shows which apps are making sound, and `swift run FaceplateProbe system` draws the bars as text in your terminal.

## License

Faceplate is released under the [MIT license](LICENSE).
