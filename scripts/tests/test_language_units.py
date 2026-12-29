"""Tests for scripts/language_units.py and scripts/approval_pack.py (ID-1258), on a language the app has and on planted faults."""
import contextlib
import io
import json
import os
import tempfile
import unittest

import approval_pack as pack
import language_units as l

EN = l.english_units()
DE = l.app_units('de')


def unit(text, name='app/x', limit=None):
    return l.Unit(name, text, limit)


class TheEnglish(unittest.TestCase):
    def test_every_string_and_every_line_of_the_guides_is_a_piece(self):
        names = [u.name for u in EN]
        self.assertEqual(len(names), len(set(names)))
        self.assertEqual(sum(n.startswith('app/') for n in names), len(l.strings('en')))
        for kind in ('README.md/', 'QUICKSTART.md/', 'play-store/', 'app-store/', 'caption/', 'apple/', 'ios/', 'android/'):
            self.assertTrue(any(n.startswith(kind) for n in names), kind)

    def test_a_guide_built_from_its_own_pieces_is_the_guide_but_for_links_and_anchors(self):
        for guide in l.GUIDES:
            built = l.build_guide(guide, 'xx', [u.text for u in EN if u.name.startswith(guide + '/')], set())
            lines = built.replace('.xx.md', '.md').split('\n')
            want = l.read(guide).split('\n')
            left = iter(lines)
            # What is over is an anchor and the blank line under it.
            self.assertTrue(all(any(line == w for line in left) for w in want), guide)
            extra = len(lines) - len(want)
            self.assertEqual(extra, 2 * (built.count('<a id=') - l.read(guide).count('<a id=')))

    def test_a_diagrams_words_are_pieces_and_go_back_into_their_places(self):
        line = '  P["YOUR DEVICES"] -- "assigned" --> W5["wgc5: Melbourne"]'
        parts = l.diagram_line(line)
        self.assertEqual([p[1] for p in parts], ['YOUR DEVICES', 'assigned'])
        self.assertEqual(''.join(b + m + a for b, m, a in parts).replace(l.SAME_LINE, ''), line)
        for whole in ('%%{init: {"htmlLabels": false}}%%', '  W1["wgc1: Sydney"]', '  classDef step fill:#1A1D2E', ''):
            self.assertEqual(l.diagram_line(whole), [(whole, '', '')])
        quick = [u.text for u in EN if u.name.startswith('QUICKSTART.md/')]
        self.assertIn('YOUR DEVICES', quick)
        built = l.build_guide('QUICKSTART.md', 'xx', [t.replace('YOUR DEVICES', 'IHRE').replace('assigned', 'zu') if len(t) < 13 else t for t in quick], set())
        self.assertIn('  P["IHRE"] -- "zu" --> W5["wgc5: Melbourne"]\n', built)
        self.assertNotIn(l.SAME_LINE, built)
        with self.assertRaisesRegex(AssertionError, 'a quote mark inside a label'):
            l.build_guide('QUICKSTART.md', 'xx', [t.replace('TABLET', 'TAB"LET') for t in quick], set())

    def test_a_heading_keeps_the_address_its_links_use(self):
        self.assertEqual(l.slug('4. Prerequisites \\& requirements'), '4-prerequisites--requirements')
        readme = l.read('README.md')
        slugs = {l.slug(m) for m in l.re.findall(r'(?m)^#+ (.*)$', readme)} | set(l.re.findall(r'<a id="([^"]+)"', readme))
        self.assertEqual(set(l.re.findall(r'\]\(#([^)]+)\)', readme)) - slugs, set())


