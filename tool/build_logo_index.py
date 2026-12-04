#!/usr/bin/env python3
"""Builds assets/data/channel_logos.json from the public iptv-org database
(https://github.com/iptv-org/database, released into the public domain).

Keys use the app's ChannelLogos.key(): lowercase a-z, 0-9 and '+', without
trailing hd/fhd/uhd/sd/4k/tv/channel. Only PNG/JPEG/WebP logos (Flutter shows
them without extra code), no adult or closed channels, and only countries a
Middle East / North Africa dish usually receives, to keep the file small.
"""
import datetime
import json
import re
import sys
import urllib.request

API = 'https://iptv-org.github.io/api/'
OUT = 'assets/data/channel_logos.json'
COUNTRIES = {
    'EG', 'SA', 'AE', 'QA', 'KW', 'BH', 'OM', 'JO', 'LB', 'SY', 'IQ', 'YE', 'PS', 'SD', 'LY', 'TN', 'DZ', 'MA',
    'MR', 'TR', 'IR', 'GB', 'FR', 'DE', 'US', 'IN', 'PK', 'ES', 'IT', 'RU', 'CY', 'GR',
}
TAIL = re.compile(r'(fhd|uhd|hd|sd|4k|tv|channel)$')


def get(name):
    req = urllib.request.Request(API + name, headers={'User-Agent': 'SatMasterEditor logo index'})
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.load(r)


def key(name):
    k = ''.join(c for c in name.lower() if c.isascii() and (c.isalnum() or c == '+'))
    for _ in range(3):
        m = TAIL.search(k)
        if not m or m.start() < 2:
            break
        k = k[:m.start()]
    return k


def main():
    channels = get('channels.json')
    try:
        logos = get('logos.json')
    except Exception:  # older API: logo inside channels.json
        logos = []
    best = {}
    for l in logos:
        fmt = (l.get('format') or '').upper()
        url = l.get('url') or ''
        if fmt == 'SVG' or url.lower().endswith('.svg') or not url.startswith('https://'):
            continue
        score = (l.get('feed') is None, min(l.get('width') or 0, 512))
        cur = best.get(l['channel'])
        if cur is None or score > cur[0]:
            best[l['channel']] = (score, url)
    out = {}
    for c in channels:
        if c.get('is_nsfw') or c.get('closed') or c.get('country') not in COUNTRIES:
            continue
        url = best.get(c['id'], (None, c.get('logo')))[1]
        if not url or url.lower().endswith('.svg'):
            continue
        for n in [c.get('name', '')] + list(c.get('alt_names') or []):
            k = key(n)
            if len(k) >= 2:
                out.setdefault(k, url)
    data = {
        'version': 1,
        'updated_at': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
        'source': 'iptv-org/database (public domain)',
        'logos': dict(sorted(out.items())),
    }
    with open(OUT, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False, indent=0)  # one logo per line: small diffs
        f.write('\n')
    print(f'{len(out)} logo keys written to {OUT}', file=sys.stderr)


if __name__ == '__main__':
    main()
