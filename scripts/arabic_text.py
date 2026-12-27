#!/usr/bin/env python3
"""Draws a line of Arabic for the picture scripts, which Pillow can't: it draws each letter alone, from the left (ID-1050).

Used by play-screenshots.py, app-store-screenshots.py and widget-pictures.py for text that has Arabic letters in it. Chrome,
which redraw-pictures.py needs already for the emails, joins the letters and puts the words in order. A line is drawn once,
large, as white on black, and scaled to the size asked for.
"""
import functools
import html
import os
import re
import subprocess
import tempfile

from PIL import Image

import importlib.util

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DRAWN = 160  # the size a line is drawn at
LINE = 256  # the height kept: the line's box, with room above and below for the letters' marks
PAGE = 7000


def has_arabic(text):
    return re.search('[\u0600-\u06ff]', text) is not None


def _chrome():
    spec = importlib.util.spec_from_file_location('email_pictures', os.path.join(ROOT, 'scripts', 'email-pictures.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.find_chrome()


@functools.lru_cache(maxsize=None)
def drawn(text, weight):
    """[text] on one line at DRAWN pixels, white on black, as wide as its ink."""
    page = ('<!DOCTYPE html><meta charset="utf-8"><body style="margin:0;background:#000;overflow:hidden">'
            f'<div dir="auto" style="position:absolute;left:40px;top:40px;white-space:pre;color:#fff;font:{weight} {DRAWN}px/{LINE}px '
            f"'Noto Sans Arabic','Noto Sans','Segoe UI',sans-serif\">{html.escape(text)}</div>")
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        source, shot = os.path.join(tmp, 'line.html'), os.path.join(tmp, 'line.png')
        with open(source, 'w', encoding='utf-8') as f:
            f.write(page)
        subprocess.run([_chrome(), '--headless=new', '--disable-gpu', '--hide-scrollbars', '--force-device-scale-factor=1',
                        f'--user-data-dir={os.path.join(tmp, "profile")}', f'--window-size={PAGE},{LINE + 80}', f'--screenshot={shot}',
                        'file:///' + source.replace(os.sep, '/')], check=True, capture_output=True, timeout=120)
        with Image.open(shot) as im:
            ink = im.convert('L')
    box = ink.getbbox()
    if not box or box[2] >= ink.width - 4:
        raise SystemExit(f'Chrome drew nothing, or more than fits: {text!r}')
    return ink.crop((box[0], 40, box[2], 40 + LINE))


def width(text, size, weight=700):
    return drawn(text, weight).width * size / DRAWN


def draw(image, x, middle, text, size, colour, weight=700):
    """[text] on [image] in [colour], its left edge at [x] and its line centred on [middle]."""
    line = drawn(text, weight)
    line = line.resize((max(1, round(line.width * size / DRAWN)), max(1, round(line.height * size / DRAWN))), Image.LANCZOS)
    image.paste(Image.new('RGB', line.size, colour), (round(x), round(middle - line.height / 2)), line)
