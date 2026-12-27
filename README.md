# TocaPad

**Control your Mac without reaching for the keyboard. Slide your trackpad's edges for volume and brightness, double-tap a corner for any shortcut. Free and open source.**

No account, no analytics. The only thing TocaPad sends anywhere is a daily check for a new
version on GitHub.

Slide one finger up or down the **right edge** of the trackpad for volume, or the **left
edge** for brightness. A level appears at the top right of the screen as you slide, like
the one the keyboard keys show.

Slide left or right along the **bottom edge** to move through the apps in your Dock. A strip
of their icons appears at the bottom of the screen, with the highlighted one magnified; lift
your finger to open it, or put down a second finger to cancel.

<img src="docs/dock.png" width="362" alt="The strip of Dock app icons with Notes highlighted and magnified">

<img src="docs/menu.png" width="340" alt="TocaPad's menu on the Levels tab: brightness at 78% and volume at 62% drawn up the edges of a small trackpad, with haptic feedback and sensitivity, and tabs for Edges, Corners and General"> <img src="docs/settings-dark.png" width="340" alt="TocaPad's Edges tab in dark mode: an edge for volume and for brightness, ignore while typing, bottom quarter only, cursor freeze and edge width">

## What it does

- **Volume on the right, brightness on the left,** sliding up or down with one finger. A
  second finger cancels, so scrolling and other gestures still work.
- **Dock apps on the bottom edge:** Finder, the apps kept in your Dock and any others that
  are running. A slide that starts at the very bottom of the trackpad picks an app rather
  than moving the pointer; turn it off under Edges if that gets in the way.
- **Choose the edges:** put each control on the left, right, top or bottom edge, or turn it
  off. The top and bottom edges slide left and right.
- **Hold ⌘ to use edges** (off by default): slides count only while Command is down.
- **Ignore while typing** (on by default): an edge touch that starts just after a key press
  does nothing, so a resting palm can't change the volume.
- **Haptic feedback:** a light tick under your finger at each step, on Force Touch trackpads.
- **Cursor freeze:** the pointer stays where it was while you slide.
- **Fine steps:** hold Shift-Option while sliding.
- **Corner taps** (all off by default): double-tap a corner of the trackpad to mute, play or
  pause, skip a track, open Mission Control, show the desktop, lock the screen, take a
  screenshot, open an app, or press a keyboard shortcut you record. With tap to click on,
  the same double tap is also a double-click where the pointer is.
  With tap to click on, a double-click on something in that corner mutes too, which is why
  it starts off.
- **Bottom quarter only:** only the lower part of the left and right edges responds, if you
  rest your fingers on the trackpad's sides.
- **Sensitivity** and **edge width** sliders, and **Open at login**.
- **Hide the menu bar icon** if you like: TocaPad keeps working, and opening it again from
  Applications or Spotlight shows its menu.
- The menu has four tabs: **Levels**, **Edges**, **Corners** and **General** (⌘1–⌘4).
- Works with the built-in trackpad and a Magic Trackpad, including one connected after
  TocaPad starts.

## What it can't do

- **Brightness** works on the built-in display and Apple displays. Most other monitors
  don't accept brightness changes from macOS, so the menu shows "Not adjustable".
- **Volume** can't be changed on outputs that set it on the device itself (many HDMI and
  some USB outputs). The menu shows "Not adjustable" there too.
- TocaPad reads the trackpad through MultitouchSupport and sets brightness through
  DisplayServices. These are parts of macOS that Apple doesn't document, so a macOS update
  could break them. TocaPad checks for a new version once a day so a fix reaches you.

## Download

### macOS 13 or later, Apple silicon (M1 and newer)

Download `TocaPad-<version>-Installer.dmg` from the [latest release](../../releases/latest)
or from [guruhat.com/apps/tocapad](https://guruhat.com/apps/tocapad/), open it, and drag
`TocaPad.app` onto Applications.

Or with Homebrew:

```sh
brew install --cask getguruhat/tap/tocapad
```

The app isn't notarized by Apple, so macOS blocks the first launch. Open **System Settings ›
Privacy & Security** and click **Open Anyway** (once). TocaPad is open source: you can read
every line or build it yourself.

Sliding needs no permissions. Media keys and keyboard shortcuts on a corner are sent as key
presses, which macOS only allows with Accessibility access; TocaPad asks for it the first time
you choose one of those, and nothing else needs it.

## Privacy

Your settings are stored on your Mac, in `~/Library/Preferences/com.guruhat.tocapad.plist`.
TocaPad doesn't record what you touch. Once a day it asks GitHub's public API for the
latest release of this repository, which tells GitHub your IP address, as any web request
does. See the [privacy policy](https://guruhat.com/apps/tocapad/privacy/).

## Build from source

Needs Xcode or the Command Line Tools (Swift 5.9 or later).

```sh
./build-app.sh            # TocaPad.app and TocaPad-<version>-Installer.dmg
./build-app.sh --no-dmg   # just TocaPad.app
swift make-icon.swift     # redraw icon.png and AppIcon.icns
TocaPad.app/Contents/MacOS/TocaPad --snapshot docs   # redraw the README pictures
```

| File | What it does |
| --- | --- |
| `Multitouch.swift` | Reads finger positions from every trackpad and notices trackpads coming and going |
| `EdgeEngine.swift` | Turns edge slides and corner taps into volume, brightness and mute; the saved settings |
| `SystemControls.swift` | Volume and mute through Core Audio; brightness through DisplayServices |
| `HUD.swift` | The level shown while sliding |
| `DockSwitcher.swift` | The Dock's apps: reading them, the strip shown while sliding, opening one |
| `main.swift` | The menu bar item and its panel |
| `Menu.swift` | The menu and Settings pages |
| `Corners.swift` | Corner taps: the corners, the actions and running them |
| `About.swift`, `UpdateChecker.swift`, `Snapshot.swift` | About window, daily update check, README pictures |

## License

MIT. See [LICENSE](LICENSE). From [GuruHat](https://guruhat.com).
