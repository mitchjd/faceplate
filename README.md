# NeonDeck

**The glowing spectrum display from a 2000s car stereo, floating on your Mac.**

Remember the head units with the neon-blue graphic equalizer that danced to every song? NeonDeck puts that display on your desktop. It listens to whatever your Mac is playing, whether that's Spotify, YouTube, a game or everything at once, and draws it as lit segments with glowing peak caps on a perspective floor. Its look follows the Kenwood DPX-990MD, a 1998 CD and MiniDisc head unit.

![NeonDeck on a desktop: first the Head Unit theme in the bottom-left corner with bars growing up, then the Magenta theme as a column in the top-right corner with bars growing left. Each plays the power-on animation, then the bars, peak caps and bass trail move to the music.](docs/demo.gif)

The deck lives at the edge of your screen, its base against the edge and the bars growing in. The background is off here, so only the light floats over your windows.

## Where it's at

- **macOS:** working day to day. There's no download yet, so you [build it yourself](#install) in a couple of minutes.
- **Windows:** planned. Most of NeonDeck (audio analysis, effects, themes, settings, and what every frame shows) lives in a shared core, so the Windows app will only add its own audio capture, drawing and windows.
- **Next up:** a clock and track title, importing your own themes, and a downloadable build. See [What's next](#whats-next).

## Features

- **Listens to any app, or all of them.** Show all system audio, or pick a single app from the menu bar. If you choose Spotify, the bars follow only Spotify, even while a YouTube video plays.
- **The head-unit look.** Segmented bars with a neon glow that bleeds into neighboring segments, a short afterglow when they switch off, white peak caps that hold and then fall, a red bass trail that carries the beat across the floor from left to right, and faint scanlines. When the music stops suddenly, the bars collapse and the peak caps hang in place, then blink out one by one.
- **Power-on show.** At launch and when you switch sources, the floor pulses, fills in two colors and clears, like the head unit loading a disc.
- **Floats over everything.** It stays on top of your other windows, on every desktop and over full-screen apps. Drag it anywhere. Turn on click-through and you can work underneath it.
- **Transparent by default.** Only the bars float over your desktop. Switch on the background for a dark glass panel shaped like the floor, with the purple unlit grid glowing behind the bars, so the deck stays readable over any wallpaper.

  ![NeonDeck on its own with the background off: cyan bars, white peak caps, a red bass trail and frequency labels](docs/neondeck.png)

- **Extras.** Side meters climb green, amber and red up both sides of the floor, and the bass trail streams out of the left one. Scene pictures (a skyline, mountains, a sunset) appear behind the bars now and then.
- **Fits on the side of your screen.** Rotate the bars to grow up, down, left or right, then park a tall column at the edge of your display.

  <img src="docs/neondeck-vertical.png" alt="NeonDeck turned sideways as a tall column" width="120">

- **Tuck it into the menu bar.** Hide the deck when you want your screen back. The menu bar icon turns into a tiny live spectrum with peak caps, so the music still has its lights.
- **Random light shows.** Every so often a wave, a scanner sweep, a sparkle or a ripple passes through in accent colors, like the demo animations on old stereos. Choose how often they play and which styles you like, or turn them off.
- **A settings window.** The menu bar keeps the everyday controls. Everything else, from opacity to effects, is in Settings.
- **Themes.** Head Unit cyan, Amber VFD, Green VFD and Magenta. Each theme has its own colors and its own glow, afterglow and scanlines, tuned so its segments stay crisp.
- **Tune the glow.** Sliders adjust the glow, afterglow and scanlines to taste. Each theme remembers its own settings, and Reset to Theme Default puts them back.
- **Frequency labels.** An optional strip under the bars marks 60 Hz up to 16K, the way the real units did.
- **Light on your battery.** When nothing is playing, NeonDeck stops redrawing. A 30 fps Battery Saver mode is in Settings. With the deck hidden and the plain menu bar icon, NeonDeck stops listening altogether.

## Requirements

- macOS 15 (Sequoia) or later
- A Mac with Metal graphics. Every Mac that runs macOS 15 has it.

## Install

NeonDeck doesn't have a download yet, so for now you build it yourself. It takes a couple of minutes.

1. Install Apple's command line developer tools, if you don't have them:

   ```sh
   xcode-select --install
   ```

2. Get the code and build the app:

   ```sh
   git clone https://github.com/mitchjd/neondeck.git
   cd neondeck
   scripts/bundle.sh --open
   ```

   This builds `build/NeonDeck.app` and opens it. Drag it into your Applications folder if you'd like to keep it.

3. **Allow audio access.** The first time NeonDeck opens, macOS asks whether it may record system audio. Click **Allow**. NeonDeck needs this permission to see what's playing. It doesn't record or save any audio.

## Using NeonDeck

NeonDeck lives in your menu bar, and it has no Dock icon. While the deck is hidden, its icon becomes a tiny live spectrum in the theme's colors. Click it for the everyday controls:

<img src="docs/menubar.gif" alt="NeonDeck's menu bar icon showing live cyan bars, with its menu open: Show Deck, Listen To and the apps playing audio, Theme, Background, Click Through, Settings and Quit" width="480">


| Menu item | What it does |
| --- | --- |
| **Hide Deck / Show Deck** | Put the deck away, or bring it back. While it's hidden, the menu bar icon can show live bars. |
| **Listen To** | All system audio, or one app. Apps playing right now show a ♪. |
| **Theme** | Switch between the built-in themes. |
| **Show Background** | Show the dark glass panel and unlit grid, or float the bars on their own. |
| **Click Through** | Let clicks pass through to the windows underneath. Turn it off here when you want to move the deck again. |
| **Settings…** (⌘,) | Open the settings window for everything else. |

The settings window has five pages:

<img src="docs/settings.png" alt="The settings window's Display page: theme, background, frequency labels, bass trail and side meters" width="540">

| Page | What's on it |
| --- | --- |
| **General** | Listen To, Always on Top, Click Through, opacity, size, orientation, Open at Login and frame rate. |
| **Display** | The theme, the background, frequency labels, the bass trail and side meters. |
| **Look** | Sliders for glow, afterglow and scanlines. Each theme keeps its own. |
| **Effects** | How often random effects play (or Off), which styles and scene pictures, the power-on animation, and Play Now. |
| **Menu Bar** | A plain icon, live bars while the deck is hidden (the default), or live bars all the time, and how wide the live bars are. |

Checkboxes in the menu stay open when you click them, so you can change several things at once.

**Tips**

- Drag the deck from anywhere on its bars to move it.
- NeonDeck remembers its position, size and settings between launches.
- Before turning on **Open at Login**, move NeonDeck into your Applications folder, so macOS opens it from a place that won't change.
- If the deck is hidden and you can't find the NeonDeck icon (a full menu bar hides icons that don't fit), open NeonDeck again from your Applications folder and the deck comes back.
- If the app you picked closes, NeonDeck shows all system audio until you open that app again, then switches back to it by itself.

