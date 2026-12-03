# Sunplus "db15" channel database (`.bin`)

**Adapter:** `formats/sunplus` → `SunplusDb15Adapter` (id `sunplus.db15`)
**Level:** 3 · Write: channels (name, order, delete, lock, skip, favourite groups 1–8, transponder), satellites
(name, position, LNB, DiSEqC port, motor) and transponders (edit, add, delete). No file written by the app has
been loaded on a receiver yet (level 4 pending).

## Evidence

- Reference archive (kept private, not in the repository): **124 db15 files**, all read by the adapter
  (`PrivateSamplesTest`, run locally with `UCE_PRIVATE_SAMPLES`). Every channel points to an existing
  transponder, more than 90 % of names decode.
- Folders the files came from (folder names are not proof of model): Vanilla HSP V1–V3, Sun Plus Dakki
  (normal and "reversed polarity"), Multistream 1–3, NET-1TN-LED 128/256 + H6 MINI, Royal 999 / Star Net X5,
  Omega Classic / Power Star (BlueMenu V2), 90 % 702, Combo 4M / 8M / 16M Multistream, Star Net Karaoke (Combo2517).
- The same channel list exported in a standard build and in a Combo build decodes to identical channels,
  transponders and PIDs, which cross-checks the field map of both families.
- `SunplusDb15AdapterTest`: synthetic files for each of the 24 accepted layouts: read (flags and favourites
  included), byte-exact rewrite, a verified edit cycle, preservation of the bytes after the name, refusals, text
  decoding, rejection of unknown layouts.
- All 124 real files (plus the db15 files found in nested archives, 166 in total): byte-exact rewrite and a
  verified edit cycle (Arabic/Latin rename, lock, skip, favourite group, move, delete) on every file.
- **Black-box comparison with the SatPro web editor** (a third-party editor for Sunplus/Daki files; see
  `docs/research/satpro-analysis.md`): sample files were uploaded to it with the user's permission, one known edit
  was made per file, and its export was saved. 30 cases are **reproduced byte for byte** by our writer (private
  test): on three Daki layouts lock, skip, favourite set and clear, Latin/Arabic rename, delete, move up/down; and on
  a Nilesat list satellite DiSEqC port, LNB, motor, rename + position, transponder edit/add/delete, removal of
  empty transponders and moving a channel to another transponder.
  The flag and favourite offsets found this way were then checked statistically on all 15 layouts present in the
  archive (Combo included): favourite masks and lock/skip bits occur at the same body offsets in every layout.

## File structure

Little-endian throughout.

| Offset | Size | Field |
|---|---|---|
| 0x00 | 4 | magic `db15` |
| 0x04 | 2 | variant: `0x0153` (most builds) or `0x0053` (Combo2517) |
| 0x06 | 2 | 0 |
| 0x08 | 4 | transponder count |
| 0x0C | 4 | TV channel count |
| 0x10 | 4 | radio channel count |
| 0x14 | 4 | satellite-table count |
| 0x18 | … | satellite table, transponder table, channel table (TV first, then radio) |

The record sizes are **not stored in the file**. They differ between firmware builds and are solved from
`24 + sats·S + tps·T + channels·C = file size`. Only combinations observed in real files are accepted, and the
candidate must then match the content (transponder frequency in 3000–4300 or 10000–13000 MHz with a valid
satellite index; channel kind byte = 1 for TV / 2 for radio with a valid transponder index) for ≥ 97 % of records.
An unknown or ambiguous build is reported to the user rather than guessed.

| Family | Satellite S | Transponder T | Channel C | Seen in |
|---|---|---|---|---|
| Standard | 32, 36 | 16, 20, 32, 36 | 88, 92, 96, 100, 104 | most builds |
| Combo | 32 | 52 | 108 | Combo 4M |
| Combo | 32 | 52 | 112 | Combo 8M |
| Combo | 32 | 36 | 112 | Combo 16M Multistream |
| Combo | 36 | 52 | 148 | Combo2517 (Star Net Karaoke HSP) |

### Satellite record (S bytes)

| Offset | Field |
|---|---|
| 0 | flags; bit `0x10` = West |
| 4 | name, 16 bytes, DVB text |
| S−12 | orbital position, u16, tenths of a degree |
| S−8 / S−6 | LNB LOF low / high (MHz), e.g. 9750 / 10600 |

Some builds keep **non-satellite entries** in this table (24 country names in Combo 4M/8M, a "DVB_T2" entry
in Combo 16M / Combo2517). They have no LNB data, position 0 and no transponders; the adapter does not show them
and says so in a read warning. Transponders still refer to satellites by their index in the full table.

### Transponder record (T bytes)

Records of 32, 36 (standard) and 52 bytes start with a 16-byte name. The fields that follow ("core"):

