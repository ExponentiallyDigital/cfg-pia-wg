"""Tests for language_run.py, with a stand-in for the model (ID-1258)."""
import os
import tempfile
import unittest
from unittest import mock

import language_run
import language_units as units_of

U = units_of.Unit


class LanguageRun(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = os.path.join(self.temp.name, 'xx')
        units_of.write(os.path.join(self.home, 'labels.md'), 'Apply = APLICAR\n')
        self.units = [U('app/apply', 'APPLY', None), U('app/gone', '{count} gone', None), U('README.md/1', 'Tap **APPLY** now.', None)]
        frozen = mock.patch.object(units_of, 'frozen', return_value=self.units)
        frozen.start()
        self.addCleanup(frozen.stop)

    def texts(self, kind, name, texts):
        units_of.write(os.path.join(self.home, kind, name), units_of.dump((n, '', t) for n, t in texts.items()))

    def run_of(self):
        return language_run.Run(self.temp.name, 'xx')

    def test_an_answer_that_lost_a_placeholder_is_asked_for_again(self):
        answers = ['@@ 2\ngone\n', '@@ 2\n{count} idos\n']
        with mock.patch.object(language_run, 'ask', side_effect=answers) as ask:
            got, refused = self.run_of().translate([2])
        self.assertEqual(({2: '{count} idos'}, []), (got, refused))
        self.assertIn('placeholders', ask.call_args_list[1].args[1])

    def test_a_button_under_another_name_is_refused(self):
        self.texts('tr', '0001.txt', {1: 'APLICAR'})
        with mock.patch.object(language_run, 'ask', return_value='@@ 3\nToca **USAR** ahora.\n'):
            got, refused = self.run_of().translate([3])
        self.assertEqual({}, got)
        self.assertIn('does not say APLICAR', refused[0][1])

    def test_a_repeat_keeps_the_other_pieces_of_the_file(self):
        self.texts('tr', '0001.txt', {1: 'APLICAR', 2: '{count} idos'})
        run = self.run_of()
        language_run.write_texts(run, 'translate', [1], {1: 'USAR'})
        self.assertEqual({1: 'USAR', 2: '{count} idos'}, run.load('tr'))

    def test_a_correction_goes_to_the_piece_that_holds_its_words(self):
        self.texts('tr', '0001.txt', {1: 'APLICAR', 2: '{count} idos', 3: 'Toca **APLICAR** ahora.'})
        answer = '@@ 2\nToca\n->\nPulsa\n===\n@@ 3\nno such words\n->\nothers\n===\n'
        with mock.patch.object(language_run, 'ask', return_value=answer):
            good, dropped = self.run_of().corrections('fluency', [1, 2, 3])
        self.assertEqual([(3, 'Toca', 'Pulsa')], [c for b in good for c in units_of.corrections(b)])
        self.assertEqual(1, len(dropped))

    def test_a_correction_that_loses_a_placeholder_is_left_out(self):
        self.texts('tr', '0001.txt', {2: '{count} idos', 3: 'Toca **APLICAR** ahora.'})
        self.texts('fix', 'compare.txt', {})
        units_of.write(os.path.join(self.home, 'fix', 'compare.txt'), '@@ 2\n{count} idos\n->\nidos\n===\n')
        units_of.write(os.path.join(self.home, 'fix', 'fluency.txt'), '@@ 3\nToca\n->\nPulsa\n===\n')
        new, out = self.run_of().settle()
        self.assertEqual({3: 'Pulsa **APLICAR** ahora.'}, new)
        self.assertEqual(1, len(out))
        units_of.write(os.path.join(self.home, 'fix', 'leave.txt'), 'compare 2\nfluency 3\n')
        self.assertEqual(({}, []), self.run_of().settle())


if __name__ == '__main__':
    unittest.main()
