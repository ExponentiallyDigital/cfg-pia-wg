#!/usr/bin/env python3
"""Reads the README and store pictures back as text, and fails on a wrong build or a server in the wrong country (ID-954).

Usage:  python scripts/check_pictures.py   (run last by scripts/redraw-pictures.py; Windows only)

Andrew, 2026-12-19: pictures handed over unread showed pia-uk connecting to servers named for Auckland, and logs naming
build 564. The text recognition misreads a letter here and there (`v0.8.248` comes out as `vo.8.248`), so it compares
only the numbers. It can't judge how a picture looks.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Pictures of the app with no header in them, so no version to find.
NO_HEADER = {
    'images/02.01-region-selection.png', 'images/02.02-pia-creds.png', 'images/02.03-slot-created.png',
    'images/02.04-ping-targets.png', 'images/03.03-watchdog-editing.png', 'images/06.02-reboot-countdown.png',
}
# ABOUT offering to update a script from the build before.
SHOWS_BUILD_BEFORE = {'images/07.02-about-update-watchdog.png'}
# The city a server is named for, and the region it belongs to.
CITY_REGION = {'london': 'pia-uk', 'auckland': 'pia-nz', 'melbourne': 'pia-aus_melbourne', 'perth': 'pia-aus_perth',
               'singapore': 'pia-sg', 'milano': 'pia-italy', 'mumbai': 'pia-in'}

# A dot is at times read as a hyphen (`vo-8.256`, ID-977); only the numbers are compared.
PATCH = re.compile(r'v?[o0]\s*[.\-]\s*8\s*[.\-]\s*(\d{3})', re.I)
# Not the address the reader puts after a "build" that ends its line: "build 192.0.2.52".
BUILD = re.compile(r'build\s*(\d{3})(?!\.\d)', re.I)
SERVER = re.compile(r'\b(' + '|'.join(CITY_REGION) + r')\d{3}\b', re.I)


def english(path):
    """[path] without a language folder: images/fr/x.png is the French copy of images/x.png (ID-1119)."""
    return re.sub(r'^images/[a-z]{2}(_[A-Z][a-z]{3})?/', 'images/', path)


def is_app(path):
    """Whether [path] is a picture of the app, rather than of the router's own pages or an email."""
    return re.match(r'images/\d\d\.\d+-', english(path)) is not None or path.startswith(('play-store/', 'app-store/'))


def problems(path, text, patch, build):
    """What is wrong with the picture at [path], which says [text], for a release whose patch and build are these."""
    found = []
    allowed = {(patch, build)} | ({(patch - 1, build - 1)} if english(path) in SHOWS_BUILD_BEFORE else set())
    patches = {int(n) for n in PATCH.findall(text)}
    builds = {int(n) for n in BUILD.findall(text)}
    if wrong := patches - {p for p, _ in allowed}:
        found.append(f'{path}: shows version 0.8.{min(wrong)}, not 0.8.{patch}')
    if wrong := builds - {b for _, b in allowed}:
        found.append(f'{path}: shows build {min(wrong)}, not {build}')
    if is_app(path) and english(path) not in NO_HEADER and patch not in patches:
        found.append(f'{path}: its header shows no version')
    if 'alert-email-' in path and build not in builds:
        found.append(f'{path}: names no build')
    squeezed = re.sub(r'\s+', '', text).lower()
    for city in sorted({c.lower() for c in SERVER.findall(text)}):
        if CITY_REGION[city] not in squeezed:
            found.append(f'{path}: a server named for {city.capitalize()}, and no {CITY_REGION[city]}')
    return found


def read_pictures(*more):
    """(path, text) for each picture, by scripts/read-pictures.ps1 with [more] of its own arguments, on half the processor."""
    parts = max(1, (os.cpu_count() or 2) // 2)

    def read(part):
        return subprocess.run(['powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', os.path.join(ROOT, 'scripts', 'read-pictures.ps1'),
                               '-Part', str(part), '-Parts', str(parts), *more], capture_output=True, encoding='utf-8', check=True).stdout

    with ThreadPoolExecutor(max_workers=parts) as pool:
        lines = [line for out in pool.map(read, range(parts)) for line in out.splitlines() if line.startswith('{')]
    return sorted((r['path'], r['text']) for r in map(json.loads, lines))


def read_larger(paths):
    """Those pictures again, at three times their size."""
    with tempfile.TemporaryDirectory() as folder:
        listed = os.path.join(folder, 'pictures.txt')
        with open(listed, 'w', encoding='utf-8') as f:
            f.write('\n'.join(paths))
        return read_pictures('-List', listed, '-Scale', '3')


def what_is_wrong(read, again, patch, build):
    """The problems of the pictures [read]. One that seems wrong is read [again], larger, before it is called so: on 2026-12-29
    a right one was, as its small "build 636" had not been made out (ID-1335)."""
    doubted = [path for path, text in read if problems(path, text, patch, build)]
    return [p for path, text in (again(doubted) if doubted else []) for p in problems(path, text, patch, build)]


def main():
    with open(os.path.join(ROOT, 'pubspec.yaml'), encoding='utf-8') as f:
        patch, build = map(int, re.search(r'^version:\s*\d+\.\d+\.(\d+)\+(\d+)', f.read(), re.M).groups())
    read = read_pictures()
    if len(read) < 80:
        sys.exit(f'only {len(read)} pictures were read')
    wrong = what_is_wrong(read, read_larger, patch, build)
    print('\n'.join(wrong) or f'{len(read)} pictures read: every version is 0.8.{patch} build {build}, and every server is in its own region')
    sys.exit(1 if wrong else 0)


if __name__ == '__main__':
    main()