## Privacy

NeonDeck analyzes audio on your Mac as it plays, turning it into bar heights. It doesn't record, save or send audio anywhere, and it doesn't connect to the internet.

## Known limitations

- **Safari and some other apps can't be picked on their own yet.** Safari, Raycast and other apps built on Apple's WebKit play sound through a shared system process, so NeonDeck can't tell them apart. Choose **All System Audio** to see them. Chrome, Spotify, Music and most other apps work fine.
- **Rebuilding asks for permission again.** If you build NeonDeck from source more than once, macOS treats each build as a new app and asks for audio access again.

## What's next

- **Import your own themes, effects and display styles.** Themes, styles and the look are already stored as plain data, ready for sharing.
- **A clock and the current track title**, shown head-unit style next to the bars.
- **A downloadable app**, so you don't have to build it yourself.

## Contributing

Ideas, bug reports and pull requests are welcome. NeonDeck is a Swift package built so a Windows version can share most of it:

- **NeonCore** holds everything both platforms share: settings, themes, audio analysis, effects, and what each frame of the display shows.
- **NeonAudioMac** captures the audio.
- **NeonRenderMetal** draws the display.
- **NeonDeck** is the Mac app itself.

New features go into NeonCore wherever they can, so they work on every platform. [CLAUDE.md](CLAUDE.md) explains the rules.

Run the tests with:

```sh
swift run NeonCoreTests
```

The command line tools run tests this way instead of `swift test`, because `swift test` doesn't run them there.

For debugging audio capture, `swift run NeonProbe list` shows which apps are making sound, and `swift run NeonProbe system` draws the bars as text in your terminal.

## License

No license has been chosen yet.
