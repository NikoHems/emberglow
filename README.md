<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="">
</p>

<h1 align="center">Emberglow</h1>

<p align="center">
  A menu bar app for macOS that warms and dims your screen,<br>
  from daylight white down to deep red.
</p>

<p align="center">
  <a href="https://github.com/NikoHems/emberglow/actions/workflows/ci.yml"><img src="https://github.com/NikoHems/emberglow/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-lightgrey.svg" alt="macOS 14 or later">
</p>

<p align="center">
  <img src="docs/panel.png" width="260" alt="The Emberglow panel with warmth set to 2700 K">
  <img src="docs/panel-schedule.png" width="260" alt="The panel with the evening schedule on">
  <img src="docs/panel-flicker-free.png" width="260" alt="The panel with flicker-free dimming holding the built-in display">
</p>

## What it does

- **Warmth from 6500 K to 500 K.** One slider takes the screen from its normal white to a red with no green or blue left in it.
- **Dimming past the brightness keys.** A second slider dims the picture itself, so the screen can go darker than the hardware minimum.
- **Presets.** Six built in, from Daylight to Darkroom, and you can save your own.
- **Evening schedule.** The screen warms gradually between two times you choose, holds through the night and returns to daylight in the morning. Changing the warmth by hand pauses the schedule until its next changeover.
- **Flicker-free dimming.** Holds the backlight at full and dims the picture instead, for displays that pulse their backlight to dim.
- **Reduce dithering.** Turns off the pixel dithering macOS applies on Apple silicon.
- **A global shortcut.** <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>D</kbd> turns Emberglow on or off from any app.
- **Every display at once.** The tint covers all connected displays and is put back after sleep and display changes.

## Install

Emberglow needs macOS 14 or later on Apple silicon, and Xcode to build it (it is developed with Xcode 27). There is no prebuilt download yet.

```bash
git clone https://github.com/NikoHems/emberglow.git
cd emberglow
make install
open /Applications/Emberglow.app
```

`make install` builds the app, signs it for the Mac that built it and copies it to `/Applications`. Emberglow then lives in the menu bar and has no Dock icon. To start it with your Mac, tick **Open at login** in its panel.

## How it works

**The tint is a gamma table.** Every display has a table that maps the values in the framebuffer to the values sent to the panel. Emberglow scales the green and blue columns for warmth and all three for brightness. Three things follow from that:

- The tint covers everything on screen, full-screen apps and video included.
- It does not appear in screenshots, recordings or screen sharing, because those read the framebuffer before the table is applied.
- macOS restores the original table when the app quits, so a crash cannot leave the screen tinted.

**Warmth follows a black-body curve.** The channel gains come from [Tanner Helland's curve fit](https://tannerhelland.com/2012/09/18/convert-temperature-rgb-algorithm-code.html), scaled so that 6500 K leaves the picture untouched. The Kelvin figure names a point on that curve. It describes the tint Emberglow applies, not a measurement of the light your panel emits.

**Flicker-free dimming swaps the backlight for the picture.** Many backlights dim by switching on and off quickly. With the option on, Emberglow reads the backlight's level, dims the picture to match, and then raises the backlight to full, so it has nothing to pulse for. A slider named after the display replaces the brightness keys. Turning the option off, or quitting, puts the backlight back at the level you chose. The level is saved, so it survives a closed lid or a crash.

**Reduce dithering flips one switch.** On Apple silicon the display pipeline flickers pixels between neighboring shades to simulate extra color depth. Each framebuffer has an `enableDither` property that turns this off.

Flicker-free dimming and Reduce dithering rely on parts of macOS that Apple does not document: the brightness calls in the DisplayServices framework and the framebuffer's `enableDither` property. Both are looked up when the app runs. If a macOS update removes them, the options disable themselves and the rest of the app keeps working.

## Privacy

- **No network access.** Emberglow contains no networking code. It has no analytics, no update check and no account.
- **Settings stay on your Mac.** It stores its own preferences (warmth, brightness, schedule, presets and options) in the standard macOS defaults for `io.github.nikohems.emberglow`, and nothing else.
- **No permissions.** It does not ask for Accessibility, Screen Recording or Location access. The schedule runs on clock times you set, not on your location.
- **It never reads the screen.** Gamma tables change how the picture is displayed. They give no access to what the picture contains.

## Good to know

- **Flicker-free dimming needs a backlight macOS controls.** That means the built-in display and Apple's own external displays. On other monitors you can get the same result by hand: set the monitor to full brightness in its own menu and dim with Emberglow's Brightness slider.
- **Flicker-free dimming overrules the brightness keys.** While it is on, Emberglow puts the backlight back at full within two seconds of any change. It works best with automatic brightness turned off in System Settings.
- **Dimming the picture costs color depth.** At very low levels, fine gradients show banding. Holding the backlight at full also uses more battery.
- **Night Shift and True Tone stack with Emberglow.** Turn them off if you want the Kelvin figure to be the whole story.
- **Emberglow is a display utility, not a medical device.** It does not diagnose, treat or prevent any condition.

## Development

```bash
make build      # compile a debug build
make test       # run the unit tests
make app        # build build/Emberglow.app
make run        # build the app and launch it
make lint       # check formatting with swift-format
make selftest   # check the display round trip on this Mac
```

`make help` lists every target.

The unit tests cover the color math, the schedule and the flicker-free logic, and never touch a display. `make selftest` does: it writes a faint tint to each display, reads it back and restores it, then runs flicker-free dimming against a simulated backlight. The screen changes for a fraction of a second while it runs.

```
Sources/EmberglowCore   display engine, color math and schedule, no UI
Sources/Emberglow       the menu bar app
Tests/EmberglowCoreTests
scripts                 app bundling and icon generation
```

The screenshots above are rendered offscreen by the app itself (`make screenshots`), so they never capture a real desktop.

## Contributing

Bug reports and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build, test and submit a change. To report a security problem, follow [SECURITY.md](SECURITY.md).

## License

Emberglow is released under the [MIT License](LICENSE).

## Acknowledgements

- [Tanner Helland](https://tannerhelland.com/2012/09/18/convert-temperature-rgb-algorithm-code.html) for the color temperature curve fit.
- [Stillcolor](https://github.com/aiaf/Stillcolor) for documenting the framebuffer's dithering switch.
