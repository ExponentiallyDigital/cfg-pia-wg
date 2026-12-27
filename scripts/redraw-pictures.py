#!/usr/bin/env python3
"""Redraws every picture of the app and its emails, the README's and both stores', at the build pubspec.yaml names (ID-949).

Usage:  python scripts/redraw-pictures.py

Always the whole set: each picture shows the build in its header, so one redrawn alone disagrees with the rest. Stops at
the first step that fails. The last step reads them back as text (ID-954), on Windows only. How they look is still for a
person to judge. Needs Flutter, Chrome and Pillow.
"""
import json
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILDS = os.path.join(ROOT, 'test', 'release', 'picture_builds.json')


def main():
    if len(sys.argv) > 1:  # it once drew over the pictures when asked for --help
        sys.exit(__doc__)
    flutter = shutil.which('flutter')
    if not flutter:
        sys.exit('flutter is not on the PATH')
    if os.path.exists(BUILDS):
        os.remove(BUILDS)  # so a picture that is no longer drawn is not still listed
    with open(os.path.join(ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
        others = [code for code, l in json.load(f).items() if l['storeFolder']]
    steps = [
        [flutter, 'test', 'test/release/readme_screenshots_test.dart', '--update-goldens', '--dart-define=README_SHOT=true'],
        [sys.executable, 'scripts/readme-crops.py'],
        # Every screen again in each other language, for its README and its store listings (ID-1080, ID-1119).
        *(step for code in others for step in (
            [flutter, 'test', 'test/release/readme_screenshots_test.dart', '--update-goldens', '--dart-define=README_SHOT=true',
             f'--dart-define=STORE_LANGUAGE={code}'],
            [sys.executable, 'scripts/readme-crops.py', code])),
        [sys.executable, 'scripts/play-screenshots.py'],
        [sys.executable, 'scripts/app-store-screenshots.py'],
        [flutter, 'test', 'test/release/email_pictures_test.dart', '--dart-define=README_SHOT=true'],
        [sys.executable, 'scripts/email-pictures.py'],
        [sys.executable, 'scripts/widget-pictures.py'],
    ]
    if sys.platform == 'win32':
        steps.append([sys.executable, 'scripts/find_boxes.py', 'images/**/*.png'])
        steps.append([sys.executable, 'scripts/check_pictures.py'])
        steps.append([sys.executable, 'scripts/picture_languages.py'])
    else:
        print('NOT CHECKED: reading the pictures back needs Windows; run scripts/check_pictures.py there')
    for step in steps:
        print('==', ' '.join(step[1:]), flush=True)
        # UTF-8 output, since the steps print captions and Windows' own encoding has no Chinese (ID-1124).
        if subprocess.run(step, cwd=ROOT, env={**os.environ, 'PYTHONUTF8': '1'}).returncode:
            sys.exit('FAILED: the pictures are part drawn; fix it and run this again')
    print('Every picture is redrawn. Now look at them.')


if __name__ == '__main__':
    main()
