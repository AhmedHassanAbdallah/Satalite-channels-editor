#!/usr/bin/env python3
"""Writes ready_files/index.json for the app's "Ready files" screen.

Put channel files in ready_files/<receiver group>/<file name>; the folder name
is shown as the group and the file name (without extension) as the title.
"""
import datetime
import hashlib
import json
import os
import subprocess

ROOT = 'ready_files'


def updated(path):
    try:
        out = subprocess.run(['git', 'log', '-1', '--format=%cs', '--', path], capture_output=True, text=True).stdout
        if out.strip():
            return out.strip()
    except OSError:
        pass
    return datetime.date.fromtimestamp(os.path.getmtime(path)).isoformat()


def main():
    files = []
    for dirpath, _, names in os.walk(ROOT):
        for n in sorted(names):
            if n in ('index.json', 'README.md') or n.startswith('.'):
                continue
            full = os.path.join(dirpath, n)
            rel = os.path.relpath(full, ROOT).replace(os.sep, '/')
            data = open(full, 'rb').read()
            files.append({
                'path': rel,
                'title': os.path.splitext(n)[0].replace('_', ' '),
                'group': os.path.dirname(rel) or 'عام',
                'size': len(data),
                'sha256': hashlib.sha256(data).hexdigest(),
                'updated': updated(full),
            })
    files.sort(key=lambda f: (f['group'], f['title']))
    with open(os.path.join(ROOT, 'index.json'), 'w', encoding='utf-8') as f:
        json.dump({'version': 1, 'files': files}, f, ensure_ascii=False, indent=1)
        f.write('\n')
    print(f'{len(files)} ready files indexed')


if __name__ == '__main__':
    main()
