#!/usr/bin/env python3
"""Enters a new language in the files that every language shares (ID-1258), after language_units.py build has made its own.

  python scripts/add_language.py FOLDER CODE

FOLDER is language_units.py's. CODE/language.json says how the language is written and where it is sold:
  {"name": "Dutch", "menu": "Nederlands", "own": "Nederlands", "googlePlay": ["nl-NL"], "appStore": ["nl-NL"],
   "address": "Dutch addresses the user as \\"u\\".", "log": ["Verbonden met de router ...", ...], "terms": {"watchdog": "watchdog"}}
`menu` is its line in the app's list and `own` the word for it at the top of each guide. `log` is the seven lines APP LOG's
picture shows, as readme_screenshots_test.dart has them in English. `terms` adds to the word list in CODE/labels.md where the
glossary calls a term something else.

It changes: the app's list, languages.json, the glossary, Android's list, both Info.plist files, the Xcode project, the store
pictures' captions, the APP LOG picture's lines, the app's names no_english_in_code_test.dart allows, and the links at the top
of every guide. Every change is anchored on text that is there once, all of them are made or none, and each is read back.
"""
import json
import os
import re
import sys

import language_units as units_of

# The folder names Apple wants, where they are not the app's code.
APPLE = {'zh': 'zh-Hans', 'zh_Hant': 'zh-Hant'}


class Files:
    """The project's files as they will be: nothing is written until every change has been made."""

    def __init__(self):
        self.texts = {}

    def text(self, path):
        if path not in self.texts:
            self.texts[path] = units_of.read(path)
        return self.texts[path]

    def change(self, path, pattern, new, flags=re.M):
        """Puts [new] where [pattern] is. It has to be there once."""
        found = re.findall(pattern, self.text(path), flags)
        if len(found) != 1:
            raise SystemExit(f'STOP: {path} has {len(found)} of {pattern}, and nothing was changed')
        self.texts[path] = re.sub(pattern, new if callable(new) else lambda _: new, self.text(path), count=1, flags=flags)

    def save(self):
        for path, text in self.texts.items():
            units_of.write(os.path.join(units_of.ROOT, path), text)
            if units_of.read(path) != text:
                raise SystemExit(f'STOP: {path} did not read back as written')


def ordered(entries, code):
    """The code [code] goes before, in the order the lists keep, or None for the end."""
    return next((c for c in entries if c > code), None)


def quoted(text):
    """[text] as a Dart or Python string."""
    return "'" + text.replace('\\', '\\\\').replace("'", "\\'").replace('\n', '\\n') + "'"


def app_lists(files, code, info):
    path = 'lib/app_language.dart'
    codes = re.findall(r"'(\w+)': '", re.search(r'kAppLanguages = \{.*', files.text(path))[0])
    if code in codes:
        raise SystemExit(f'STOP: the app already has {code}')
    after = ordered(codes, code)
    files.change(path, rf"(kAppLanguages = \{{.*?)('{after}': ')", lambda m: f"{m[1]}'{code}': {quoted(info['menu'])}, {m[2]}")
    files.change('lib/l10n/languages.json', rf'^  "{after}": ', f'  "{code}": ' + json.dumps(
        {'storeFolder': code, 'googlePlay': info['googlePlay'], 'appStore': info['appStore']}, ensure_ascii=False) + f',\n  "{after}": ')
    apple = APPLE.get(after, after)
    files.change('android/app/src/main/res/xml/locales_config.xml', rf'^    <locale android:name="{apple}" />',
                 f'    <locale android:name="{code}" />\n    <locale android:name="{apple}" />')
    for plist in ('ios/Runner/Info.plist', 'ios/CfgPiaWgWidget/Info.plist'):
        files.change(plist, rf'^\t\t<string>{apple}</string>', f'\t\t<string>{code}</string>\n\t\t<string>{apple}</string>')
    files.change('test/unit/no_english_in_code_test.dart', r"^  'lib/app_language\.dart': \{'English', ", lambda m: f"{m[0]}{quoted(info['menu'])}, ")


def xcode(files, code):
    """The two string files' entries: a number of their own, and a place in the two groups and the list of regions."""
    path = 'ios/Runner.xcodeproj/project.pbxproj'
    used = {int(n, 16) for n in re.findall(r'D1A0000100000000000000([0-9A-F]{2})', files.text(path))}
    for name, near, group in (('Localizable', 0xE1, 'E1'), ('InfoPlist', 0xD1, 'D1')):
        free = next(n for n in [*range(near, near + 15), *range(0x20, 0x100)] if n not in used)
        used.add(free)
        number = f'D1A0000100000000000000{free:02X}'
        files.change(path, rf'(\tD1A0000100000000000000{group} /\* {name}\.strings \*/ = \{{\n\t\t\tisa = PBXVariantGroup;\n\t\t\tchildren = \(\n)',
                     lambda m, number=number: f'{m[1]}\t\t\t\t{number} /* {code} */,\n')
        files.change(path, r'^/\* Begin PBXFileReference section \*/\n', lambda m, number=number, name=name: (
            f'{m[0]}\t\t{number} /* {code} */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = {code}; '
            f'path = {code}.lproj/{name}.strings; sourceTree = "<group>"; }};\n'))
    files.change(path, r'^\t\t\tknownRegions = \(\n\t\t\t\ten,\n', lambda m: f'{m[0]}\t\t\t\t{code},\n')


