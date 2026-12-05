"""Writes the Arzoqi Sat icons from the masters rendered by tool/brand/logo.js.

    node tool/brand/logo.js /tmp/brand && python3 tool/brand/export_icons.py /tmp/brand
"""
import os
import sys

from PIL import Image

src = sys.argv[1]
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')


def load(name):
    return Image.open(os.path.join(src, name + '.png')).convert('RGBA')


def save(im, path, size, rgb=False):
    path = os.path.join(root, path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out = im.resize((size, size), Image.LANCZOS)
    if rgb:
        out = out.convert('RGB')
    out.save(path, optimize=True)


rounded, square = load('rounded'), load('square')
fg, bg, mono, mark = load('adaptive-fg'), load('adaptive-bg'), load('mono'), load('mark')

res = 'android/app/src/main/res'
for d, s in {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}.items():
    save(rounded, f'{res}/mipmap-{d}/ic_launcher.png', round(48 * s))
    save(fg, f'{res}/mipmap-{d}/ic_launcher_foreground.png', round(108 * s))
    save(bg, f'{res}/mipmap-{d}/ic_launcher_background.png', round(108 * s), rgb=True)
    save(mono, f'{res}/mipmap-{d}/ic_launcher_monochrome.png', round(108 * s))
save(rounded, f'{res}/drawable-xxhdpi/launch_logo.png', 480)

ios = 'ios/Runner/Assets.xcassets'
for pt, scales in {20: (1, 2, 3), 29: (1, 2, 3), 40: (1, 2, 3), 60: (2, 3), 76: (1, 2), 83.5: (2,), 1024: (1,)}.items():
    for s in scales:
        name = f'{pt:g}x{pt:g}@{s}x'
        save(square, f'{ios}/AppIcon.appiconset/Icon-App-{name}.png', round(pt * s), rgb=True)
for s, suffix in ((1, ''), (2, '@2x'), (3, '@3x')):
    save(rounded, f'{ios}/LaunchImage.imageset/LaunchImage{suffix}.png', 160 * s)

save(rounded, 'assets/brand/logo.png', 512)

# Google Play: 512 px icon (Play rounds it) and the 1024 x 500 feature graphic.
save(square, 'store/play/icon-512.png', 512)
Image.open(os.path.join(src, 'feature.png')).convert('RGB').save(os.path.join(root, 'store/play/feature-graphic.png'), optimize=True)
save(mark, 'assets/brand/mark.png', 512)
