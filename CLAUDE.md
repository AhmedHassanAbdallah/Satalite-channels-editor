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
   - **Records:** Satellites (`28 B` each; name at 1..15 after a `0x01` byte on chip 6605, at 0..14 on chip 100) → Transponders (`0xAAAA` marker; provider names follow, one length in b2 for 1 provider, else one nibble each in b2 low/high, b3 low/high for 2–4) → Channels (`0x5555` marker, fixed header + 4-byte aligned name with `0x06` prefix for **Windows-1256** Arabic + `(audioCount + subCount) * 8` bytes tracks) → Tail (favorites + settings, preserved verbatim).
   - **Chip 6605** (`0x36`): `provCount = (flags >> 2) & 7`, polarity `flags & 0x20`, satellite `(flags >> 12) | (idField & 0x0F) << 4`, `tpId = idField >> 4`. **Chip 100** (V1.00): `provCount = flags & 7`, polarity `flags & 0x08`, satellite `flags >> 10`, `tpId = idField >> 2` (four pairs of the same lists saved by both chips match transponder for transponder).
   - **Channel header size is not stored:** 35 (6605 HD), 42 (6605H: H8/H9/H10 mini XR) or 36 (chip 100; plus 4 bytes after the tracks when header byte `0x17` has `0x40`). The parser uses the size under which every record marker and transponder reference lines up.
   - TV/radio = the header counts (data services with vpid `0x1FFF` may sit in the TV section). Unedited names keep their exact bytes and padding (`Channel.rawNameBytes`); an unchanged file exports its original bytes (zlib output differs between implementations).

2. **Sunplus `db15` `.bin`** (`lib/plugins/sunplus/sunplus_db15s_parser.dart`)
   - Covers Daqi/Dakki, Vanilla (`HSP V1/V2/V3`), Multistream 1/2/3, `90% 702`, `NET_1TN_LED`, BlueMenu, Royal/Star Net, Combo 4M/8M/16M, Combo2517. Field map from 124 reference files (git history: `docs/formats/sunplus-db15.md`, commit `ff4b753`).
   - **Header (24 bytes):** `0x00..0x03 = "db15"`, `0x04 (u16) = variant 0x0153 / 0x0053`, `0x08 (u32) = tpCount`, `0x0C (u32) = tvCount`, `0x10 (u32) = radioCount`, `0x14 (u32) = satCount`.
   - **Layouts (`Db15Layout`, sizes not stored in the file):** standard sat 32/36 × tp 16/20/32/36 × ch 88/92/96/100/104/120; Combo 32/52/108, 32/52/112, 32/52/116, 32/36/112, 32+4/36/112 (`satGap`: 4 extra header bytes before the satellites, kept in `rawFileHeader`), 36/52/148; TV 88 + radio 92 (`radioChSz`: BlueMenu V2 36/16/88/r92, Royal 1NET-1TN-LED1-64 32/32/88/r92); `mixedCombo` 32/52/112+92 (`mixed`: each channel record is Combo 112 when its kind byte is at +41, standard 92 when at +1; `mixedRecordSizes` must end exactly at the file end). All 86 starter files and the 12 formerly unsupported Combo builds parse and export byte-identical. Chosen by `24 + sats·S + tps·T + channels·C (+ tail) = file size` and ≥ 97 % plausible records (frequency + satellite index, channel kind byte 1 TV / 2 radio + transponder index); unknown sizes fall back to the standard field map, ambiguous ones are refused.
   - **Transponder core:** standard (core at 16 for T≥32, 4 for T=20, 0 for T=16) freq +0, SR +2, sat +4, id +6, pol +8 (1 = H); Combo (core at T−36) id +0, pol +3, freq +4, SR +8, sat +10.
   - **Channel:** standard `[flag][kind][name 42][body@44]`; Combo `[name 40 or 80][flag][kind][u16 number][body@44 or 84]`. Body: tp +0, SID +2, fav mask +8, flags +9, name-edited bit `0x20` at +10 (confirmed Daki layouts 36/36/92 and 36/36/104), video PID +12, PCR +36, PMT +38.
   - **Text:** DVB text (`DvbText`): `0x02` + **ISO-8859-6** Arabic, `0x11` UCS-2, `0x15` UTF-8, otherwise UTF-8 or Latin-1. Some NET builds write `0x02` + **UTF-8** Arabic (decoded when the bytes are valid UTF-8 Arabic); new Arabic names follow the style most names of the file use (`formatMeta['arabicUtf8']`), and `DvbText.cut` never splits a UTF-8 character.
   - **Favourites / new transponders:** implements `FavoriteGroupsFormat` (body+8 bit mask, written only when changed) and `TransponderAddingFormat` (clones a transponder of the same satellite, clears its 16-byte name when the core is at 16, sets freq/SR/sat/pol and id = max+1, appended after the last transponder). Renames clear only the old/new name bytes (bytes 42–43 can hold a channel number); at most 39 characters after the marker.

