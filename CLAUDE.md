# CLAUDE.md — Sat Master Editor (Flutter Universal Receiver Channel Editor)

## Project Overview
This is a Flutter (Android/iOS) Arabic-RTL mobile application for editing, reordering, renaming, and exporting satellite receiver channel database files in their **exact original binary/text formats**, plus managing a persistent SQLite **Master List (القائمة الأساسية)** and syncing daily Nilesat `7.0°W` transponder updates.

## First-Time Bootstrap (Run This First!)
This repository ships with `lib/`, `test/`, `pubspec.yaml`, and `cloud_sync/`, without generated `android/`/`ios/` boilerplate to keep the archive lightweight.
Run these commands in order inside the project root:
```bash
flutter create --org com.satmaster --project-name sat_master_editor --platforms=android,ios .
flutter pub get
flutter analyze
flutter test
```
> **Important:** `flutter create .` will NOT overwrite existing files in `lib/`, `test/`, or `pubspec.yaml`, and will generate the required `android/` and `ios/` folders cleanly.

### Required Android Permissions (Add to `android/app/src/main/AndroidManifest.xml`)
Ensure `<uses-permission android:name="android.permission.INTERNET"/>` is present for `CloudFrequencySyncService`. File picking and exporting use `file_picker` (SAF / USB OTG compatible) and `share_plus` (no legacy `MANAGE_EXTERNAL_STORAGE` required).

## Verified Binary Format Specifications (DO NOT GUESS OFFSETS)
All parsers in `lib/plugins/` were reverse-engineered and verified against 95 real receiver files:

1. **GX `CDX` `.sdx`** (`lib/plugins/gx/gx_sdx_parser.dart`)
   - Covers `GX6605_HD_DatabaseV66.05`, `GX6605H_DatabaseV66.05` (H8/H9/H10), and `GX_HD_DatabaseV1.00` (H3–H7/Salik).
   - **Header (64 bytes):** `0x00..0x03 = "CDX\0"`, `0x1C (u32 LE) = decompressedSize`, `0x20 (u16) = satCount`, `0x22 (u16) = tpCount`, `0x24 (u16) = tvCount`, `0x26 (u16) = radioCount`, `0x36 (u16) = chipsetId (6605 or 100)`, `0x38 (u32 LE) = compressedSize`.
   - **Payload (`0x40..end`):** Standard Zlib (`0x78 0x9C`) stream.
   - **Records:** Satellites (`28 B` each) → Transponders (`0xAAAA` marker, bit-packed provider lengths for `provCount = (flags >> 2) & 0x03`, Polarity = bit 5 `0x20`, `tpId = idField >> 4`) → Channels (`0x5555` marker, 35-byte fixed header + 4-byte aligned name with `0x06` prefix for **Windows-1256** Arabic + `(audioCount + subCount) * 8` bytes tracks) → Tail (8 favorites + settings, preserved verbatim).

2. **Sunplus `db15S` `.bin`** (`lib/plugins/sunplus/sunplus_db15s_parser.dart`)
   - Covers Daqi, Vanilla (`HSP V1/V2/V3/2517`), Multistream 1/2/3/4, `90% 702`, `NET_1TN_LED`, BlueMenu.
   - **Header (24 bytes):** `0x00..0x04 = "db15S"`, `0x08 (u32) = tpCount`, `0x0C (u32) = tvCount`, `0x10 (u32) = radioCount`, `0x14 (u32) = satCount`.
   - **Layout:** Uncompressed; `(satSz, tpSz, chSz, tailSz, freqOff)` are solved automatically from file length and frequency sanity checks.
   - **Arabic Encoding:** `0x02` prefix + **ISO-8859-6** (`Iso88596Codec`).

