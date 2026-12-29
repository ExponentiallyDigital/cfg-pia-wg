#!/usr/bin/env python3
"""Fails when a picture holds a box in place of a character (ID-1136).

Usage:  python scripts/find_boxes.py "images/**/*.png"   (run by scripts/redraw-pictures.py, on the drawings; Windows only)

A font with no glyph for a character draws a box, crossed or empty by the font, and the text recognition that
check_pictures.py uses reads nothing there. So the two box shapes are slid over the whole picture, at every size, and a
place that matches one is a hit. On build 631's pictures the real boxes scored 0.93 to 1.00, and the box-shaped parts of
two properly drawn Chinese characters scored 0.83, so CUT sits between. Read the drawings, not the shrunken store copies.
Needs numpy, Pillow and Flutter's fonts.

The sums are made by PyTorch when it is there, on the graphics card if it can use one, and by numpy when it isn't (ID-1335).
On 2026-12-29 one picture took 0.2 to 0.5 seconds on an RTX 5070 Ti, 1.5 on 16 threads and 16 on one core, with the same score.
BUILDING.md section 1 says how to install it.
"""
import glob
import os
import shutil
import sys
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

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


def load(path):
    return np.array(Image.open(path).convert('L'), dtype=np.float32)


def hits(path):
    """(path, hits), each hit (score, kind, x, y, width, height), best first."""
    g = load(path)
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
    return path.replace('\\', '/'), apart(found)


def torch_hits(g, torch, device):
    """hits() of the picture [g], made by PyTorch on [device]: the same sum, step for step."""
    g = torch.from_numpy(g).to(device)
    big = max(SIZES) * 2
    shape = (fast(g.shape[0] + big), fast(g.shape[1] + big))
    image = torch.fft.rfft2(g, shape)
    whole = g.double()
    sums = torch.zeros(g.shape[0] + 1, g.shape[1] + 1, dtype=torch.float64, device=device)
    squares = sums.clone()
    sums[1:, 1:] = whole.cumsum(0).cumsum(1)
    squares[1:, 1:] = (whole * whole).cumsum(0).cumsum(1)
    found = []
    for name, t in templates():
        h, w = t.shape
        if h > g.shape[0] or w > g.shape[1]:
            continue
        t0 = t - t.mean()
        norm = float(np.sqrt((t0 * t0).sum()))
        shifted = image * torch.fft.rfft2(torch.from_numpy(t0).to(device), shape).conj()
        corr = torch.fft.irfft2(shifted, shape)[:g.shape[0] - h + 1, :g.shape[1] - w + 1]

        def window(s):
            return s[h:, w:] - s[:-h, w:] - s[h:, :-w] + s[:-h, :-w]

        var = window(squares) - window(sums) ** 2 / (h * w)
        score = torch.where(var > h * w * 100, corr / (var.clamp(min=1).sqrt() * norm), 0)
        for y, x in (score >= CUT).nonzero().tolist():
            found.append((float(score[y, x]), name, x, y, w - 2 * PAD, h - 2 * PAD))
    return apart(found)


def apart(found):
    """The best of each group of hits on one box, best first."""
    kept = []
    for f in sorted(found, reverse=True):
        if all(abs(f[2] - k[2]) > 8 or abs(f[3] - k[3]) > 12 for k in kept):
            kept.append(f)
    return kept


def with_torch():
    """PyTorch and what it is to use, or (None, None) when it isn't installed or doesn't load."""
    try:
        import torch
    except (ImportError, OSError):
        return None, None
    if torch.cuda.is_available():
        return torch, 'cuda'
    torch.set_num_threads(max(1, (os.cpu_count() or 2) // 2))
    return torch, 'cpu'


def search(paths):
    """(path, hits) for each picture, and how the sums were made."""
    torch, device = with_torch()
    if torch is None:
        print('find_boxes: PyTorch is not there, so this is slow; BUILDING.md section 1 says how to install it', flush=True)
        with ProcessPoolExecutor(max_workers=max(1, (os.cpu_count() or 2) // 2)) as pool:
            yield from pool.map(hits, paths)
        return
    print('find_boxes: on ' + (torch.cuda.get_device_name(0) if device == 'cuda' else 'the processor'), flush=True)
    # The next pictures are opened while one is being searched. A few at a time: each is 18 MB once open.
    with ThreadPoolExecutor(max_workers=6) as pool:
        for i in range(0, len(paths), 24):
            some = paths[i:i + 24]
            for path, g in zip(some, pool.map(load, some)):
                yield path.replace('\\', '/'), torch_hits(g, torch, device)


def main(patterns):
    paths = [p for pattern in patterns for p in sorted(glob.glob(pattern, recursive=True))]
    if not paths:
        print('find_boxes: no pictures match', *patterns)
        return 1
    bad = 0
    for path, found in search(paths):
        if found:
            bad += 1
            print('%s: %d boxes, best %.2f, rows at %s' % (path, len(found), found[0][0], sorted({f[3] for f in found})[:8]))
    print('%d pictures searched: %s' % (len(paths), '%d hold boxes' % bad if bad else 'no boxes'))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:] or ['images/**/*.png']))
