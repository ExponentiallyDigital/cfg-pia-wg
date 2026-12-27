#!/usr/bin/env python3
"""The page a batch of languages is approved from, made for a phone (ID-1258).

  python scripts/approval_pack.py FOLDER OUT CODE...

FOLDER is language_units.py's: its English, and for each language CODE/tr (the words) and CODE/back (a blind reader's English,
the same numbers). OUT gets index.html and one data file for each language, to publish as a private page with `db` declared. What
else goes on it is in FOLDER/pack.json: {"title", "decisions": [[id, heading, text, button]], "notes": {CODE: [note, back]},
"olderNotes": [[CODE, name, note, back]] for the languages the app already has,
"names": {CODE: name}, "pictures": [[CODE or "", heading, [[file, caption]...]]]}. The files are copied beside it.

Every piece is on the page or counted there: those that read back in the same words are folded under their number, and a piece
with no reading back stops the page being made. The answers are kept in the page's collection `answers`, by the id of each.
"""
import json
import os
import re
import shutil
import sys

import language_units as units_of

# What a reader needs first: a warning, or an email about one.
SAFETY = re.compile(r'protect|exposed|kill switch|guard|real IP|no internet|offline|unprotected|outside|blocked|delet|password|expired?\b|leak', re.I)
GROUPS = (('warnings', 'Warnings and alert emails'), ('listings', 'Store listings and pictures'), ('guides', 'README and quick start'),
          ('app', 'Every other string in the app'))


def group(unit):
    kind = unit.name.split('/')[0]
    if kind in units_of.GUIDES:
        return 'guides'
    if kind not in ('app', 'android', 'ios'):
        return 'listings'
    return 'warnings' if unit.name.startswith('app/mail') or SAFETY.search(unit.text) else 'app'


def plain(text):
    """[text] as it reads aloud, so that marks and capitals alone don't make a difference."""
    text = re.sub(r'\]\([^)]*\)|<[^>]*>', ' ', text)
    return ' '.join(re.findall(r'\w+', text.lower()))


def pieces(units, tr, back):
    """Each piece for the page, by group: [number, English, translation, read back], those that differ first and apart."""
    if missing := [n for n in range(1, len(units) + 1) if n not in tr or not back.get(n, '').strip()]:
        raise SystemExit(f'STOP: {len(missing)} pieces are not translated or not read back, such as {missing[:5]}')
    out = {g: {'differ': [], 'same': []} for g, _ in GROUPS}
    for n, u in enumerate(units, 1):
        same = plain(u.text) == plain(back[n])
        out[group(u)]['same' if same else 'differ'].append([n, u.text, tr[n], back[n]])
    assert sum(len(v) for g in out.values() for v in g.values()) == len(units)
    return out


def main(folder, out, codes):
    units = units_of.frozen(folder)
    with open(os.path.join(folder, 'pack.json'), encoding='utf-8') as f:
        pack = json.load(f)
    os.makedirs(out, exist_ok=True)
    pictures = []
    for code, heading, files in pack.get('pictures', []):
        rows = []
        for path, caption in files:
            name = re.sub(r'[^\w.-]', '_', os.path.basename(path))
            shutil.copyfile(path, os.path.join(out, name))
            rows.append([name, caption])
        pictures.append([code, heading, rows])
    counts = {}
    for code in codes:
        data = pieces(units, *(units_of.load_folder(os.path.join(folder, code, d)) for d in ('tr', 'back')))
        counts[code] = {g: [len(v['differ']), len(v['same'])] for g, v in data.items()}
        units_of.write(os.path.join(out, f'{code}.json'), json.dumps(data, ensure_ascii=False, separators=(',', ':')))
    head = {'title': pack['title'], 'intro': pack.get('intro', ''), 'decisions': pack.get('decisions', []), 'notes': pack.get('notes', {}),
            'olderNotes': pack.get('olderNotes', []),
            'languages': [[c, pack['names'][c], counts[c]] for c in codes], 'groups': GROUPS, 'pictures': pictures, 'rtl': [c for c in codes if c == 'ar']}
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'approval_pack.html'), encoding='utf-8') as f:
        page = f.read()
    # `</` would end the script the data sits in.
    page = page.replace('__TITLE__', pack['title']).replace('__PACK__', json.dumps(head, ensure_ascii=False).replace('</', '<\\/'))
    units_of.write(os.path.join(out, 'index.html'), page)
    for code in codes:
        print(code, ', '.join(f'{g}: {d} differ, {s} the same' for g, (d, s) in counts[code].items()))
    print(f'{len(units)} pieces in each language, {len(pictures)} sets of pictures: {out}')
    return 0


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1], sys.argv[2], sys.argv[3:]))
