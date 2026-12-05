#!/usr/bin/env python3
"""Imports a receiver channel-file collection into receiver_files/.

Usage: python3 -I tool/import_receiver_files.py <collection dir> [receiver_files]

The collection holds receivers.json (receivers: name, chips, img, files with
id, language, religion, sats, w = who arranged the list, d = date, sha),
files/<id>.bin and images/<n>.webp. The import:

- checks every file against its SHA-256,
- unpacks RAR files holding a single file (needs `unrar`) so the receiver
  file itself is published,
- stores each distinct file once, as files/<id>/<name>, where the name is
  the one the receiver looks for when it is known (GX .sdx names by chip and
  channel header, as in ready_files/), else <id> with an extension by type,
- copies the receiver photos and writes catalog.json.

The fields the app's parsers decide (format, editable, tv, radio) are kept
from the previous catalog.json for unchanged files and are refreshed by
`UPDATE_RECEIVER_CATALOG=1 flutter test test/receiver_files_test.dart`.
Collection files are data only: nothing in them is run.
"""
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib

DECOR = re.compile('[۩◄►★☆•|]+')


def clean_author(w):
    w = DECOR.sub(' ', w or '').replace('ـ', '')
    w = re.sub(r'^\s*م\s*:\s*', '', w)
    return ' '.join(w.split())


def gx_name(data):
    """Receiver file name of a GX .sdx file, or None when it is not one."""
    if data[:4] != b'CDX\x00' or len(data) < 66:
        return None
    chip = struct.unpack_from('<H', data, 0x36)[0]
    if chip == 100:
        return 'GX_HD_DatabaseV1.00_1.sdx'
    try:
        d = zlib.decompress(data[64:])
    except zlib.error:
        return None
    tv, radio = struct.unpack_from('<2H', data, 0x24)

    def lines_up(h):
        o = d.find(b'\x55\x55')
        for _ in range(tv + radio):
            if o < 0 or d[o:o + 2] != b'\x55\x55':
                return False
            extra = 4 if h == 42 and d[o + 0x1B] & 0x40 else 0
            o += h + ((d[o + 4] + 3) & ~3) + (d[o + 5] + d[o + 6]) * 8 + extra
        return True

    if lines_up(35):
        return 'GX6605_HD_DatabaseV66.05_1.sdx'
    if lines_up(42):
        return 'GX6605H_DatabaseV66.05_1.sdx'
    return None


def extension(data):
    if data[:15] == b'{"Type":"index"':
        return '.chl'
    if data[:16] == b'SQLite format 3\x00':
        return '.db'
    if data[:4] == b'Rar!':
        return '.rar'
    if data[:2] == b'PK':
        return '.zip'
    return '.bin'


def unrar_single(data):
    """(name, bytes) of the only file inside a RAR archive, else None."""
    if not shutil.which('unrar'):
        return None
    with tempfile.TemporaryDirectory() as tmp:
        arc = os.path.join(tmp, 'a.rar')
        out = os.path.join(tmp, 'out')
        os.mkdir(out)
        with open(arc, 'wb') as f:
            f.write(data)
        r = subprocess.run(['unrar', 'e', '-p-', '-o+', '-inul', arc, out + os.sep], capture_output=True)
        if r.returncode != 0:
            return None
        names = [n for n in os.listdir(out) if os.path.isfile(os.path.join(out, n))
                 and not os.path.islink(os.path.join(out, n))]
        if len(names) != 1:
            return None
        with open(os.path.join(out, names[0]), 'rb') as f:
            return names[0], f.read()


def main():
    src = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else 'receiver_files'
    receivers = json.load(open(os.path.join(src, 'receivers.json'), encoding='utf-8'))
    old = {}
    try:
        old = {f['sha256']: f for f in json.load(open(os.path.join(out, 'catalog.json'), encoding='utf-8'))['files']}
    except (OSError, ValueError, KeyError):
        pass

    for sub in ('files', 'images'):
        shutil.rmtree(os.path.join(out, sub), ignore_errors=True)
        os.makedirs(os.path.join(out, sub))

    by_sha = {}  # published sha -> file entry
    canonical = {}  # source id -> published id
    files = []
    problems = []

    def publish(fid, meta):
        path = os.path.join(src, 'files', f'{fid}.bin')
        if not os.path.isfile(path):
            return None
        data = open(path, 'rb').read()
        if meta.get('sha') and hashlib.sha256(data).hexdigest() != meta['sha']:
            problems.append(f'{fid}: SHA-256 does not match, skipped')
            return None
        name = None
        if data[:4] == b'Rar!':
            inner = unrar_single(data)
            if inner:
                name, data = inner
        sha = hashlib.sha256(data).hexdigest()
        if sha in by_sha:
            return by_sha[sha]['id']
        name = gx_name(data) or name or f'{fid}{extension(data)}'
        rel = f'files/{fid}/{name}'
        os.makedirs(os.path.join(out, 'files', str(fid)), exist_ok=True)
        with open(os.path.join(out, rel), 'wb') as f:
            f.write(data)
        entry = {
            'id': fid,
            'path': rel,
            'name': name,
            'size': len(data),
            'sha256': sha,
            'sats': meta.get('sats') or 'other',
            'language': meta.get('language') or '',
            'religion': meta.get('religion') or 'none',
            'author': clean_author(meta.get('w')),
            'date': (meta.get('d') or '').replace('/', '-'),
        }
        prev = old.get(sha)
        for k in ('format', 'editable', 'tv', 'radio'):
            if prev and k in prev:
                entry[k] = prev[k]
        by_sha[sha] = entry
        files.append(entry)
        return fid

    out_receivers = []
    for key in sorted(receivers, key=lambda k: int(k) if k.isdigit() else k):
        r = receivers[key]
        refs = []
        for f in r.get('files', []):
            if not f.get('uploaded'):
                continue
            if f['id'] not in canonical:
                canonical[f['id']] = publish(f['id'], f)
            pid = canonical[f['id']]
            if pid is None or any(x['id'] == pid for x in refs):
                continue
            ref = {'id': pid}
            if f.get('tag') in ('chip', 'unverified', 'flash'):
                ref['tag'] = f['tag']
            refs.append(ref)
        if not refs:
            continue
        image = None
        img = r.get('img')
        if img and os.path.isfile(os.path.join(src, img)) and img.lower().endswith(('.webp', '.png', '.jpg', '.jpeg')):
            image = f'images/{key}{os.path.splitext(img)[1].lower()}'
            shutil.copyfile(os.path.join(src, img), os.path.join(out, image))
        name = ' '.join((r.get('name') or '').split())
        out_receivers.append({
            'id': int(key) if key.isdigit() else key,
            'name': re.sub(r'^ريسيفر\s+', '', name),
            'chips': [' '.join(c.split()) for c in r.get('chips', []) if c.strip()],
            **({'image': image} if image else {}),
            'files': refs,
        })

    files.sort(key=lambda f: f['id'])
    with open(os.path.join(out, 'catalog.json'), 'w', encoding='utf-8') as f:
        json.dump({'version': 1, 'receivers': out_receivers, 'files': files}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    print(f'{len(out_receivers)} receivers, {len(files)} files, {sum(x["size"] for x in files)} bytes')
    for p in problems:
        print('!', p)


if __name__ == '__main__':
    main()
