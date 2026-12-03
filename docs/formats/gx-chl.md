# GX "chmax" channel list (`.chl`)

**Adapter:** `formats/gx` → `GxChlAdapter` (id `gx.chl`)
**Level:** 3 · Write (no device test recorded yet — see `docs/COMPATIBILITY.md`).

## Evidence

- Reference archive (kept private): **6 files** (`chmax_0.chl`, Arabic and English lists, two of them inside
  nested RAR archives), 4280–4898 channels each. For every file (`PrivateSamplesTest`):
  detection → read → unchanged write is **byte-for-byte identical** → export pipeline verifies →
  an edit cycle (rename with Arabic text, hide, lock, move, delete, reorder a favourite list) exports and verifies.
- `GxChlAdapterTest`: synthetic files covering detection, every field mapping, byte-exact round trip, edits,
  renumbering, unresolved favourite references, refusals and the JSON parser.

## Structure

UTF-8 text made of compact JSON objects written back to back, with no separator, always in this order:

| Object | Count | Important fields |
|---|---|---|
| `{"Type":"index",…}` | 1 | `Ver`, counts `Sat`, `TP`, `ChTV`, `CHRadio`, `FAV` |
| `{"Type":"fav",…}` | per favourite list | `Index`, `Name`, `TVChs` / `RadioChs`: arrays of `"<TPIndex>-<SID>"` |
| `{"Type":"sat",…}` | per satellite | `Index`, `Name`, `Angle` (0–3599 tenths, unsigned: 3530 = 7.0° W), `Band` (`KU`) |
| `{"Type":"tp",…}` | per transponder | `Index`, `SatIndex`, `Freq` (MHz), `SR`, `Pol` (`H`/`V`), `FEC`; multistream transponders only (21 of 568 in one sample): `msTp`, `msIsid`, `plsNumber` |
| `{"Type":"ch",…}` | per channel, TV first then radio | `TVType` (`TV`/`Radio`), `Index`, `Name`, `TPIndex`, `SID`, `VideoPID`, `VideoType`, `PcrPID`, `PmtPID`, `Audio[]` (`PID`, `Type`, `Lang`), `TTXPID`, `Sub`, `CA`, `Lock`, `Skip`, `Hide`, `Provider`, `t2miPg`, `t2miPlpId`, `t2miPayloadPid` |

The channel `Index` is the position in the TV or radio list, so the order of the `ch` objects **is** the channel
order. Favourite entries refer to channels by transponder index and SID, not by position.

## How the writer stays lossless

- Every object's original text is kept. Objects whose content did not change are written back exactly as they
  were (including spacing, number spelling and fields the app does not know). Changed objects are re-serialised
  compactly with their fields in the original order; non-ASCII text stays as raw UTF-8, as in the source files.
- Satellites and transponders are copied unchanged. Counts in the index object are updated.
- Moving or deleting channels renumbers `Index`; the export pipeline is told the old → new ids and re-reads the
  output to verify it.
- Favourite references that point to channels not present in the file are kept verbatim.

## What the writer refuses (with a message, nothing is written)

- changing satellites or transponders, adding channels, changing SID/PIDs/type/provider/scrambling;
- removing a channel from the main list without deleting it (in this format the main list is the channel table);
- a radio channel in the TV list or the other way round; separators/markers; bouquets; per-list names;
- in a favourite list, a TV channel placed after a radio channel (the file stores the TV part first, then the radio part);
- files whose object order differs from the one above (they can still be viewed).

## Not understood yet

Not mapped to the app model yet (kept unchanged on export): `Skip`, `Sub`, the T2-MI fields, `msTp`, `Band`.
The adapter treats a transponder with `msIsid` as DVB-S2 multistream; plain DVB-S2 without multistream is not
distinguishable from DVB-S in this file.
