#!/usr/bin/env python3
"""Cuts the README's cropped screenshots out of the full screens test/release/readme_screenshots_test.dart
draws (ID-517), the size and framing the originals had, so the README's layout doesn't move.

Usage:  python scripts/readme-crops.py [language]   (after the README test, which writes build/readme_crops.json)

With a language, the copies under images/<language>/ are cut, from build/readme_crops_<language>.json (ID-1119).

Each crop keeps the original's size and puts its anchor (the dialog's title, or ABOUT's heading) where the
original had it. 99.01 is the main menu's header with the original's hand-drawn arrow copied back on.
Needs Pillow.
"""
import json
import os
import sys

from PIL import Image

import patient_save

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANGUAGE = sys.argv[1] if len(sys.argv) > 1 else ''
IMAGES = os.path.join(ROOT, 'images', LANGUAGE)

# name: (width, height, how far below the crop's top the anchor's top sat in the original)
CROPS = {
    '02.03-slot-created.png': (1440, 1221, 335),
    '02.04-ping-targets.png': (1440, 1204, 245),
    '07.02-about-update-watchdog.png': (1440, 1259, 50),
}

FULL_HEIGHT = 3120  # a screen the test draws, uncropped

# Cut from the anchor's top (less `above`) to the foot of the screen, full width: 02.01's region list, which is the sheet to the
# bottom, and 03.03, WATCHDOG's form from its email switch down. Taller than before by the HELP button (ID-739).
TO_BOTTOM = {
    '02.01-region-selection.png': 0,
    '03.03-watchdog-editing.png': 45,
}

# Cut exactly to the anchor's rectangle: 02.02, the PIA login's card.
RECTS = ['02.02-pia-creds.png', '06.02-reboot-countdown.png', 'install-helper-programs.png']

# 99.01: the header, as the original's 596 pixels, and where its arrow is.
HEADER_HEIGHT = 596
ARROW_BOX = (20, 280, 170, 565)


def crop_all():
    crops = f'readme_crops_{LANGUAGE}.json' if LANGUAGE else 'readme_crops.json'
    with open(os.path.join(ROOT, 'build', crops), encoding='utf-8') as f:
        anchors = json.load(f)
    for name, (width, height, above) in CROPS.items():
        path = os.path.join(IMAGES, name)
        full = Image.open(path)
        if full.size == (width, height):
            print(f'  {name}: already cropped, left as it is')
            continue
        top = max(0, min(int(anchors[name][1]) - above, full.height - height))
        save(full.crop((0, top, width, top + height)), path)
        print(f'  {name}: {width} x {height} from y {top}')
    for name, above in TO_BOTTOM.items():
        path = os.path.join(IMAGES, name)
        full = Image.open(path)
        if full.height != FULL_HEIGHT:
            print(f'  {name}: already cropped, left as it is')
            continue
        top = max(0, int(anchors[name][1]) - above)
        save(full.crop((0, top, full.width, full.height)), path)
        print(f'  {name}: from y {top} to the foot')
    for name in RECTS:
        path = os.path.join(IMAGES, name)
        full = Image.open(path)
        if full.height != FULL_HEIGHT:
            print(f'  {name}: already cropped, left as it is')
            continue
        left, top, right, bottom = (round(v) for v in anchors[name])
        save(full.crop((left, top, right, bottom)), path)
        print(f'  {name}: {right - left} x {bottom - top}')


def save(image, path):
    patient_save.patiently(lambda: image.save(path))


def header_with_arrow():
    path = os.path.join(IMAGES, '99.01-hamburger-off-main.png')
    # The arrow was drawn by hand on the English one, so a translated copy takes it from there.
    original = Image.open(os.path.join(ROOT, 'images', '99.01-hamburger-off-main.png')).convert('RGBA')
    header = Image.open(os.path.join(IMAGES, '00.0-main-menu.png')).convert('RGBA').crop((0, 0, 1440, HEADER_HEIGHT))
    header.paste(original.crop(ARROW_BOX), ARROW_BOX[:2])
    save(header.convert('RGB'), path)
    print(f'  99.01-hamburger-off-main.png: 00.0\'s header with the arrow')


if __name__ == '__main__':
    crop_all()
    header_with_arrow()
