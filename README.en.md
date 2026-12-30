<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Camera Shutter Count icon">
</p>

<h1 align="center">Camera Shutter Count</h1>

<p align="center">
  Reads a camera's shutter count from its photo files and compares it with the rated life of that model.<br>
  For macOS (SwiftUI) and Linux (GTK4).
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#features">Features</a> ·
  <a href="#what-it-can-and-cannot-read">What it can read</a> ·
  <a href="#updates-and-going-back">Updates and going back</a> ·
  <a href="README.md">繁體中文</a>
</p>

<p align="center">
  <img src="docs/images/report.png" alt="The macOS app after reading a CR2 photo: camera model, shutter count, rated life and how much of it is used" width="645">
</p>

<p align="center">The serial number, file name and counts in the picture are made up. The interface is in Traditional Chinese.</p>

> **There is no release yet.** Nothing can be downloaded, so [build it from source](#build-and-test).

## Requirements

| | macOS | Linux |
|---|---|---|
| System | macOS 13 or later, Apple silicon or Intel | Debian or Ubuntu (not Ubuntu 20.04) |
| To read photo files | exiftool 12.38 or later, installed by you | exiftool 12.38 or later, installed by `apt` |
| To build | Swift 5.9 or later | Python 3 |

## Install

### macOS

1. Get the source and run `./package_app.sh`. Open the `.dmg` in `dist/` and drag the app into Applications.
2. The app is not notarized by Apple. If the `.dmg` came from another computer, macOS may block the first launch. On macOS 15 or later, go to System Settings > Privacy & Security and press Open Anyway. On macOS 13 and 14, right-click the app and choose Open.
3. Install exiftool with `brew install exiftool`, or use the package from [exiftool.org](https://exiftool.org).

### Linux

Run `linux/packaging/build_deb.sh` from the project root, then:

```bash
sudo apt install ./dist/camera-shutter-count_<version>_all.deb
```

USB mode also needs `python3-gphoto2`. More in [linux/README.md](linux/README.md).

## Features

- **Photo files**: drop in or pick a CR3, CR2, NEF, ARW, RAF, DNG or JPG file to see the shutter count, model and serial number.
- **Rated life**: 64 models from Canon, Nikon, Sony, Fujifilm, Pentax and Ricoh, collected from public information and meant as a reference. For other models the app shows the count only.
- **History**: up to 500 readings with search, filters, CSV and JSON export, and a chart of the counts of one camera body.
- **USB (experimental)**: Canon and Nikon on macOS. On Linux it works only for models where libgphoto2 offers a shutter counter.

## What it can and cannot read

- Some models, mostly newer mirrorless bodies, do not store a shutter count in the photo at all. The app says so.
- Some new Sony bodies need exiftool 13.19 or later, and some store the count encrypted.
- The USB flow has not been confirmed from start to finish with a real camera. Only the message format of the Canon EOS 5D Mark IV was checked against real data.
- **Use photo files for newer Canon bodies, not USB.** In a test, an EOS 90D froze with Err 70 after the first command of Canon's service channel and needed its battery removed. That channel is now open to the 5D Mark IV only, but on macOS every Canon body still receives one standard read command when you press the read button.
- The Nikon Z8, Z9 and Sony α9 III have no mechanical shutter, so the wear figure means little for them.

## Safety and privacy

- Every USB command passes one check that lets only read commands through. Tests cover it.
- exiftool runs without a shell, with limits on time and output size.
- Readings stay on your computer. The app uploads nothing.

## Updates and going back

- To update, run `git pull` and build again. A macOS app you build yourself has its update check turned off and makes no network connection. On Linux the check is off until you turn it on.
- Changes are listed in [CHANGELOG.md](CHANGELOG.md) and in the [commit history](https://github.com/liaw-boy/CameraShutterCount/commits/main).
- To go back, find the commit with `git log --oneline`, run `git checkout COMMIT` and build again. `git checkout main` returns to the latest code.
- Before changing versions you can export the history as CSV or JSON.

## Build and test

```bash
# macOS
swift test
./package_app.sh           # universal .app, plus zip and dmg in dist/

# Linux
cd linux
python3 -m unittest discover -s tests
packaging/build_deb.sh
```

## Licence

[MIT](LICENSE). Third-party material is listed in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md). Brand names and logos belong to their owners and only show which cameras the tool can read. This project is not connected with those companies.
