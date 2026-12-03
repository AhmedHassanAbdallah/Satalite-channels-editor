# Universal Channel Editor

An offline-first Android app for reading, editing and managing channel lists of satellite receivers and smart TVs. It uses a pluggable format engine and never modifies the original file.

> **Status (phase 4):**
> - The format engine is implemented and covered by automated tests.
> - Supported formats: **Enigma2** (lamedb v4: read/write; v5: read), **GX `.chl`** (read/write),
>   **Sunplus db15 `.bin`** (read; channel write: rename, order, delete, lock, skip, favourites). No written file
>   has been tested on a receiver yet.
> - The Android app builds in CI (GitHub Actions) and installs on a phone.
> - Still unsupported from the reference archive: GX `.sdx`, SIPDB, flash images (see `docs/COMPATIBILITY.md`).

- Architecture and engineering analysis (Arabic): [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
- What is supported and how it was verified: [`docs/COMPATIBILITY.md`](docs/COMPATIBILITY.md)
- Format notes: [`Enigma2`](docs/formats/enigma2.md), [`GX .chl`](docs/formats/gx-chl.md), [`Sunplus db15`](docs/formats/sunplus-db15.md)
- Phases: [`docs/ROADMAP.md`](docs/ROADMAP.md)
- Analysing receiver samples: [`samples/README.md`](samples/README.md)

## Layout

```
core/model        Universal channel model (no dependencies)
core/engine       Safe import, probing, detection, editing, validation, export pipeline, blob storage
formats/enigma2   Enigma2 adapter + fixtures and tests
formats/gx        GX "chmax" .chl adapter (read/write) + tests
formats/sunplus   Sunplus db15 .bin adapter (read/write) + tests
formats/catalog   Registry of built-in formats + research status of other families
tools/format-lab  Desktop CLI for cataloguing and diffing sample files
android/          Android app (separate Gradle build that includes the engine)
```

## Build and test the engine (any OS, JDK 17+)

```bash
./gradlew test
```

## Build the Android app

1. Open the `android/` folder in Android Studio (Ladybug or newer, AGP 8.7, compileSdk 35).
2. Let it sync, then run the `app` configuration.

The command line also works: `cd android && ./gradlew :app:assembleDebug`.

The engine modules are pulled in through `includeBuild("..")`, so engine changes are picked up directly.

### Without a computer

Every push runs `.github/workflows/build.yml`. That workflow runs the engine tests, builds the debug APK and uploads it as the artifact `universal-channel-editor-debug-apk`.

To install from a phone:
1. Open the repository's **Actions** tab in a browser while signed in to GitHub.
2. Open the latest successful **Build** run and download the artifact (a ZIP).
3. Extract the ZIP and install the APK. Android asks once to allow installing from that app.

Each CI build is signed with a fresh debug key. Installing a newer build over an older one can fail with "app not installed". If it does, uninstall the old build first; this deletes its local projects.

## Principles

- Original files are stored read-only (SHA-256 addressed). Every edit creates a new version.
- Unknown data is preserved. Unchanged records are written back verbatim.
- Every export is validated, written, re-read and compared before it is offered to the user.
- No format is marked as supported without tests. Device-verified status requires a test on real hardware.
- No internet permission: user files stay on the device.
