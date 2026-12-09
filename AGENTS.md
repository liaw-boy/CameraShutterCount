# CameraShutterCount

Cross-platform camera shutter count & lifespan tool: macOS (SwiftUI + ImageCaptureCore + Sparkle) and Linux (Python GTK4 + libgphoto2).

## Build & Verify
- macOS tests: `swift test`
- macOS build: `swift build`
- macOS app packaging: `./package_app.sh` (release flow: `./release.sh`, version in `VERSION`)
- Linux tests: `python3 -m pytest linux/tests` (or `python3 -m unittest discover -s linux/tests`)

## Layout
- `Sources/CameraShutterCore/` — Core parsing, USB protocol, shutter lifespan DB
- `Sources/CameraShutterCount/` — macOS SwiftUI app entry & UI
- `Tests/CameraShutterCountTests/` — Swift unit & safety tests
- `linux/csc/` & `linux/tests/` — Linux GTK4 app & AST/unit tests

## Non-Negotiable Safety Rules
- **USB read-only gate**: All USB camera commands must pass through the centralized allowlist. Only read opcodes and Canon's three read-only factory commands (`MonOpen`, `MonClose`, `MonReadAndGetData`) are allowed. Never expand Canon DIGIC 6+ MPU channel to unverified bodies (EOS 90D crashed with Err 70).
- **exiftool execution**: Never invoke via shell; always pass `--` before user file paths, verify binary name/permissions/version (`>= 12.38`), and enforce stdout size + timeout limits.
- **No guessed specs**: Never estimate or fabricate rated shutter life for camera models not in the verified database.
- **Privacy**: Keep history strictly local; Linux data stays under `~/.local/share/camera-shutter-count/` with `0600` permissions.
