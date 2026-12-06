# VizScreen

A cava-style, 8-bit audio visualiser for your **iOS 16** Home Screen and Lock Screen.

Chunky pixel bars dance along the bottom of your screen while music plays. Tune each screen separately: bars, colour, height and sensitivity, or let the colour follow the cover art of the current track.

## Features

- 8-bit block bars with smooth cava-style fall-off
- Separate settings for the **Home Screen** and **Lock Screen**
- Adjustable number of bars, bar colour, height and sensitivity
- Optional colour that adapts to the track's cover art
- Sits behind your icons and dock, and stays at the bottom of the screen even if you move the dock

## Install

1. Open **Sileo**, **Zebra** or your package manager of choice.
2. Add this repository: **https://miron302.github.io/repo/**
3. Search for **VizScreen** and install it.
4. Respring, then open **Settings → VizScreen**.

Requires a jailbroken device on iOS 16 with PreferenceLoader (installed with most jailbreaks).

## Good to know

- VizScreen listens to the audio that apps play themselves, so it works with apps like Spotify. Apps that hand their audio to the system (such as Apple Music) may not animate the bars.
- After installing, fully close and reopen your music app once.
- Not seeing anything? Turn on **Test Pattern** in the VizScreen settings to check the visualiser is showing.

## Building

1. Install [Theos](https://theos.dev/docs/installation).
2. Clone this repo:
   ```
   git clone https://github.com/miron302/VizScreen.git
   cd VizScreen
   ```
3. Build the package:
   ```
   make package
   ```
   The `.deb` ends up in the `packages/` folder. The project builds **rootless** by default. For a rootful build, delete the `THEOS_PACKAGE_SCHEME` line in the top-level `Makefile`.
4. Install the `.deb` on your device (Filza, or `dpkg -i`), then respring.

## Credits

Made by [miron302](https://github.com/miron302).
