# Roadmap

Each phase ends with a report: done / works / not done / needs testing / files / next step.

| # | Phase | Status |
|---|---|---|
| 1 | Foundation:<br>• engine, model, safe import, probe, detection<br>• format registry, projects DB, BlobStore<br>• editor, export pipeline<br>• analysis/samples screens, format-lab<br>• first format (Enigma2) | **Done** (engine tested; APK builds in CI; installed on a phone by the user) |
| 2 | Analyse the reference archive with `format-lab`:<br>• catalogue all files (171 in 2 archives)<br>• cluster by content<br>• choose the next formats | **Done** (see `docs/COMPATIBILITY.md`, archive coverage) |
| 3 | Next formats from phase 2:<br>• GX `.chl` read + write<br>• Sunplus db15 read (all 124 samples) | **Done** (automated tests + real samples; no device test yet) |
| 4 | Sunplus db15 channel write (rename, order, delete, lock, skip, 8 favourite groups), field map confirmed against SatPro exports | **Done** (tests + real samples + 21 SatPro cases; no device test yet) |
| 4a | SatPro-equivalent editor features: satellite/transponder editing, name-transfer wizard, lock, favourites | **Done** (see `docs/research/satpro-analysis.md`); Arabic localisation from a catalogue needs licensed data |
| 4b | Device test of an edited GX `.chl` file | Pending (needs the user's receiver) |
| 4c | GX `.sdx`, SIPDB | Research (compressed / not analysed) |
| 5 | Compare & merge two files/versions (semantic diff already exists in the engine) | Pending |
| 6 | "My Master Channel List" + matching to device files | Pending |
| 7 | Online channel database (licensed source, offline cache, suggestions only) | Pending |
| 8 | Conversion between writable formats | Pending (needs ≥ 2 writable formats) |
| 9 | Smart TV formats (one brand at a time, with real exports) | Pending (needs samples) |
| 10 | Backup/restore of projects, polish, accessibility, release | Pending |

Rules that apply to every phase:
- no format is marked supported without tests;
- no converter for a format that is not understood;
- the original file is never modified;
- unknown data is never dropped.
