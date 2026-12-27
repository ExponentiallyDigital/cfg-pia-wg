"""Tests for add_language.py, on a copy of the shared files (ID-1258)."""
import contextlib
import io
import json
import os
import shutil
import tempfile
import unittest
from unittest import mock

import add_language as a
import language_units as units_of

SHARED = ['lib/app_language.dart', 'lib/l10n/languages.json', 'lib/l10n/glossary.md', 'android/app/src/main/res/xml/locales_config.xml',
          'ios/Runner/Info.plist', 'ios/CfgPiaWgWidget/Info.plist', 'ios/Runner.xcodeproj/project.pbxproj', 'scripts/play-screenshots.py',
          'test/release/readme_screenshots_test.dart', 'test/unit/no_english_in_code_test.dart']


class AddLanguage(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root, self.folder = os.path.join(temp.name, 'project'), os.path.join(temp.name, 'batch')
        codes = list(json.loads(units_of.read('lib/l10n/languages.json')))
        guides = [f'{g}{"." + c if c != "en" else ""}.md' for g in ('README', 'QUICKSTART') for c in codes]
        for path in SHARED + guides:
            os.makedirs(os.path.dirname(os.path.join(self.root, path)), exist_ok=True)
            shutil.copy(os.path.join(units_of.ROOT, path), os.path.join(self.root, path))
        for g in ('README', 'QUICKSTART'):
            shutil.copy(os.path.join(self.root, f'{g}.md'), os.path.join(self.root, f'{g}.sv.md'))
        terms = [line.split(' | ')[0][2:] for line in units_of.read(SHARED[2]).split('\n') if line.startswith('| ') and line[2] not in '-E']
        info = {'name': 'Swedish', 'menu': 'Svenska', 'own': 'Svenska', 'googlePlay': ['sv-SE'], 'appStore': ['sv'], 'address': 'Swedish says "du".',
                'log': [f"rad {i} 'x'" for i in range(7)], 'terms': {t: f'ord {t}' for t in terms}}
        home = os.path.join(self.folder, 'sv')
        units_of.write(os.path.join(home, 'language.json'), json.dumps(info))
        units_of.write(os.path.join(home, 'labels.md'), 'tunnel = tunnel\n')
        units_of.write(os.path.join(self.folder, 'units.json'), json.dumps([[f'caption/{i}', 'x', None] for i in range(8)]))
        units_of.write(os.path.join(home, 'tr', '0001.txt'), units_of.dump((i + 1, '', f'bild\n{i}') for i in range(8)))
        there = mock.patch.object(units_of, 'ROOT', self.root)
        there.start()
        self.addCleanup(there.stop)

    def add(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return a.main(self.folder, 'sv')

    def test_the_new_language_is_in_every_shared_file_once_and_the_tools_read_it_back(self):
        others = len(json.loads(units_of.read('lib/l10n/languages.json')))
        self.assertEqual(self.add(), 0)
        self.assertEqual(json.loads(units_of.read('lib/l10n/languages.json'))['sv'], {'storeFolder': 'sv', 'googlePlay': ['sv-SE'], 'appStore': ['sv']})
        self.assertIn("'sv': 'Svenska', 'zh': ", units_of.read('lib/app_language.dart'))
        self.assertEqual(units_of.captions('sv'), [f'bild\n{i}' for i in range(8)])
        self.assertEqual(len(units_of.drawn_log('sv')), 7)
        xcode = units_of.read('ios/Runner.xcodeproj/project.pbxproj')
        self.assertEqual(xcode.count('sv.lproj/'), 2)
        numbers = a.re.findall(r'(?m)^\t\t(\w{24}) /\* \S+ \*/ = \{isa = PBXFileReference', xcode)
        self.assertEqual(len(numbers), len(set(numbers)))
        rows = [line.count('|') for line in units_of.read('lib/l10n/glossary.md').split('\n') if line.startswith('|')]
        self.assertEqual(len(set(rows)), 1)
        for guide in ('README', 'QUICKSTART'):
            for code in ('', '.de', '.sv', '.zh_Hant'):
                line = next(t for t in units_of.read(f'{guide}{code}.md').split('\n') if f'{guide}.ar.md) | ' in t)
                self.assertEqual((line.count(' | ') + 1, line.count('**')), (others + 1, 2), f'{guide}{code}')
                self.assertIn('**Svenska**' if code == '.sv' else f'[Svenska]({guide}.sv.md)', line)

    def test_a_second_time_or_a_missing_word_changes_nothing(self):
        self.add()
        before = units_of.read('lib/app_language.dart')
        with self.assertRaisesRegex(SystemExit, 'already has sv'):
            a.main(self.folder, 'sv')
        self.assertEqual(units_of.read('lib/app_language.dart'), before)

    def test_a_term_with_no_word_stops_it(self):
        path = os.path.join(self.folder, 'sv', 'language.json')
        with open(path, encoding='utf-8') as f:
            info = json.load(f)
        del info['terms']['widget']
        units_of.write(path, json.dumps(info))
        with self.assertRaisesRegex(SystemExit, r"no word: \['widget'\]"):
            a.main(self.folder, 'sv')
        self.assertNotIn('sv', json.loads(units_of.read('lib/l10n/languages.json')))


if __name__ == '__main__':
    unittest.main()
