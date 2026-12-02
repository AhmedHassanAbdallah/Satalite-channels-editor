# Roadmap

Each phase ends with a report: done / works / not done / needs testing / files / next step.

| # | Phase | Status |
|---|---|---|
| 1 | Foundation:<br>• engine, model, safe import, probe, detection<br>• format registry, projects DB, BlobStore<br>• editor, export pipeline<br>• analysis/samples screens, format-lab<br>• first format (Enigma2) | **Done** (engine tested; APK builds in CI; not yet tested on a phone) |
| 2 | Analyse the reference archive with `format-lab`:<br>• catalogue all 146 entries<br>• cluster by device<br>• choose the next format | **Blocked:** archive not provided yet |
| 3 | Second format (the most understood family from phase 2), read first | Pending |
| 4 | Write support for that format + before/after sample pairs + device test | Pending |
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
