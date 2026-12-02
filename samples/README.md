# Samples

**Do not commit receiver or TV channel files to this repository.** It is public, and the files' redistribution rights are unknown. `.gitignore` already excludes `samples/private/` and `*.rar`.

## Analysing the reference archive locally

Requirements:
- JDK 17+;
- for RAR/7z input, one of `7zz`, `7z` or `unrar` on `PATH`. Archives are extracted into a temporary folder, and paths are checked before use.

```bash
mkdir -p samples/private
cp "/path/to/ملفات صن و جى اكس ش 11.rar" samples/private/

./gradlew :tools:format-lab:run --args="index samples/private --out samples/private/lab"
```

Output in `samples/private/lab/`:
- `catalog.json`: one entry per file, with size, SHA-256, entropy, text/encoding, record-stride candidates, strings, fingerprint and similar files. It also has empty curation fields (`family`, `manufacturer`, `models`, `understanding`, `readStatus`, `writeStatus`, `notes`) to fill in during analysis.
- `REPORT.md`: summary by extension, duplicates, header clusters, similarity clusters, and byte diffs between same-size files.

Other commands:

```bash
./gradlew :tools:format-lab:run --args="probe <file>"          # full report for one file
./gradlew :tools:format-lab:run --args="diff <fileA> <fileB>"  # byte-level differences
```

## Most useful samples to provide

For each device:
1. The channel file exported from the device.
2. The same file after **one** known change made on the device (rename one channel, delete one, move one).
3. The brand, model, software version and the menu path used to export.

Pairs like this reveal field positions far faster than single files.