3. **Sunplus Gold Menu `SIPDB` `.bin`** (`lib/plugins/sunplus/sunplus_sipdb_parser.dart`)
   - **Header (32 bytes):** `0x00..0x03 = 30 00 49 53`, `0x04 (u32) = payloadLen`, `0x08 (u32) = unsigned 32-bit byte sum of bytes[32..end]`, `0x0E..0x14 = "SIPSATA"`, `0x17 (u8) = satCount`, `0x18 (u16) = tpCount`, `0x1A (u16) = tvCount`, `0x1C (u16) = radioCount`.
   - **Fixed Record Sizes:** Sat = `36 B`, TP = `16 B`, Channel = `88 B`. TV/radio = the header counts (never the video PID). **Always recalculate the byte sum at `0x08` on export.**

4. **Chmax `.chl`** (`lib/plugins/chmax/chmax_chl_parser.dart`)
   - Concatenated UTF-8 JSON objects (`Type`: `index`, `fav`, `sat`, `tp`, `ch`). Unchanged objects are written back with their original text; sat `Angle` is 0–3599 tenths (3530 = 7.0°W).

5. **Twin `.db`** (`lib/plugins/twin/twin_db_parser.dart`, via `withSqliteBytes` in `lib/plugins/sqlite_bytes.dart`)
   - SQLite 3 (`satellite_table` angle in tenths, `sat_dir` 1 = West; `satellite_transponder_table` pol 1 = V; `program_table` `tv_type` 1 = radio, ordered by `disp_order`). Verified on 8 real files.
   - Export: unchanged → original bytes; renames are UPDATEs; deletes also remove rows in `fav_prog_table`, `audio_table`, `subtitle_table`, `timer_info_table` (`prog_id`) and `sat_program_mapping_table` (`program_id`); reordering hands the sorted `disp_order` values out again in the new order.

6. **HiSilicon `channel_list.xml`** (`lib/plugins/hisilicon/hisilicon_xml_parser.dart`)
   - Line-based: `<sat>` lines inside `<satellite>`, channel lines inside `dvbs_video_list` / `dvbs_radio_list`. Unchanged lines are written back as they were; renames change only the `name` attribute.

7. **LG `.TLL` / Samsung `.zip`** (`lib/plugins/tv/`) — verified on 16 LG and 23 Samsung real files (`ready_files/شاشات LG`, `ready_files/شاشات سامسونج`: all open and export byte-identically). `experimentalFormats` (`lib/ui/file_opener.dart`) is empty now; a format added there shows a warning in the editor.
   - LG: XML `ITEM` blocks (`prNum`, `0x4000` = radio; `vchName` or `hexVchName` byte-swapped) or JSON `<legacybroadcast>` (`majorNumber`, `channelName`, `chNameBase64` padded to 32 bytes).
   - Samsung: zip entry `dvbs` (SQLite): `SRV` (srvType 2/10 = radio, byte-swapped UTF-16 names), `CHNL` (kHz, pol 1 = H); deletes also clean `SRV_DVB`, `SRV_FAV`, `SRV_EXT_APP`, `SRV_GENRE`.

Not supported on purpose: Montage files (their known offsets are guesses). `inspectFile` (`lib/plugins/registry.dart`) explains unsupported files (full flash backups, archives, images, Starnet `DB_0`, unknown SQLite). Every format is registered once in `receiverPlugins` (`lib/plugins/registry.dart`).

