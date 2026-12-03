# Sunplus "db15" channel database (`.bin`)

**Adapter:** `formats/sunplus` → `SunplusDb15Adapter` (id `sunplus.db15`)
**Level:** 2 · Read. Editing and export are disabled until a modified file has been loaded on a receiver.

## Evidence

- Reference archive (kept private, not in the repository): **124 db15 files**, all read by the adapter
  (`PrivateSamplesTest`, run locally with `UCE_PRIVATE_SAMPLES`). Every channel points to an existing
  transponder, more than 90 % of names decode.
- Folders the files came from (folder names are not proof of model): Vanilla HSP V1–V3, Sun Plus Dakki
  (normal and "reversed polarity"), Multistream 1–3, NET-1TN-LED 128/256 + H6 MINI, Royal 999 / Star Net X5,
  Omega Classic / Power Star (BlueMenu V2), 90 % 702, Combo 4M / 8M / 16M Multistream, Star Net Karaoke (Combo2517).
- The same channel list exported in a standard build and in a Combo build decodes to identical channels,
  transponders and PIDs, which cross-checks the field map of both families.
- `SunplusDb15AdapterTest`: synthetic files for each of the 24 accepted layouts, text decoding, rejection of
  unknown layouts.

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
| +8 | flags, u16; bit `0x1000` **probably** scrambled (standard builds only) |
| +12 / +16 | video PID u16 / video stream type u32 (0x02 MPEG-2, 0x1B H.264, 0x24 HEVC) |
| +20 / +24 | audio 1 PID / stream type (0x03/0x04 MPEG, 0x81/0x06 AC-3, 0x0F AAC, 0x11 HE-AAC) |
| +28 / +32 | audio 2 PID / stream type |
| +36 | PCR PID |
| +38 | PMT PID |

The rest of the record is not understood yet (it is not needed for reading and is never modified, because the
adapter does not write).

## Not understood / not supported

- **Writing.** Needs before/after pairs (the same receiver's file before and after one known change made on the
  receiver) and a device test of a file written by the app.
- DVB-S vs DVB-S2, FEC and modulation are not decoded (shown as DVB-S / auto).
- Scrambled flag: bit `0x1000` is a hypothesis for standard builds; unknown for Combo builds (shown as "—").
- Favourite lists, hidden/locked flags, parental lock: not located yet.
- Only two audio tracks are stored per channel.