def pictures(files, code, info, tr):
    captions = [tr[n] for n in sorted((n for n in tr if n.startswith('caption/')), key=lambda n: int(n.split('/')[1]))]
    path = 'scripts/play-screenshots.py'
    if f"'{code}': [" in files.text(path):
        raise SystemExit(f'STOP: {path} already has {code}')
    files.change(path, r"(?s)^(CAPTIONS = \{.*?)^\]\}", lambda m: m[1] + f"], '{code}': [\n" + ''.join(f'    {quoted(c)},\n' for c in captions) + ']}')
    files.change('test/release/readme_screenshots_test.dart', r"(?s)^(const _appLog = <String, List<String>>\{\n.*?)^\};", lambda m: (
        m[1] + f"  '{code}': [\n" + ''.join(f'    {quoted(line)},\n' for line in info['log']) + '  ],\n};'))


def glossary(files, code, info, labels):
    path = 'lib/l10n/glossary.md'
    words = dict(re.findall(r'^(.+?) = (.+)$', labels, re.M))
    # The glossary's own ways of saying it.
    words.update({'pinned or assigned device': words.get('pinned device, assigned device'), 'unlock (purchase)': words.get('unlock (the purchase)'),
                  'web interface': words.get("the router's web interface"), 'server (PIA region)': words.get('server'), **info.get('terms', {})})
    out, missing = [], []
    for line in files.text(path).split('\n'):
        cells = line.split(' | ')
        if line.startswith('| English |'):
            line = line.replace(' | Note |', f' | {info["name"]} ({code}) | Note |')
        elif line.startswith('| ---'):
            line = line + ' --- |'
        elif line.startswith('| ') and len(cells) > 3:
            term = cells[0][2:]
            if not words.get(term):
                missing.append(term)
            at = line.rindex(' | ', 0, len(line) - 1)
            line = f'{line[:at]} | {words.get(term)}{line[at:]}'
        out.append(line)
    if missing:
        raise SystemExit(f'STOP: the glossary has terms with no word: {missing}. Give them in language.json, "terms"')
    files.texts[path] = '\n'.join(out)
    files.change(path, r'^(One row for each term .*)$', lambda m: f'{m[1]} {info["address"]}')


def links(files, code, info):
    """The line of languages at the top of every guide, each in its own word, in the order the lists keep."""
    for guide in ('README', 'QUICKSTART'):
        codes = ['', *json.loads(files.text('lib/l10n/languages.json'))]
        for other in [c for c in codes if c != 'en']:
            path = f'{guide}.{other}.md' if other else f'{guide}.md'
            line = re.compile(rf'^.*\]\({guide}\.(?:ar|de)\.md\).* \| .*$', re.M)
            found = line.findall(files.text(path))
            if len(found) != 1:
                raise SystemExit(f'STOP: {path} has {len(found)} lines of languages, and nothing was changed')
            if other == code:
                # The English guide's line, which has the new language by now, with this one the plain word instead.
                english = line.findall(files.text(f'{guide}.md'))[0]
                files.change(path, line.pattern, english.replace('**English**', f'[English]({guide}.md)').replace(f'[{info["own"]}]({path})', f'**{info["own"]}**'))
                continue
            parts = found[0].split(' | ')
            # Its own language has no link, and is bold.
            parts = [p if p.startswith(('[', '**')) else f'**{p}**' for p in parts]
            later = [c for c in codes if c > code and c != 'en']
            at = next((i for i, p in enumerate(parts) for c in later if f'{guide}.{c}.md' in p or (other == c and p.startswith('**'))), len(parts))
            files.change(path, line.pattern, ' | '.join(parts[:at] + [f'[{info["own"]}]({guide}.{code}.md)'] + parts[at:]))


def main(folder, code):
    home = os.path.join(folder, code)
    with open(os.path.join(home, 'language.json'), encoding='utf-8') as f:
        info = json.load(f)
    with open(os.path.join(home, 'labels.md'), encoding='utf-8') as f:
        labels = f.read()
    with open(os.path.join(folder, 'units.json'), encoding='utf-8') as f:
        names = [u[0] for u in json.load(f)]
    tr = {names[n - 1]: t for n, t in units_of.load_folder(os.path.join(home, 'tr')).items()}
    files = Files()
    app_lists(files, code, info)
    xcode(files, code)
    pictures(files, code, info, tr)
    glossary(files, code, info, labels)
    links(files, code, info)
    files.save()
    print('\n'.join(files.texts))
    print(f'{code}: {len(files.texts)} files changed and read back')
    return 0


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(*sys.argv[1:]))