## Features Built on Top of the Parsers
- **UI** (`lib/ui/`): `app_shell.dart` (bottom tabs: home, my files, ready files, more) → `home_screen.dart`, `library_screen.dart`, `ready_files_screen.dart`, `more_screen.dart`. Files open through `file_opener.dart` (`openChannelBytes`: parse with the registry, keep a copy in My files, push `ChannelEditorScreen(plugin, db)`). The editor's "الأدوات" button opens `showToolsHub` (`editor_tools.dart`); tools run through `_withUndo` (snapshot of list order, names and favourite masks) and act on the visible channels when a satellite filter or search is active. `channel_avatar.dart` shows logos (`LogoStore`) or a coloured first letter.
- **Name styles** (`lib/core/names/name_styler.dart`): tatweel elongation only after letters that join the next one, removal, and clean-up (spaces, Persian letters, all-caps Latin). Output stays encodable in both Arabic codecs (tested).
- **Categories** (`lib/core/categories/channel_categories.dart`): word lists per kind; `sort` is stable; `assignFavoritesByCategory` sets the Sunplus favourite bit of the kind (1 news, 2 science, 4 sports, 8 movies, 16 kids, 32 music, 64 fashion, 128 finance).
- **Follow another file** (`lib/core/engine/list_matcher.dart`): SID + frequency ±3 + polarity, then SID + name, then name (dictionary joins Latin and Arabic spellings).
- **Missing transponders** (`lib/core/sync/transponder_tables.dart`, UI `transponders_screen.dart`): Nilesat feed, tvheadend `dtv-scan-tables` for the group's position (7-day cache), or pasted text; added only for `TransponderAddingFormat` plugins.
- **Daily check** (`lib/core/library/daily_check.dart`, Android only): `workmanager` periodic task (24 h, network + battery not low) runs `dailyCheckDispatcher` → fetches `ready_files/index.json`, announces files whose key (path@sha) is neither in `ready_files_seen` (set by the ready files screen) nor in `ready_files_notified`; the first run only records the catalog. `flutter_local_notifications` (pinned to 22.x: compileSdk 36; needs core library desugaring in `android/app/build.gradle.kts`, `POST_NOTIFICATIONS` in the manifest, icon `res/drawable/ic_stat_notify.xml` kept by `res/raw/keep.xml`). A tap sets `DailyCheck.openTab` → the ready files tab. Toggle in the More tab; permission asked once when the ready files tab is first opened.
- **My files** (`lib/core/library/file_library.dart`): copies in app support `library/`, id = FNV-1a of the bytes. **Ready files** (`ready_files.dart`): `ready_files/<group>/[<variant>/]<original file name>`; `ready_files/index.json` built by `tool/build_ready_index.py` in `.github/workflows/ready_files_index.yml` (group = first folder; title = file name, or the variant folders when the name has no Arabic; jpg/png/webp have `kind: image` and show as the group's receiver photos, never announced as new). Files the app cannot edit (flash backups, Starnet `.SERVICE`) can be shared/saved as they are from the file report. **Logos** (`lib/core/logos/channel_logos.dart`): `assets/data/channel_logos.json` built weekly by `tool/build_logo_index.py` (`.github/workflows/sync_logos.yml`).
- **Auto-Arabization** (`lib/core/arabize/arabizer.dart`, UI `lib/ui/arabize_screen.dart`): per name, in this order (`ArabizeSource`): the dictionary, the official Arabic name online (`OnlineNameLookup`: Wikidata search, accepted only for a TV/radio item whose English name or alias equals the file name; cached on the phone), a translation by meaning (`Transliterator.meaningWords` / `arabicWords`), and finally a spelling by sound. Dictionary `assets/data/channel_names_ar.json` (Latin spellings → Arabic names, any order; the longest one that fits the user's max length 8–32 is used, capped by `ReceiverFormatPlugin.maxNameChars`). Handles HD/FHD/4K suffixes and a trailing channel number ("SSC 3"). Arabic names must stay encodable in Windows-1256 and ISO-8859-6 (a test checks this).
- **Cleaner** (`lib/core/cleaner/channel_cleaner.dart`, UI `lib/ui/cleaner_screen.dart`): test/adult rules in `assets/data/channel_filters.json`. Candidates are always shown for confirmation; deletion drops whole channel records only.
- **Online data** (`lib/core/data/app_data_service.dart`): the three files in `assets/data/` are shipped in the app and refreshed from `raw.githubusercontent.com/.../HEAD/assets/data/`. `nilesat_latest.json` is regenerated daily by `.github/workflows/sync_nilesat.yml` running `tool/fetch_nilesat_feed.py`.
- **Satellite groups** (`lib/core/satellites/satellite_groups.dart`): satellites on one dish position (Nilesat 7°W + Eutelsat 7/8°W, Arabsat/Badr/Es'hail 26°E, ...) are one group for filtering, arabizing and channel ordering. Position comes from the name, then `Satellite.orbitalPosition` (db15S: u16 tenths at `satSz - 12`, West when byte 0 has `0x10`), then a vote against the Nilesat feed. Display only, never written.
- **Satellite rename** (`ReceiverFormatPlugin.maxSatelliteNameChars` / `satelliteNameAllowsArabic`): GX bytes `1..15` (Latin, max 14); db15S 16 bytes at `+4` (Latin max 15, Arabic `0x02` + ISO-8859-6 max 14); SIPDB bytes `4..23` (Latin, max 19); Chmax `Name`. Records are patched only when the name changed, with `writeTextField` (`lib/core/codecs/text_field.dart`), which clears just the old text and its terminator. The satellite table is never reordered (transponders reference it by index); "ordering satellites" reorders the channel lists.
- **Approximate Arabization** (`lib/core/arabize/transliterator.dart`): meaning words first, then sound (`Transliteration.meaningful`); output must stay encodable in both codecs (tested).
- **Satellite per transponder** (display/filtering only, never written): GX `idField & 0x0F`; Sunplus db15S u16 at `freqOff + 4`; SIPDB u16 at `+4`. Out-of-range values become `-1` ("unknown satellite").

## Golden Safety Rules
- Never strip unknown trailing bytes (`rawTailSection`) or unknown header/channel bytes (`rawRecord`, `rawTracksPayload`). Always patch in-place so exported files remain 100% safe to flash onto real receivers.
- Always run `flutter analyze && flutter test` after any code change.
