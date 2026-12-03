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
| GX "chmax" `.chl` ([details](formats/gx-chl.md)) | 3 | `GxChlAdapterTest` (9 tests) + 6 real files: byte-exact round trip and verified edit cycle | — not yet |
| Sunplus `db15` `.bin` ([details](formats/sunplus-db15.md)) | 3 for channels (satellites/transponders: 2) | `SunplusDb15AdapterTest` (24 layouts, read + write) + all real db15 files: byte-exact rewrite and verified edit cycle + 21 SatPro exports reproduced byte for byte | — not yet |

Real sample files are tested locally only (`PrivateSamplesTest`, `UCE_PRIVATE_SAMPLES=<folder>`); they are not
in the repository because their redistribution rights are unknown.

## Reference archive coverage (2 archives, 171 files)

| Files | Content | Status |
|---|---|---|
| 124 `.bin` | Sunplus db15 (Vanilla, Multistream, Combo 4M/8M/16M, Combo2517, Sun Plus Dakki, NET-1TN-LED, Royal/Star Net, BlueMenu, 90 % 702) | Read + channel write |
| 6 `.chl` (2 inside nested RARs) | GX chmax | Read + write |
| 25 `.sdx` | GX (Qmax, H-series, Salik …): high-entropy, compressed or encrypted | **Not understood** |
| 4 `.bin` | "SIPDB" (Golden Menu) | **Not analysed yet** |
| 2 `.bin` | H1 MINI PLUS: 4 MB flash images, not a channel list | Out of scope for now |
| 10 images | Screenshots / photos in the sample folders | Not channel data |

## Under research (NOT supported, no read or write)

| Family | Status |
|---|---|
| GX `.sdx` (Qmax, H-series, Salik …) | 25 samples; content is compressed or encrypted, structure unknown |
| SIPDB (Golden Menu) | 4 samples; not analysed yet |
| Full flash images (H1 MINI PLUS) | 2 samples; channel area not located |
| ALi, MStar, Montage, other chipsets | Need samples |
| Smart TVs (Samsung, LG, Sony, Philips, TCL, Hisense, …) | Need samples exported from each TV |

## Device test log

| Date | Device / model / software | Format | Operation tested | Result | Tester |
|---|---|---|---|---|---|
| — | — | — | — | No device tests recorded yet | — |

To add a row: export a file with the app, load it on the device, check channel names, order, hidden/locked state and playback, and record the result here.
