# Compatibility

Support levels used everywhere in the app and the code:

| Level | Meaning | Required evidence |
|---|---|---|
| 1 · Detect | The file type is recognised | Detection tests |
| 2 · Read | Channels are read correctly | Read tests on real or format-accurate samples |
| 3 · Write | Edited files are written without data loss | Byte-exact round trip + edit/export/re-read tests |
| 4 · Device verified | A file written by the app was loaded on the real device and checked | Manual test on hardware, recorded below |

`FormatRegistry` refuses to register an adapter above level 1 that lists no verification.

## Supported now

| Format | Level | Evidence | Device verified |
|---|---|---|---|
| Enigma2 lamedb v4 + bouquets | 3 | 15 automated tests (`Enigma2AdapterTest`) | — not yet |
| Enigma2 lamedb v5 | 2 | v5 read test | — not yet |

## Under research (NOT supported, no read or write)

| Family | Status |
|---|---|
| GX (NationalChip) receivers | Samples exist in the reference archive; **not analysed yet** |
| Sunplus receivers | Samples exist in the reference archive; **not analysed yet** |
| Other brands in the archive (BIN/SDX/DB/SERVICE/CHL) | **Not analysed yet** |
| ALi, MStar, Montage, other chipsets | Need samples |
| Smart TVs (Samsung, LG, Sony, Philips, TCL, Hisense, …) | Need samples exported from each TV |

## Device test log

| Date | Device / model / software | Format | Operation tested | Result | Tester |
|---|---|---|---|---|---|
| — | — | — | — | No device tests recorded yet | — |

To add a row: export a file with the app, load it on the device, check channel names, order, hidden/locked state and playback, and record the result here.
