#!/usr/bin/env python3
"""Draws README's four alert emails from the HTML test/release/email_pictures_test.dart writes (ID-950).

Usage:  python scripts/email-pictures.py   (run by scripts/redraw-pictures.py, after that test)

Chrome draws each page 640 pixels wide, and the empty foot below the email is cut off. Needs Chrome and Pillow.
"""
import json
import os
import shutil
import subprocess
import sys

from PIL import Image

import patient_save

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PAGES = os.path.join(ROOT, 'build', 'email_pictures')
NAMES = ['success', 'failed', 'recovered', 'deployed']
WIDTH, HEIGHT = 640, 3200
FOOT = 14  # what is left below the email's last line
CHROMES = [
    'C:/Program Files/Google/Chrome/Application/chrome.exe',
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
]


def find_chrome():
    for path in CHROMES + [shutil.which('google-chrome') or '']:
        if path and os.path.exists(path):
            return path
    sys.exit('Google Chrome was not found')


def foot_of(image):
    """The lowest row that isn't the page's plain background."""
    background = image.getpixel((2, 2))
    for y in range(image.height - 1, -1, -1):
        if any(image.getpixel((x, y)) != background for x in range(0, image.width, 4)):
            return y
    sys.exit('Chrome drew an empty page')


def languages():
    """'' for English, then each other listed language's code (ID-1119)."""
    with open(os.path.join(ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
        return ['', *(code for code, l in json.load(f).items() if l['storeFolder'])]


def main():
    chrome = find_chrome()
    for language, name in ((language, name) for language in languages() for name in NAMES):
        page = os.path.join(PAGES, language, f'{name}.html')
        raw = os.path.join(PAGES, language, f'{name}.png')
        if os.path.exists(raw):
            os.remove(raw)
        subprocess.run([chrome, '--headless=new', '--disable-gpu', '--hide-scrollbars', '--force-device-scale-factor=1',
                        f'--window-size={WIDTH},{HEIGHT}', f'--screenshot={raw}', 'file:///' + page.replace(os.sep, '/')],
                       check=True, capture_output=True, timeout=120)
        image = Image.open(raw).convert('RGB')
        foot = foot_of(image)
        if foot >= HEIGHT - 1:
            sys.exit(f'{name}: the email is longer than {HEIGHT} pixels, so its foot would be lost')
        os.makedirs(os.path.join(ROOT, 'images', language), exist_ok=True)
        target = os.path.join(ROOT, 'images', language, f'alert-email-{name}.png')
        cropped = image.crop((0, 0, WIDTH, min(HEIGHT, foot + FOOT)))
        patient_save.patiently(lambda: cropped.save(target, optimize=True))
        print(f'  {language or "en"} alert-email-{name}.png: {WIDTH} x {min(HEIGHT, foot + FOOT)}')


if __name__ == '__main__':
    main()