class TheChecks(unittest.TestCase):
    def faults(self, en, text, code='de', names=(), **unit_args):
        return ' | '.join(l.faults(unit(en, **unit_args), text, code, names))

    def test_the_german_the_app_has_passes(self):
        self.assertEqual([w for w in l.check(EN, DE, 'de')[0]], [])

    def test_each_planted_fault_is_found(self):
        for en, text, said in (
            ('Slot {slot} is up', 'Profil ist aktiv', 'placeholders'),
            ('Slot {slot}', 'Profil {slot', 'braces'),
            ('one\ntwo', 'eins zwei', 'line breaks'),
            (' and more', 'und mehr', 'space at its start'),
            ('See [it](#a)', 'Siehe [es](#b)', 'links to'),
            ('**Tap** it', '**Tippen', 'do not pair'),
            ('Text', ' ', 'empty'),
            ('{n, plural, one{1 day} other{{n} days}}', '{n, plural, one{1 Tag}}', 'plural forms missing'),
        ):
            self.assertIn(said, self.faults(en, text), text)

    def test_a_line_that_holds_its_neighbours_text_is_found(self):
        # The Italian of 2026-12-27 had three such stretches, and nothing said so.
        self.assertIn('is numbered nothing, not 5.3.1', self.faults('5.3.1. Email alerts', 'Registro del watchdog', 'it'))
        self.assertIn('is numbered 5.3.1, not nothing', self.faults('Email alerting', '5.3.1. Avvisi', 'it'))
        self.assertEqual(len(l.bold(unit('**Subject:** filled in', name='README.md/1'), 'Compilato', 'it')), 2)
        self.assertEqual(l.bold(unit('**Subject:** filled in', name='README.md/1'), '「**件名**」', 'ja'), [])
        # Each line's text is one line down.
        shifted = dict(DE)
        lines = [u.name for u in EN if u.name.startswith('README.md/')][250:300]
        for here, there in zip(lines, lines[1:]):
            shifted[there] = DE[here]
        self.assertEqual(l.out_of_step(EN, DE), [])
        self.assertGreater(len(l.out_of_step(EN, shifted)), 5)
        self.assertGreater(len(l.missing_labels(EN, shifted)), len(l.missing_labels(EN, DE)) + 5)

    def test_a_button_the_guide_calls_something_else_is_found(self):
        units = [unit('SAVE', name='app/save'), unit('Tap **SAVE** now', name='README.md/1')]
        self.assertEqual(l.missing_labels(units, {'app/save': 'SPEICHERN', 'README.md/1': 'Auf **SICHERN** tippen'}),
                         [('README.md/1', "does not say SPEICHERN, the app's name for SAVE")])
        self.assertEqual(l.missing_labels(units, {'app/save': 'SPEICHERN', 'README.md/1': 'Auf **Speichern** tippen'}), [])

    def test_russian_needs_its_four_forms_and_japanese_has_one(self):
        en = '{n, plural, one{1 day} other{{n} days}}'
        self.assertIn("missing: ['few', 'many']", self.faults(en, '{n, plural, one{{n} день} other{{n} дня}}', 'ru'))
        self.assertEqual(self.faults(en, '{n, plural, one{{n} день} few{{n} дня} many{{n} дней} other{{n} дня}}', 'ru'), '')
        self.assertIn('both =1 and one', self.faults(en, '{n, plural, =1{1 день} one{{n} день} few{{n} дня} many{{n} дней} other{{n} дня}}', 'ru'))
        self.assertIn('for 21 too', self.faults(en, '{n, plural, one{1 день} few{{n} дня} many{{n} дней} other{{n} дня}}', 'ru'))
        self.assertIn("does not have: ['one']", self.faults(en, '{n, plural, one{1日} other{{n}日}}', 'ja'))

    def test_a_limit_and_a_button_the_app_does_not_have_are_found(self):
        self.assertIn('over 5', self.faults('short', 'zu lang', limit=5))
        self.assertIn('names SICHERN', self.faults('Tap **SAVE**', 'Auf **SICHERN** tippen', name='README.md/1', names=['SPEICHERN']))
        self.assertEqual(self.faults('Tap **SAVE**', 'Auf **SPEICHERN** tippen', name='README.md/1', names=['Speichern']), '')
        self.assertIn('quotes 保管', self.faults('Tap SAVE', '「保管」をタップ', 'ja', names=['保存']))

    def test_a_number_that_changed_is_to_be_looked_at_and_a_thousands_mark_is_not(self):
        self.assertIn('numbers', l.doubts(unit('after 15 minutes'), 'nach 50 Minuten', 'de', [])[0])
        self.assertEqual(l.doubts(unit('7,940 bytes'), '7.940 Bytes', 'de', []), [])

    def test_a_missing_piece_and_an_extra_line_are_found(self):
        without = {n: t for n, t in DE.items() if n != 'app/buttonSave'}
        self.assertEqual(l.check(EN, without, 'de')[0], [('app/buttonSave', 'missing')])
        wrong = l.check(EN, {**DE, 'README.md/99999': 'x'}, 'de')[0]
        self.assertEqual([n for n, _ in wrong], ['README.md'])


