#!/usr/bin/env python3
"""Writes ready_files/index.json for the app's "Ready files" screen.

Layout: ready_files/<receiver group>/[<variant folders>/]<original file name>.
The first folder is the group shown in the app. The title is the file name
without its extension, followed by its variant folders in brackets; when the
name says nothing to a person (no Arabic, e.g. GX6605H_DatabaseV66.05_1.sdx,
kept as is because receivers look for it), the variant folders are the title
instead (plus the name when the folder holds several files). Pictures (jpg, png, webp)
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


def title_of(parts, siblings=1):
    """parts: path inside ready_files, split on '/' (group first); siblings:
    files (not pictures) in the same folder."""
    stem = parts[-1]
    while True:
        base, ext = os.path.splitext(stem)
        if not ext or len(ext) > 8:
            break
        stem = base
        if ext.lower() != '.bin':  # "name.bin.bin" loses both
            break
    stem = ' '.join(stem.replace('_', ' ').split())
    variants = ' / '.join(parts[1:-1])
    if not variants:
        return stem
    if not ARABIC.search(stem):
        # The name means nothing to a person: the variant folders say it.
        return variants if siblings == 1 else f'{variants} • {stem}'
    # A second version of a file that is also in the group's own folder.
    return f'{stem} ({variants})'


def main():
    files = []
    for dirpath, dirnames, names in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if not d.startswith('.')]
        siblings = sum(1 for n in names if not n.startswith('.') and n not in ('index.json', 'README.md')
                       and not n.lower().endswith(IMAGES))
        for n in sorted(names):
            if n in ('index.json', 'README.md') or n.startswith('.'):
                continue
            full = os.path.join(dirpath, n)
            rel = os.path.relpath(full, ROOT).replace(os.sep, '/')
            parts = rel.split('/')
            data = open(full, 'rb').read()
            files.append({
                'path': rel,
                'title': title_of(parts, siblings),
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