3. **Sunplus Gold Menu `SIPDB` `.bin`** (`lib/plugins/sunplus/sunplus_sipdb_parser.dart`)
   - **Header (32 bytes):** `0x00..0x03 = 30 00 49 53`, `0x04 (u32) = payloadLen`, `0x08 (u32) = unsigned 32-bit byte sum of bytes[32..end]`, `0x0E..0x14 = "SIPSATA"`, `0x17 (u8) = satCount`, `0x18 (u16) = tpCount`, `0x1A (u16) = tvCount`, `0x1C (u16) = radioCount`.
   - **Fixed Record Sizes:** Sat = `36 B`, TP = `16 B`, Channel = `88 B`. **Always recalculate the byte sum at `0x08` on export.**

4. **Chmax `.chl`** (`lib/plugins/chmax/chmax_chl_parser.dart`)
   - Concatenated UTF-8 JSON objects (`Type`: `index`, `fav`, `sat`, `tp`, `ch`).

5. **Twin 4000 `.db`** (`lib/plugins/twin/twin_sqlite_helper.dart`)
   - Standard SQLite 3 database (`satellite_table`, `satellite_transponder_table`, `program_table`, `fav_name_table`, `fav_prog_table`).

## Features Built on Top of the Parsers
- **Auto-Arabization** (`lib/core/arabize/arabizer.dart`, UI `lib/ui/arabize_screen.dart`): dictionary `assets/data/channel_names_ar.json` (Latin spellings → Arabic names, any order; the longest one that fits the user's max length 8–32 is used, capped by `ReceiverFormatPlugin.maxNameChars`). Handles HD/FHD/4K suffixes and a trailing channel number ("SSC 3"). Arabic names must stay encodable in Windows-1256 and ISO-8859-6 (a test checks this).
- **Cleaner** (`lib/core/cleaner/channel_cleaner.dart`, UI `lib/ui/cleaner_screen.dart`): test/adult rules in `assets/data/channel_filters.json`. Candidates are always shown for confirmation; deletion drops whole channel records only.
- **Online data** (`lib/core/data/app_data_service.dart`): the three files in `assets/data/` are shipped in the app and refreshed from `raw.githubusercontent.com/.../HEAD/assets/data/`. `nilesat_latest.json` is regenerated daily by `.github/workflows/sync_nilesat.yml` running `tool/fetch_nilesat_feed.py`.
- **Satellite groups** (`lib/core/satellites/satellite_groups.dart`): satellites on one dish position (Nilesat 7°W + Eutelsat 7/8°W, Arabsat/Badr/Es'hail 26°E, ...) are one group for filtering, arabizing and channel ordering. Position comes from the name, then `Satellite.orbitalPosition` (db15S: u16 tenths at `satSz - 12`, West when byte 0 has `0x10`), then a vote against the Nilesat feed. Display only, never written.
- **Satellite rename** (`ReceiverFormatPlugin.maxSatelliteNameChars` / `satelliteNameAllowsArabic`): GX bytes `1..15` (Latin, max 14); db15S 16 bytes at `+4` (Latin max 15, Arabic `0x02` + ISO-8859-6 max 14); SIPDB bytes `4..23` (Latin, max 19); Chmax `Name`. Records are patched only when the name changed, with `writeTextField` (`lib/core/codecs/text_field.dart`), which clears just the old text and its terminator. The satellite table is never reordered (transponders reference it by index); "ordering satellites" reorders the channel lists.
- **Approximate Arabization** (`lib/core/arabize/transliterator.dart`): names missing from the dictionary are spelled phonetically (`ArabizeProposal.approximate`); output must stay encodable in both codecs (tested).
- **Satellite per transponder** (display/filtering only, never written): GX `idField & 0x0F`; Sunplus db15S u16 at `freqOff + 4`; SIPDB u16 at `+4`. Out-of-range values become `-1` ("unknown satellite").

## Golden Safety Rules
- Never strip unknown trailing bytes (`rawTailSection`) or unknown header/channel bytes (`rawRecord`, `rawTracksPayload`). Always patch in-place so exported files remain 100% safe to flash onto real receivers.
- Always run `flutter analyze && flutter test` after any code change.
