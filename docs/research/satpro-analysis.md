# SatPro Editor — analysis (black box)

SatPro Editor (`ibra244him.pythonanywhere.com`, V1.0.0 build 271126) is a third-party web editor for Sunplus
receiver channel files. The user asked for the same behaviour in this app. This note records **how it works**
as observed from the outside; none of its code or data (channel catalogues, dictionaries) is copied into this
repository — those belong to its author.

Sample files were uploaded to it with the user's permission to compare its output with ours.

## Architecture

- Upload page → `POST /upload` (one `.bin` file). The Python server parses and keeps the file in a per-browser
  workspace (session cookie + a client token header). Everything else is a JSON API used by a single-page
  Alpine.js client (Arabic, RTL, dark mode).
- Every edit is a server call (`PUT/DELETE/POST /api/services…`, `/api/satellites…`, `/api/transponders…`).
  The server keeps an undo/redo history. `POST /api/export` returns the rebuilt binary.
- An unchanged export is byte-identical to the uploaded file: the server patches records instead of rebuilding
  them — the same approach as our writer.

## Formats

Only one parser is registered: **"Sunplus / Daki DB15"** (`db15` magic, variants `0x0153` and `0x0053`), and only
the layouts with 36-byte satellite / 36-byte transponder / 92- or 104-byte channel records. All other db15
layouts in the reference archive (12 of the 15 present, including every Combo build) and all other formats
(`.chl`, `.sdx`, SIPDB, flash dumps) are rejected with "invalid file or no registered receiver format".

Our app reads all 24 known db15 layouts and GX `.chl`, and writes channels for both.

## Features and their status in this app

| SatPro feature | This app |
|---|---|
| Channel list with search / filters (TV, radio, scrambled, locked, skipped, favourites, satellite) | **Done** (search, filters incl. locked/hidden, favourite markers, list per favourite group) |
| Rename (≤ 39 chars, Arabic stored as ISO-8859-6) | **Done** — same encoding and limit, byte-identical output |
| Lock / skip | **Done** — byte-identical |
| 8 favourite groups (bit mask) | **Done** — byte-identical |
| Delete, bulk delete | **Done** — byte-identical |
| Move / drag and drop, reorder | **Done** — byte-identical |
| Satellite edit: name, position, East/West, DiSEqC A–D, motor + position, LNB low/high | **Done** — byte-identical to SatPro (4 cases). LNB mode code: not editable yet (kept) |
| Transponder add / edit / delete, remove empty transponders | **Done** — byte-identical to SatPro (4 cases) |
| Move a channel to another transponder | **Done** in the engine (byte-identical); no screen yet |
| Sort channels by satellite | **Done** (sort menu: by satellite and frequency) |
| Wizard: copy channel names from another file (match frequency ±9 MHz, SR ±4, PIDs) | **Done** — any supported format as the source (db15, GX `.chl`, Enigma2), with a preview |
| Arabic localisation from a channel catalogue, category ordering, test/adult channel cleanup | Not yet — needs our own, licensed data (SatPro's catalogues are not reused) |
| Undo / redo | **Done** in the engine (`EditSession`, 200 steps) |
| Validation before export | **Done** (`ExportPipeline`: validate → write → re-read → compare) |
| Share workspace link | Not applicable (the app is offline; files stay on the phone) |
| Adding new channels | Not offered by SatPro either (`POST /api/services` → 405) |
