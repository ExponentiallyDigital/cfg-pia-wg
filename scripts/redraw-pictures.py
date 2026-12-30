#!/usr/bin/env python3
"""Redraws pictures of the app and its emails, the README's and both stores', at the build pubspec.yaml names (ID-949, ID-1350).

Usage:  python scripts/redraw-pictures.py 05.01 06.0       the pictures with those numbers, or the start of their names
        python scripts/redraw-pictures.py --all            the whole set: for a new language, or a change to every screen

Name each picture whose screen changed. It is drawn in every language, with what is made from it: the store pictures, the
tablet's one of the same screen, and the crop. `alert-email` is the emails and `home-screen-widgets` the widget. Every other
picture stays as it is, with the build it was drawn at in its header (Andrew, 2026-12-30).

Stops at the first step that fails, and when a picture asked for was not drawn or another one changed. The last steps read
them back as text (ID-954), on Windows only. How they look is still for a person to judge. Needs Flutter, Chrome and Pillow.
"""
import glob
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import time

import patient_save

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILDS = os.path.join(ROOT, 'test', 'release', 'picture_builds.json')
README_TEST = 'test/release/readme_screenshots_test.dart'
WIDGET = 'home-screen-widgets.png'
# The store sets: the folder under a language's screenshots/, and how a picture in it is named by its number.
STORE_SETS = {'play-store': {'phone': 'phone-{:02d}', 'tablet-7': 'T7-{:02d}', 'tablet-10': 'T10-{:02d}'},
              'app-store': {'iphone': '{:02d}', 'ipad': '{:02d}'}}