| Family | Core offset | Frequency (MHz) | Symbol rate (kS/s) | Satellite index | Transponder id | Polarisation (1 = H) |
|---|---|---|---|---|---|---|
| Standard T=36/32 | 16 | +0 | +2 | +4 | +6 | +8 |
| Standard T=20 | 4 | +0 | +2 | +4 | +6 | +8 |
| Standard T=16 | 0 | +0 | +2 | +4 | +6 | +8 |
| Combo T=52 | 16 | +4 | +8 | +10 | +0 | +3 |
| Combo T=36 | 0 | +4 | +8 | +10 | +0 | +3 |

Polarisation `1 = horizontal` was cross-checked: 141 of 148 Nilesat transponders agree between a standard and
a Combo export of the same list (the other 7 are duplicate frequency/SR pairs).

### Channel record (C bytes)

| Family | Layout |
|---|---|
| Standard | `[flag][kind][name 42 bytes][body]`, body at 44 |
| Combo C=108/112 | `[name 40 bytes][flag][kind][u16 channel number][body]`, body at 44 |
| Combo C=148 | `[name 80 bytes][flag][kind][u16][body]`, body at 84 |

`kind` = 1 TV, 2 radio. Names are DVB text (EN 300 468 Annex A): `0x02` = Arabic ISO-8859-6, `0x11` = UCS-2,
`0x15` = UTF-8, no selector = UTF-8 if valid, else Latin-1. A cut last UTF-8 character is tolerated.

Body (offsets from the body start):

| Offset | Field |
|---|---|
| +0 | transponder index, u16 |
| +2 | service id (SID), u16 |
| +8 | favourite groups, 1 bit per group (bit g = group g+1) — confirmed with SatPro |
| +9 | flags: `0x08` lock, `0x02` skip, `0x10` scrambled — confirmed with SatPro (scrambled = set on all OSN/ART channels); `0x60` unknown, kept |
| +10 | bit `0x20`: set by the receiver / SatPro when a name was edited by the user (Daki builds) |
| +12 / +16 | video PID u16 / video stream type u32 (0x02 MPEG-2, 0x1B H.264, 0x24 HEVC) |
| +20 / +24 | audio 1 PID / stream type (0x03/0x04 MPEG, 0x81/0x06 AC-3, 0x0F AAC, 0x11 HE-AAC) |
| +28 / +32 | audio 2 PID / stream type |
| +36 | PCR PID |
| +38 | PMT PID |

The rest of the record is not understood yet; it is copied unchanged.

In the `0x0053` Daki build, bytes 42–43 of the record (right after a 40-byte name) hold a per-channel number
that SatPro does not renumber on move/delete; the writer keeps them. In the NET-1TN-LED-128 layout (32/20/104)
long UTF-8 names run into these bytes, so the reader decodes the full 42-byte field.

## How the writer works

- Header: TV and radio counts updated (offsets 12 and 16). Satellite and transponder tables copied byte for byte.
- Each channel record is copied from the original file and only these fields are patched: favourite mask, lock
  and skip bits, and — when renamed — the name (old and new name length cleared, the rest of the field untouched)
  plus the "edited name" bit in the confirmed Daki layouts.
- Names: Latin text keeps an existing single-byte table marker; Arabic is written as `0x02` + ISO-8859-6 (as the
  receiver and SatPro do). Maximum 39 characters after the marker; characters outside ISO-8859-6 are refused.
- Favourite groups are a bit per channel, so a group always follows the main-list order. Before export the app
  puts favourite entries into that order (`normalize`), and the writer refuses anything it could not store
  (renamed/removed groups, separators, bouquets, new channels, changed PIDs/SID/transponder).
- Layouts other than the three confirmed Daki ones (36/36/92, 36/36/104, both variants) are written with the same
  field map, with a warning that no edited file of that build has been tested.

### Satellite and transponder writing

From SatPro exports (one field changed at a time), 36-byte satellite record: byte 0 bit `0x80` motor on, `0x10`
West; byte 1 bit `0x04` DiSEqC on; byte 2 high nibble DiSEqC port (A = 0 … D = 3, low nibble kept; "none" = bit
cleared and high nibble `F`); byte 3 motor position − 1; 4–19 name (Latin without marker, Arabic `0x02` +
ISO-8859-6); S−12 position; S−8/S−6 LNB LOF; S−4 LNB mode (`0x11` universal Ku, `0x21` C band — kept, not
editable). Port D is written as `06 32`, the value found in real Nilesat files (SatPro writes `02 12` for D,
which looks like a bug in SatPro). DiSEqC/motor are only read and written for 36-byte satellite records.

Transponders: only frequency, symbol rate, polarisation and satellite index are patched. A new transponder is
appended as an all-zero record with those fields set (as SatPro does), only in the confirmed Daki layouts.
Deleting transponders shifts the following records and renumbers the transponder index of every channel.
Satellites cannot be added, deleted or reordered; transponders cannot be reordered.

## Not understood / not supported

- **Device test** of a file written by the app (level 4).
- Adding channels or satellites; editing the LNB mode code.
- DVB-S vs DVB-S2, FEC and modulation are not decoded (shown as DVB-S / auto).
- Favourite group names are not stored in the file (groups are shown as "Favourite 1–8").
- Only two audio tracks are stored per channel.
