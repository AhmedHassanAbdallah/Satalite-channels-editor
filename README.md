# Universal Channel Editor

An offline-first Android app for reading, editing and managing channel lists of satellite receivers and smart TVs. It uses a pluggable format engine and never modifies the original file.

> **Status (phase 1):**
> - The format engine is implemented and covered by automated tests.
> - The first supported format is **Enigma2** (lamedb v4: read/write; lamedb v5: read).
> - The Android app is written, but **has not been built or run yet** (see below).
> - No receiver/TV format from the reference archive is supported yet: the archive has not been analysed.

- Architecture and engineering analysis (Arabic): [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
- What is supported and how it was verified: [`docs/COMPATIBILITY.md`](docs/COMPATIBILITY.md)
- Enigma2 format notes: [`docs/formats/enigma2.md`](docs/formats/enigma2.md)
- Phases: [`docs/ROADMAP.md`](docs/ROADMAP.md)
- Analysing receiver samples: [`samples/README.md`](samples/README.md)

## Layout

```
core/model        Universal channel model (no dependencies)
core/engine       Safe import, probing, detection, editing, validation, export pipeline, blob storage
formats/enigma2   Enigma2 adapter + fixtures and tests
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

The app was developed in an environment without the Android SDK, so it has **not been compiled yet**. Expect a first-build fix-up pass. Please report any compile error.

## Principles

- Original files are stored read-only (SHA-256 addressed). Every edit creates a new version.
- Unknown data is preserved. Unchanged records are written back verbatim.
- Every export is validated, written, re-read and compared before it is offered to the user.
- No format is marked as supported without tests. Device-verified status requires a test on real hardware.
- No internet permission: user files stay on the device.
