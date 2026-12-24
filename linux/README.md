# Camera Shutter Count — Linux

GTK4 edition (Python). Same layout and wording as the macOS app.

## Install (Debian / Ubuntu)

From the repository root:

```bash
sudo apt install ./dist/camera-shutter-count_<version>_all.deb
```

`apt` also installs `exiftool`, which is what reads the shutter count from RAW/JPEG files.
`python3-gphoto2` is recommended for the (experimental) USB mode.

## Run from a checkout

```bash
sudo apt install python3-gi gir1.2-gtk-4.0 libimage-exiftool-perl python3-gphoto2
python3 bin/camera-shutter-count
```

## What it does

- **Photo files** (CR3, CR2, NEF, ARW, RAF, DNG, JPG): drag them in or use "選取照片". Needs exiftool.
- **USB (experimental)**: reads the shutter-counter entry that libgphoto2 exposes for the connected camera.
  Only get-config calls are used; nothing is ever written, captured or deleted (a test enforces this).
  Many newer bodies do not expose a counter over USB; use a photo file for those.
- **History**: stored in `~/.local/share/camera-shutter-count/history.json` (private, 500 entries). CSV/JSON export.
- **Updates**: off by default, so the app makes no network connection. Set `"check_updates": true` in
  `~/.config/camera-shutter-count/config.json` and it asks GitHub for the latest release at start-up and shows a
  notice. It never downloads or installs anything by itself.

## Development

```bash
python3 -m unittest discover -s tests          # logic tests, no display needed
GSK_RENDERER=cairo xvfb-run -a python3 tools/screenshot.py out.png --tab history   # headless screenshot
python3 tools/prepare_assets.py                # regenerate icons/logos from ../Resources/IconSources (run from repo root)
python3 ../scripts/export_models_json.py       # regenerate the model database from the Swift source (repo root)
packaging/build_deb.sh                         # build dist/camera-shutter-count_<version>_all.deb
```
