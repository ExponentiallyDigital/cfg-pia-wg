#!/usr/bin/env python3
"""The README's widget picture in each other language (ID-1119).

Usage:  python scripts/widget-pictures.py   (run by scripts/redraw-pictures.py)

A widget is drawn by the phone's system, not by the app, so no test can draw it. images/home-screen-widgets.png was made
from real screenshots; each language's copy is that picture with its lines of text repainted in the app's own words, at
the positions below. Region names and the invented device names stay, and so do the
positions in Arabic, where a phone would turn the widget round. If the English picture is replaced, read the new
positions from it and change LINES. Needs Flutter (for its Roboto fonts) and Pillow.
"""
import json
import os
import shutil
import sys

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import arabic_text  # noqa: E402
import patient_save  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENGLISH = os.path.join(ROOT, 'images', 'home-screen-widgets.png')
DEVICES5 = 'TV-Lounge, Laptop-Study, Router-Test, Phone'
DEVICES1 = 'TABLET, GamesConsole'


def fonts():
    flutter = shutil.which('flutter')
    if not flutter:
        raise SystemExit('flutter is not on the PATH')
    return os.path.join(os.path.dirname(os.path.realpath(flutter)), 'cache', 'artifacts', 'material_fonts')


def read(path):
    with open(os.path.join(ROOT, path), encoding='utf-8') as f:
        return json.load(f)


def words(code):
    arb = read(f'lib/l10n/app_{code}.arb')

    def plural(key, n):
        body = arb[key]
        return body[body.index('other{') + 6:body.rindex('}}')].replace('{count}', str(n))

    return {
        'protected': arb['wProtected'],
        'summary': arb['wUpPinned'].replace('{tunnels}', plural('wTunnels', 2)).replace('{pinned}', plural('wPinned', 6)),
        'up': arb['wUp'],
        'checked': arb['wChecked'].replace('{time}', '09:59'),
    }


def lines(w):
    """Each line to repaint: its box in the English picture, the English there (None where the widget cut it), the new
    words, the right edge they may reach, and how far in the words start when an icon leads the box."""
    return [
        # The small widget's box ends at 719, and its lines are one line each, cut as Android cuts them.
        ((292, 116, 458, 147), 'Protected', w['protected'], 700, 0),
        ((291, 167, 653, 199), '2 tunnels up • 6 assigned', w['summary'], 700, 0),
        ((563, 351, 760, 387), 'Protected', w['protected'], 778, 40),
        ((166, 529, 775, 561), None, f"wgc5 • {w['up']} • {DEVICES5}", 778, 0),
        ((166, 688, 688, 720), 'wgc1 • up • ' + DEVICES1, f"wgc1 • {w['up']} • {DEVICES1}", 778, 0),
        ((106, 812, 423, 838), 'Router checked 09:59', w['checked'], 800, 0),
    ]


def fit(text, width_of, limit):
    """[text], cut with three dots when it is wider than [limit], as the widget cuts it."""
    if width_of(text) <= limit:
        return text
    while text and width_of(text + '...') > limit:
        text = text[:-1]
    return text.rstrip(', ') + '...'


def paint(code, font_folder):
    image = Image.open(ENGLISH).convert('RGB')
    draw = ImageDraw.Draw(image)
    for (x, y, x2, y2), old, new, limit, indent in lines(words(code)):
        x += indent
        region = image.crop((x, y, x2, y2))
        colours = sorted(region.getcolors(region.width * region.height), reverse=True)
        background = colours[0][1]
        ink = max((c for n, c in colours if n > 8), key=lambda c: sum(abs(a - b) for a, b in zip(c, background)))
        face = os.path.join(font_folder, 'Roboto-Medium.ttf' if old == 'Protected' else 'Roboto-Regular.ttf')
        if code == 'ja':
            face = 'C:/Windows/Fonts/YuGothM.ttc'  # nor Japanese (ID-1049)
        elif any('\u4e00' <= c <= '\u9fff' for c in new):
            face = 'C:/Windows/Fonts/msyh.ttc'  # Roboto has no Chinese (ID-1124)
        # The size whose text is as wide as the English was, or as tall as the box for the line that was cut.
        size = 12
        while True:
            left, top, right, bottom = ImageFont.truetype(face, size + 1).getbbox(old or 'wgc5 • up • TV')
            if (old and right - left > x2 - x) or (not old and bottom - top > y2 - y):
                break
            size += 1
        font = ImageFont.truetype(face, size)
        arabic = arabic_text.has_arabic(new)
        weight = 500 if old == 'Protected' else 400
        width_of = (lambda t: arabic_text.width(t, size, weight)) if arabic else font.getlength
        text = fit(new, width_of, limit - x)
        draw.rectangle((x - 2, y - 4, max(x2, x + width_of(text)) + 3, y2 + 7), fill=background)
        if arabic:
            arabic_text.draw(image, x, (y + y2) / 2, text, size, ink, weight)
        else:
            draw.text((x, y - font.getbbox(old or 'wgc5')[1]), text, font=font, fill=ink)
    target = os.path.join(ROOT, 'images', code, 'home-screen-widgets.png')
    os.makedirs(os.path.dirname(target), exist_ok=True)
    patient_save.patiently(lambda: image.save(target, optimize=True))
    print(f'  {code} home-screen-widgets.png')


def main():
    folder = fonts()
    for code, language in read('lib/l10n/languages.json').items():
        if language['storeFolder']:
            paint(code, folder)


if __name__ == '__main__':
    main()