class ABatch(unittest.TestCase):
    """A batch in a folder of its own, with German standing in for the new language."""

    def setUp(self):
        self._dir = tempfile.TemporaryDirectory()
        self.addCleanup(self._dir.cleanup)
        self.at = self._dir.name
        self.quiet(l.cmd_extract, self.at)
        self.numbers = {u.name: n for n, u in enumerate(EN, 1)}
        for folder in ('tr', 'back'):
            l.write(os.path.join(self.at, 'de', folder, '01.txt'), l.dump((n, name, DE[name]) for name, n in self.numbers.items()))

    def quiet(self, command, *args):
        said = io.StringIO()
        with contextlib.redirect_stdout(said):
            self.status = command(*args)
        return said.getvalue()

    def test_the_blind_reader_gets_no_names(self):
        self.quiet(l.cmd_blind, self.at, 'de')
        with open(os.path.join(self.at, 'de', 'blind', '01.txt'), encoding='utf-8') as f:
            text = f.read()
        heads = [line for line in text.split('\n') if line.startswith('@@')]
        self.assertEqual(len(heads), len(EN))
        self.assertEqual([h for h in heads if not l.re.fullmatch(r'@@ \d+', h)], [])

    def test_a_correction_is_made_and_read_back_and_one_that_does_not_fit_changes_nothing(self):
        n = self.numbers['app/buttonSave']
        old = DE['app/buttonSave']
        fix = os.path.join(self.at, 'fix.txt')
        l.write(fix, f'@@ {n}\n{old}\n->\nSICHERN\n===\n')
        self.assertIn('1 corrections in 1 pieces', self.quiet(l.cmd_fix, self.at, 'de', fix))
        self.assertEqual(l.load(os.path.join(self.at, 'de', 'reread.txt')), {n: 'SICHERN'})
        l.write(fix, f'@@ {n}\nSICHERN\n->\nX\n===\n@@ {n + 1}\nnot there\n->\nY\n===\n')
        self.assertIn('nothing was changed', self.quiet(l.cmd_fix, self.at, 'de', fix))
        self.assertEqual(self.status, 1)
        self.assertEqual(l.load_folder(os.path.join(self.at, 'de', 'tr'))[n], 'SICHERN')

    def test_the_files_made_from_the_german_pieces_are_the_german_files(self):
        made = l.language_files(EN, DE, 'de')
        for path in ('app-store/de/listing.md', 'play-store/de/description_short.md', 'android/app/src/main/res/values-de/strings.xml',
                     'ios/CfgPiaWgWidget/de.lproj/Localizable.strings', 'ios/Runner/de.lproj/InfoPlist.strings', 'play-store/de/description.md'):
            self.assertEqual(made[path].strip(), l.read(path).strip(), path)
        self.assertEqual(json.loads(made['lib/l10n/app_de.arb'])['buttonSave'], DE['app/buttonSave'])

    def test_a_store_name_that_is_not_the_approved_one_is_a_fault(self):
        info = {'storeName': 'cfg-pia-wg: gestire VPN router'}
        self.assertEqual(l.name_faults(info, {'apple/Name': info['storeName']}), [])
        self.assertEqual(l.name_faults(info, {'apple/Name': 'cfg-pia-wg: gestore VPN router'})[0][0], 'apple/Name')
        self.assertEqual(l.name_faults({}, {'apple/Name': 'any'}), [])

    def test_a_new_language_is_named_in_its_own_files(self):
        made = l.language_files(EN, DE, 'xx', {'name': 'Danish', 'appStore': ['da', 'da-DK']})
        for path in ('app-store/xx/listing.md', 'ios/CfgPiaWgWidget/xx.lproj/Localizable.strings'):
            self.assertIn('in Danish', made[path])
            self.assertNotIn('German', made[path])
        self.assertIn('Used for da and da-DK.', made['app-store/xx/listing.md'])

    def test_the_pack_has_every_piece_once_and_folds_only_the_same_words(self):
        with open(os.path.join(self.at, 'pack.json'), 'w', encoding='utf-8') as f:
            json.dump({'title': 'Try </script> it', 'names': {'de': 'German'}, 'decisions': [['d', 'H', 'T', 'Yes']]}, f)
        out = os.path.join(self.at, 'out')
        self.quiet(pack.main, self.at, out, ['de'])
        with open(os.path.join(out, 'de.json'), encoding='utf-8') as f:
            data = json.load(f)
        rows = [r for g in data.values() for v in g.values() for r in v]
        self.assertEqual(sorted(r[0] for r in rows), list(range(1, len(EN) + 1)))
        for group in data.values():
            self.assertTrue(all(pack.plain(r[1]) == pack.plain(r[3]) for r in group['same']))
        with open(os.path.join(out, 'index.html'), encoding='utf-8') as f:
            self.assertEqual(f.read().count('</script>'), 2 + 1)  # the title's own is escaped in the data and not in the head

    def test_a_piece_nobody_read_back_stops_the_pack(self):
        back = l.load_folder(os.path.join(self.at, 'de', 'back'))
        back.pop(7)
        with self.assertRaisesRegex(SystemExit, '1 pieces are not translated or not read back'):
            pack.pieces(EN, l.load_folder(os.path.join(self.at, 'de', 'tr')), back)


if __name__ == '__main__':
    unittest.main()
