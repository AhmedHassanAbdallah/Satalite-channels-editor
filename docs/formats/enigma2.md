# Enigma2 (lamedb + bouquets)

| | |
|---|---|
| Adapters | `enigma2.lamedb4` (level 3: write), `enigma2.lamedb5` (level 2: read) |
| Code | `formats/enigma2/src/main/kotlin/com/uce/formats/enigma2/` |
| Tests | `formats/enigma2/src/test/kotlin/.../Enigma2AdapterTest.kt` (15 tests) |
| Device verified (level 4) | **No.** The fixtures were written from the public format. No file from a physical receiver has been loaded back onto a receiver yet. |

## Files

On the receiver these files live in `/etc/enigma2/`. The app accepts them as separate picked files, or as a ZIP of the folder (subfolders are fine).

| File | Role | Read | Write |
|---|---|---|---|
| `lamedb` (`eDVB services /4/`) | Transponders + services | ✓ | ✓ |
| `lamedb5` (`eDVB services /5/`) | Same data, one line per record | ✓ | ✗ (refused, explicit message) |
| `bouquets.tv` / `bouquets.radio` | Index of user bouquets | ✓ | ✓ |
| `userbouquet.*.tv` / `.radio` | Bouquet contents | ✓ | ✓ |
| `satellites.xml` | Satellite names (optional) | names only | copied unchanged |
| anything else (`blacklist`, `whitelist`, …) | — | kept | copied unchanged |

## lamedb v4 structure

```
eDVB services /4/
transponders
<dvb namespace>:<tsid>:<onid>
	s <freq>:<sr>:<pol>:<fec>:<pos>:<inv>:<flags>[:<system>:<mod>:<rolloff>:<pilot>[:<is_id>:<pls_code>:<pls_mode>[:<t2mi...>]]]
/
end
services
<sid>:<namespace>:<tsid>:<onid>:<type>:<number>[:...]
<name>
p:<provider>,c:<cc><pid hex>,C:<caid>,f:<flags>
end
Have a lot of bugs!
```

- **Transponder line:** `s` = satellite, `t` = terrestrial, `c` = cable.
  - Frequency is in kHz, symbol rate in sym/s.
  - Polarisation: 0=H, 1=V, 2=L, 3=R.
  - Position is in tenths of a degree East. West is negative (e.g. `-70`) or `3600 − x`.
- **Service data line:**
  - `c:` tokens are two decimal digits (the cache type) followed by 4 hex digits: `00` video PID, `01` audio, `02` teletext, `03` PCR, `04` AC3, `05` video type, …
  - `f:` is a hex flag field; bit `0x02` = hidden.
- **Satellite id:** the model uses `sat:<tenths>`. The namespace's upper 16 bits carry the orbital position.

## Bouquet reference

```
#SERVICE 1:0:<type>:<sid>:<tsid>:<onid>:<namespace>:0:0:0:[<url>:<name>]
#DESCRIPTION <custom name>
#SERVICE 1:64:<n>:0:0:0:0:0:0:0::<marker text>
```

Entries the app does not understand (streams, sub-bouquets, alternatives) become `ListEntry.Opaque` and are written back exactly as they were.

## How writing preserves data

1. Every parsed line keeps its raw text in `extras`.
2. On write, a record whose decoded value is unchanged is emitted **verbatim**. A changed tuning line is **patched token by token**: only the changed tokens are re-encoded, and unknown trailing tokens stay.
3. Header, trailer text, line endings and a missing final newline are preserved.
4. New lists get a new file `userbouquet.uce_<name>.tv` and a line in the index. Deleted lists have their file and index line removed.
5. The export pipeline then re-reads the output and compares it semantically with the edited model. Any difference blocks the export.

## Test coverage (all passing)

- Detection: normal name, renamed file (by header), unrelated file rejected, v4/v5 separation.
- Reading: counts/stats, satellite/terrestrial/cable tuning, names/providers/PIDs/satellite names, bouquets with markers/custom names/streams/dangling refs.
- Writing:
  - byte-exact round trip;
  - edit → export → re-read cycle;
  - token patching;
  - switching DVB-S → DVB-S2 (and refusal when S2 fields are missing);
  - new and deleted lists;
  - malformed input;
  - v5 read + write refusal;
  - ZIP with a folder structure.

## Not done / known limits

- No test on a physical receiver yet. The level-4 badge requires one.
- lamedb v5 writing is disabled.
- Adding brand-new transponders/services from scratch (e.g. from an online database) is not exposed in the UI yet. The editor renames, deletes, hides, locks, reorders, sorts and manages lists.
- `satellites.xml` is only read for names, and is never rewritten.
