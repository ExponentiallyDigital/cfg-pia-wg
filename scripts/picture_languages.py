#!/usr/bin/env python3
"""Reads every picture in a language's folder with Tesseract, and fails on one that is in another language (ID-1239).

Usage:  python scripts/picture_languages.py [CODE...]     every language in lib/l10n/languages.json, or the ones named
        python scripts/picture_languages.py PICTURE...    those pictures; the English ones among them are left out

Run last by scripts/redraw-pictures.py. On Windows it runs itself in WSL, where Tesseract is. It says which language a
picture is in, from the app's own words; it can't judge how a picture looks, or find one wrong word.
"""
import glob
import json
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Each language's model in Tesseract. A new language adds its line, and `sudo apt install tesseract-ocr-<model>` in WSL.
MODELS = {'ar': 'ara', 'de': 'deu', 'en': 'eng', 'es': 'spa', 'fr': 'fra', 'it': 'ita', 'ja': 'jpn', 'nl': 'nld', 'pt': 'por',
          'ru': 'rus', 'zh': 'chi_sim', 'zh_Hant': 'chi_tra'}
# Fewer of a language's own words than this say nothing. The least any picture had on 2026-12-27 was 2, but for those below.
ENOUGH = 2
# Mostly log lines, which are English in every language: English may win there, and one word of the language is enough.
LOGS = re.compile(r'/(03\.02|05\.01|05\.02)-|/screenshots/.*07\.png$')
# No words of any language: PIA's region names, and the menu's icon alone.
WORDLESS = re.compile(r'/(02\.01|99\.01)-')

# In every picture whatever its language, and also a word of one: the maker's name (Portuguese) and a device's (Italian).
NAMES = {'digital', 'tablet'}

EAST_ASIAN = r'\u3040-\u30ff\u3400-\u9fff'


def features(text):
    """What [text] is told apart by: its words of four letters or more, and each pair of East Asian characters."""
    words = {w.lower() for w in re.findall(rf'[^\W\d_{EAST_ASIAN}]{{4,}}', text)}
    # Tesseract puts spaces between the characters.
    runs = re.findall(rf'[{EAST_ASIAN}]+', re.sub(rf'(?<=[{EAST_ASIAN}])\s+(?=[{EAST_ASIAN}])', '', text))
    return (words - NAMES) | {run[i:i + 2] for run in runs for i in range(len(run) - 1)}


def own_words(texts):
    """For each language of [texts] (code to all its text), its features that aren't English; for English, those no other has.

    A word two languages share counts for both, so the words that differ decide. When only the words of one language alone
    counted, a Spanish log with one such word was read as Portuguese for one that was misread (2026-12-28).
    """
    all_of = {code: features(text) for code, text in texts.items()}
    others = set().union(*(f for c, f in all_of.items() if c != 'en'))
    return {code: mine - (others if code == 'en' else all_of.get('en', set())) for code, mine in all_of.items()}


def verdict(path, text, code, own):
    """None when [text], read from the picture at [path] in [code]'s folder, is in that language; otherwise what is wrong."""
    if WORDLESS.search(path):
        return None
    log = LOGS.search(path)
    seen = features(text)
    scores = {c: len(seen & words) for c, words in own.items() if not (log and c == 'en')}
    best = max(scores, key=lambda c: (scores[c], c == code))
    if best != code:
        return f'reads as {best} ({scores[best]} words, {scores[code]} of {code})'
    if scores[code] < (1 if log else ENOUGH):
        return f'too few words of {code} ({scores[code]})'
    return None


def app_texts():
    """Each language's own text: the app's strings and its store listing."""
    texts = {}
    for path in glob.glob(os.path.join(ROOT, 'lib', 'l10n', 'app_*.arb')):
        code = os.path.basename(path)[4:-4]
        with open(path, encoding='utf-8') as f:
            texts[code] = ' '.join(v for k, v in json.load(f).items() if isinstance(v, str) and not k.startswith('@'))
    return texts


def pictures(folder):
    found = []
    for pattern in ('images/{}/*.png', 'play-store/{}/screenshots/**/*.png', 'app-store/{}/screenshots/**/*.png'):
        found += glob.glob(os.path.join(ROOT, pattern.format(folder)), recursive=True)
    return sorted(os.path.relpath(p, ROOT).replace('\\', '/') for p in found)


def read(path, code):
    # English beside the language's own, since a picture left in English is the likeliest mistake.
    models = MODELS[code] + ('' if code == 'en' else '+eng')
    return subprocess.run(['tesseract', os.path.join(ROOT, path), '-', '-l', models, '--psm', '11'], capture_output=True, encoding='utf-8',
                          check=True, env={**os.environ, 'OMP_THREAD_LIMIT': '1'}).stdout


def main(codes):
    if sys.platform == 'win32':
        here = subprocess.run(['wsl.exe', '-e', 'wslpath', '-u', os.path.abspath(__file__).replace('\\', '/')], capture_output=True, encoding='utf-8',
                              check=True).stdout.strip()
        return subprocess.run(['wsl.exe', '-e', 'python3', here, *codes]).returncode
    with open(os.path.join(ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
        folders = {code: entry['storeFolder'] for code, entry in json.load(f).items() if entry['storeFolder']}
    named = {c for c in codes if '/' in c}
    codes = [c for c in codes if c not in named] or list(folders)
    if unknown := [c for c in codes if c not in folders]:
        print(f'STOP: not a language with pictures: {", ".join(unknown)}')
        return 2
    installed = subprocess.run(['tesseract', '--list-langs'], capture_output=True, encoding='utf-8', check=True).stdout.split()
    if missing := [MODELS[c] for c in codes if MODELS[c] not in installed]:
        print('STOP: in WSL, run: sudo apt install ' + ' '.join('tesseract-ocr-' + m.replace('_', '-') for m in missing))
        return 2
    own = own_words(app_texts())
    jobs = [(path, code) for code in codes for path in pictures(folders[code]) if not named or path in named]
    codes = [c for c in codes if not named or any(j[1] == c for j in jobs)]
    with ThreadPoolExecutor(max(2, (os.cpu_count() or 4) // 2)) as pool:
        said = list(pool.map(lambda j: verdict(j[0], read(*j), j[1], own), jobs))
    wrong = [f'{path}: {v}' for (path, _), v in zip(jobs, said) if v]
    empty = [c for c in codes if not any(j[1] == c for j in jobs)]
    print('\n'.join(wrong + [f'{c}: no pictures were found' for c in empty])
          or f'{len(jobs)} pictures read, each in the language of its folder: {", ".join(codes)}')
    return 1 if wrong or empty else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