def script(name):
    """scripts/<name>.py, whose name has a hyphen, as a module."""
    spec = importlib.util.spec_from_file_location(name.replace('-', '_'), os.path.join(ROOT, 'scripts', name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def picked(names, drawn):
    """The pictures of [drawn] that [names] mean. 06.0 is 06.0-app-log.png and not 06.01-settings.png."""
    found = set()
    for name in names:
        some = {d for d in drawn if d in (name, name + '.png') or d.startswith(name + '-')}
        if not some:
            sys.exit(f'STOP: no picture is called {name}. There are: {", ".join(sorted(drawn))}')
        found |= some
    # One run draws all the emails.
    return found | ({d for d in drawn if d.startswith('alert-email-')} if any(f.startswith('alert-email-') for f in found) else set())


def store_numbers(pictures, shots):
    """The places, from 1, of the store pictures made from [pictures]."""
    return [n for n, shot in enumerate(shots, 1) if shot[0] in pictures]


def test_names(pictures, numbers):
    """The pattern for the tests of README_TEST that draw [pictures] and the tablet's screens [numbers]. It always holds a space,
    so that Python puts it in quotes: flutter is a .bat file on Windows, whose shell would take a bare | for its own."""
    return '|'.join([p.replace('.', '\\.') for p in sorted(pictures)] + [f'tablet {n:02d}' for n in numbers] + ['no test has this name'])


def places(pictures, numbers, languages, crops):
    """(what the picture tests record, all that is written) for [pictures] and the store's [numbers]. [languages] starts with ''."""
    recorded, written = set(), set()
    for language in languages:
        folder = '/'.join(p for p in ('images', language) if p)
        recorded |= {f'{folder}/{p}' for p in pictures if p != WIDGET}
        written |= {f'{folder}/{p}' for p in pictures if p != WIDGET or language}  # the English widget is a photograph
        if crops:
            written.add(f'{folder}/99.01-hamburger-off-main.png')
        for store, sets in STORE_SETS.items():
            shown = '/'.join(p for p in (store, language, 'screenshots') if p)
            written |= {f'{shown}/{kind}/{name.format(n)}.png' for kind, name in sets.items() for n in numbers}
            if store == 'play-store':
                recorded |= {f'{shown}/tablet-source/{n:02d}.png' for n in numbers}
    return recorded, written | recorded


def every_picture():
    """Each picture under images/ and the stores' folders, and a digest of what is in it."""
    found = {}
    for folder in ('images', 'play-store', 'app-store'):
        for path in glob.glob(os.path.join(ROOT, folder, '**', '*.png'), recursive=True):
            with open(path, 'rb') as f:
                found[os.path.relpath(path, ROOT).replace('\\', '/')] = hashlib.sha256(f.read()).hexdigest()
    return found


def label():
    """`v0.8.248 build 618`, as test/release/picture_build.dart writes it."""
    with open(os.path.join(ROOT, 'pubspec.yaml'), encoding='utf-8') as f:
        return 'v{} build {}'.format(*re.search(r'^version:\s*([\d.]+)\+(\d+)', f.read(), re.M).groups())


def read_builds():
    if not os.path.exists(BUILDS):
        return {}
    with open(BUILDS, encoding='utf-8') as f:
        return json.load(f)


def run(steps):
    for step in steps:
        print('==', ' '.join(step[1:]), flush=True)
        # UTF-8 output, since the steps print captions and Windows' own encoding has no Chinese (ID-1124).
        if subprocess.run(step, cwd=ROOT, env={**os.environ, 'PYTHONUTF8': '1'}).returncode:
            sys.exit('FAILED: the pictures are part drawn; fix it and run this again')


def draw(flutter, languages, tests=()):
    """The steps that draw the app's screens in each of [languages], or only those of [tests], a pattern for their names."""
    return [[flutter, 'test', README_TEST, '--update-goldens', '--dart-define=README_SHOT=true', *(['--name', tests] if tests else []),
             *([f'--dart-define=STORE_LANGUAGE={code}'] if code else [])] for code in languages]


def make_emails(flutter):
    return [[flutter, 'test', 'test/release/email_pictures_test.dart', '--dart-define=README_SHOT=true'], [sys.executable, 'scripts/email-pictures.py']]


def everything(flutter, languages):
    if os.path.exists(BUILDS):
        os.remove(BUILDS)  # so a picture that is no longer drawn is not still listed
    crops = [[sys.executable, 'scripts/readme-crops.py', *([code] if code else [])] for code in languages]
    run([step for pair in zip(draw(flutter, languages), crops, strict=True) for step in pair])
    run([[sys.executable, 'scripts/play-screenshots.py'], [sys.executable, 'scripts/app-store-screenshots.py'], *make_emails(flutter),
         [sys.executable, 'scripts/widget-pictures.py']])
    read_back(['images/**/*.png'], [], [])
    print('Every picture is redrawn. Now look at them.')


def read_back(drawings, pictures, translated):
    """Reads the pictures back as text; with no [pictures] named, all of them."""
    if sys.platform != 'win32':
        print('NOT CHECKED: reading the pictures back needs Windows; run scripts/check_pictures.py there')
        return
    run([[sys.executable, 'scripts/find_boxes.py', *drawings], [sys.executable, 'scripts/check_pictures.py', *pictures],
         [sys.executable, 'scripts/picture_languages.py', *translated]])


def only(names, flutter, languages):
    builds = read_builds()
    drawn = {os.path.basename(p) for p in builds if os.path.dirname(p) == 'images'} | {WIDGET}
    pictures = picked(names, drawn)
    screens = {p for p in pictures if p != WIDGET and not p.startswith('alert-email-')}
    numbers = store_numbers(screens, script('play-screenshots').SHOTS)
    cropper = script('readme-crops')
    crops = bool(screens & {*cropper.CROPS, *cropper.TO_BOTTOM, *cropper.RECTS, '00.0-main-menu.png'})
    recorded, written = places(pictures, numbers, languages, crops)
    print(f'Drawing {", ".join(sorted(pictures))}: {len(written)} pictures in {len(languages)} languages')
    # Taken out first: one that is then not drawn is missing, which the check below and picture_builds_test.dart both see.
    with patient_save.opened(BUILDS, 'w', encoding='utf-8', newline='\n') as f:
        f.write(json.dumps({p: b for p, b in builds.items() if p not in recorded}, indent=2) + '\n')
    before, start = every_picture(), time.time()

    if screens:
        run(draw(flutter, languages, test_names(screens, numbers)))
    if crops:
        run([[sys.executable, 'scripts/readme-crops.py', *([code] if code else [])] for code in languages])
    if numbers:
        run([[sys.executable, f'scripts/{s}-screenshots.py', *map(str, numbers)] for s in ('play', 'app-store')])
    if any(p.startswith('alert-email-') for p in pictures):
        run(make_emails(flutter))
    if WIDGET in pictures:
        run([[sys.executable, 'scripts/widget-pictures.py']])

    after, now = every_picture(), read_builds()
    wrong = [f'{p}: not drawn' for p in sorted(recorded) if now.get(p) != label()]
    # Two seconds, for a clock that is read more coarsely than a file's time.
    wrong += [f'{p}: not written' for p in sorted(written) if p not in after or os.path.getmtime(os.path.join(ROOT, p)) < start - 2]
    wrong += [f'{p}: changed, and was not asked for' for p in sorted(after.keys() | before.keys())
              if before.get(p) != after.get(p) and p not in written]
    if wrong:
        sys.exit('FAILED:\n' + '\n'.join(wrong))
    here = sorted(written)
    read_back([p for p in here if p.startswith('images/')], here, here)
    print(f'{len(here)} pictures are redrawn and no other changed. Now look at them.')


def main(names):
    if not names or any(n.startswith('-') and n != '--all' for n in names):  # it once drew over the pictures when asked for --help
        sys.exit(__doc__)
    flutter = shutil.which('flutter')
    if not flutter:
        sys.exit('flutter is not on the PATH')
    with open(os.path.join(ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
        # Every screen again in each other language, for its README and its store listings (ID-1080, ID-1119).
        languages = ['', *(code for code, l in json.load(f).items() if l['storeFolder'])]
    if '--all' in names:
        everything(flutter, languages)
    else:
        only(names, flutter, languages)


if __name__ == '__main__':
    main(sys.argv[1:])
