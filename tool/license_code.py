#!/usr/bin/env python3
"""Makes an activation code for one device (same codes as the app's
LicenseCodes.sign, lib/core/license/license_code.dart).

Needs the owner's PRIVATE key file, which is never committed or shared:

    pip install cryptography
    python3 tool/license_code.py arzoqi-license-private.pem K3ZA-BZPW M
    python3 tool/license_code.py arzoqi-license-private.pem K3ZA-BZPW C 45

Plans: D day, W week (7), M month (30), Q 3 months (91), H 6 months (182),
Y year (365), L lifetime, C a number of days.
The key can also come from the LICENSE_PRIVATE_KEY environment variable
(pass "-" as the file), as in .github/workflows/license_code.yml.
"""
import os
import re
import struct
import sys
import time
from datetime import datetime, timezone

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

B32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'
SPANS = {'D': 1, 'W': 7, 'M': 30, 'Q': 91, 'H': 182, 'Y': 365, 'L': -1}
LIFETIME = 0xFFFFFFFF


def b32(data):
    out, buf, bits = [], 0, 0
    for b in data:
        buf = ((buf << 8) | b) & 0xFFFF
        bits += 8
        while bits >= 5:
            out.append(B32[(buf >> (bits - 5)) & 31])
            bits -= 5
    if bits:
        out.append(B32[(buf << (5 - bits)) & 31])
    return ''.join(out)


def device_number(text):
    s = re.sub(r'[^A-Z0-9]', '', text.upper())
    if len(s) != 8 or any(c not in B32 for c in s):
        raise SystemExit('device number must be 8 letters/digits like K3ZA-BZPW')
    return s[:4] + '-' + s[4:]


def make_code(key, device, plan, days=0, now=None):
    plan = plan.upper()[:1]
    span = days if plan == 'C' else SPANS.get(plan)
    if span is None or (plan == 'C' and days < 1):
        raise SystemExit('plan must be one of D W M Q H Y L, or C with a number of days')
    now = time.time() if now is None else now
    hours = LIFETIME if span < 0 else (int(now * 1000) + 3599999) // 3600000 + span * 24
    message = f'ARZOQI1|{device_number(device)}|{plan}|{hours}'.encode()
    r, s = decode_dss_signature(key.sign(message, ec.ECDSA(hashes.SHA256())))
    body = struct.pack('>I', hours) + r.to_bytes(32, 'big') + s.to_bytes(32, 'big')
    return plan + b32(body), hours


def main(argv):
    if len(argv) < 4:
        raise SystemExit(__doc__)
    data = os.environ.get('LICENSE_PRIVATE_KEY', '').encode() if argv[1] == '-' else open(argv[1], 'rb').read()
    key = serialization.load_pem_private_key(data, None) if b'-----BEGIN' in data else \
        serialization.load_der_private_key(data, None)
    days = int(argv[4]) if len(argv) > 4 else 0
    code, hours = make_code(key, argv[2], argv[3], days)
    print(code)
    end = 'lifetime' if hours == LIFETIME else datetime.fromtimestamp(hours * 3600, timezone.utc).strftime('%Y-%m-%d %H:00 UTC')
    print(f'device {device_number(argv[2])}, ends {end}', file=sys.stderr)


if __name__ == '__main__':
    main(sys.argv)
