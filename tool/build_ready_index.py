#!/usr/bin/env python3
"""Writes ready_files/index.json for the app's "Ready files" screen.

Layout: ready_files/<receiver group>/[<variant folders>/]<original file name>.
The first folder is the group shown in the app. The title is the file name
without its extension; when the name says nothing to a person (no Arabic,
e.g. GX6605H_DatabaseV66.05_1.sdx, kept as is because receivers look for
it), the variant folders are the title instead. Pictures (jpg, png, webp)
are listed with kind "image" and shown as the group's receiver photos.
"""
import datetime
import hashlib
import json
import os
import re
import subprocess

ROOT = 'ready_files'
IMAGES = ('.jpg', '.jpeg', '.png', '.webp')
ARABIC = re.compile('[؀-ۿ]')


def updated(path):
    try:
        out = subprocess.run(['git', 'log', '-1', '--format=%cs', '--', path], capture_output=True, text=True).stdout
        if out.strip():
            return out.strip()
    except OSError:
        pass
    return datetime.date.fromtimestamp(os.path.getmtime(path)).isoformat()


def title_of(parts):
    """parts: path inside ready_files, split on '/' (group first)."""
    stem = parts[-1]
    while True:
        base, ext = os.path.splitext(stem)
        if not ext or len(ext) > 8:
            break
        stem = base
        if ext.lower() != '.bin':  # "name.bin.bin" loses both
            break
    stem = ' '.join(stem.replace('_', ' ').split())
    variants = parts[1:-1]
    if variants and not ARABIC.search(stem):
        return ' / '.join(variants)
    return stem


def main():
    files = []
    for dirpath, dirnames, names in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if not d.startswith('.')]
        for n in sorted(names):
            if n in ('index.json', 'README.md') or n.startswith('.'):
                continue
            full = os.path.join(dirpath, n)
            rel = os.path.relpath(full, ROOT).replace(os.sep, '/')
            parts = rel.split('/')
            data = open(full, 'rb').read()
            files.append({
                'path': rel,
                'title': title_of(parts),
                'group': parts[0] if len(parts) > 1 else 'عام',
                'kind': 'image' if n.lower().endswith(IMAGES) else 'file',
                'size': len(data),
                'sha256': hashlib.sha256(data).hexdigest(),
                'updated': updated(full),
            })
    files.sort(key=lambda f: (f['group'], f['kind'] != 'image', f['title'], f['path']))
    with open(os.path.join(ROOT, 'index.json'), 'w', encoding='utf-8') as f:
        json.dump({'version': 1, 'files': files}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    print(f'{len(files)} ready files indexed')


if __name__ == '__main__':
    main()
