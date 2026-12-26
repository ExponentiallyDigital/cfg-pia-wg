#!/usr/bin/env python3
"""Fails when a picture holds a box in place of a character (ID-1136).

Usage:  python scripts/find_boxes.py "images/**/*.png"   (run by scripts/redraw-pictures.py, on the drawings; Windows only)

A font with no glyph for a character draws a box, crossed or empty by the font, and the text recognition that
check_pictures.py uses reads nothing there. So the two box shapes are slid over the whole picture, at every size, and a
place that matches one is a hit. On build 631's pictures the real boxes scored 0.93 to 1.00, and the box-shaped parts of
two properly drawn Chinese characters scored 0.83, so CUT sits between. Read the drawings, not the shrunken store copies.
Needs numpy, Pillow and Flutter's fonts.
"""
import glob
import os
import shutil
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image, ImageDraw, ImageFont

SIZES = range(18, 73)  # type sizes in pixels: a box is about 0.7 of this high
CUT = 0.90
PAD = 2


def fonts():
    """The font that draws each kind of box, as the pictures' test loads them."""
    flutter = shutil.which('flutter') or ''
    return {
        'crossed': os.path.join(os.path.dirname(os.path.realpath(flutter)), 'cache', 'artifacts', 'material_fonts', 'Roboto-Regular.ttf'),
        'empty': os.path.join(os.environ.get('LOCALAPPDATA', ''), 'Microsoft', 'Windows', 'Fonts', 'DroidSansMono.ttf'),
    }


def templates():
    seen, out = set(), []
    for name, path in fonts().items():
        for px in SIZES:
            im = Image.new('L', (px * 3, px * 3), 0)
            ImageDraw.Draw(im).text((px, px), '\u4e2d', font=ImageFont.truetype(path, px), fill=255)
            x0, y0, x1, y1 = im.getbbox()
            a = np.asarray(im.crop((x0 - PAD, y0 - PAD, x1 + PAD, y1 + PAD)), dtype=np.float32)
            if (name, a.shape) not in seen:
                seen.add((name, a.shape))
                out.append((name, a))
    return out


def fast(n):
    """The next size with no prime factor over 5, which the transform is quick on."""
    while True:
        m = n
        for p in (2, 3, 5):
            while m % p == 0:
                m //= p
        if m == 1:
            return n
        n += 1


def hits(path):
    """(path, hits), each hit (score, kind, x, y, width, height), best first."""
    g = np.asarray(Image.open(path).convert('L'), dtype=np.float32)
    big = max(SIZES) * 2
    shape = (fast(g.shape[0] + big), fast(g.shape[1] + big))
    image = np.fft.rfft2(g, shape)
    sums = np.zeros((g.shape[0] + 1, g.shape[1] + 1))
    squares = sums.copy()
    sums[1:, 1:] = g.astype(float).cumsum(0).cumsum(1)
    squares[1:, 1:] = (g.astype(float) ** 2).cumsum(0).cumsum(1)
    found = []
    for name, t in templates():
        h, w = t.shape
        if h > g.shape[0] or w > g.shape[1]:
            continue
        t0 = t - t.mean()
        norm = np.sqrt((t0 * t0).sum())
        corr = np.fft.irfft2(image * np.conj(np.fft.rfft2(t0, shape)), shape)[:g.shape[0] - h + 1, :g.shape[1] - w + 1]

        def window(s):
            return s[h:, w:] - s[:-h, w:] - s[h:, :-w] + s[:-h, :-w]

        var = window(squares) - window(sums) ** 2 / (h * w)
        # A flat patch can't be a box; 100 is about the contrast of grey text on a dark ground.
        score = np.where(var > h * w * 100, corr / (np.sqrt(np.maximum(var, 1)) * norm), 0)
        for y, x in zip(*np.nonzero(score >= CUT)):
            found.append((float(score[y, x]), name, int(x), int(y), w - 2 * PAD, h - 2 * PAD))
    kept = []
    for f in sorted(found, reverse=True):
        if all(abs(f[2] - k[2]) > 8 or abs(f[3] - k[3]) > 12 for k in kept):
            kept.append(f)
    return path.replace('\\', '/'), kept


def main(patterns):
    paths = [p for pattern in patterns for p in sorted(glob.glob(pattern, recursive=True))]
    if not paths:
        print('find_boxes: no pictures match', *patterns)
        return 1
    bad = 0
    with ProcessPoolExecutor(max_workers=8) as pool:
        for path, found in pool.map(hits, paths):
            if found:
                bad += 1
                print('%s: %d boxes, best %.2f, rows at %s' % (path, len(found), found[0][0], sorted({f[3] for f in found})[:8]))
    print('%d pictures searched: %s' % (len(paths), '%d hold boxes' % bad if bad else 'no boxes'))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:] or ['images/**/*.png']))
