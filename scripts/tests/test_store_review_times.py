"""store_review_times.py: how long the stores take, added a release at a time and summed up (ID-1312)."""
import contextlib
import io
import tempfile
import unittest
from pathlib import Path

import store_review_times as srt


class StoreReviewTimesTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / 'times.csv'

    def run_it(self, *argv):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = srt.main(list(argv), self.path)
        return code, out.getvalue()

    def add(self, version, submitted, available, *more, store='App Store'):
        return self.run_it('add', '--store', store, '--version', version, '--build', version.split('.')[-1],
                           '--submitted', submitted, '--available', available, *more)

    def test_a_time_is_read_as_andrew_apple_and_the_logs_write_it(self):
        for said, expected in (
            ('29 Dec 2026, 10:24 am AEDT', '2026-12-28T23:24Z'),
            ('28 Dec 2026, 12:05 am AEDT', '2026-12-27T13:05Z'),
            ('23 Nov 2026, 18:57 AEDT', '2026-11-23T07:57Z'),
            ('Dec 21, 2026 at 09:32 PM Pacific Standard Time', '2026-12-22T05:32Z'),
            ('Dec 26, 2026 at 11:26 AM GMT', '2026-12-26T11:26Z'),
            ('1 Jul 2026 10:00 AEST', '2026-07-01T00:00Z'),
            ('2026-12-28T11:46Z', '2026-12-28T11:46Z'),
        ):
            self.assertEqual(srt.utc(said).strftime(srt.STAMP), expected, said)

    def test_a_time_that_could_be_wrong_is_refused_and_nothing_is_written(self):
        for available, why in (
            ('29 Dec 2026, 10:24 am', 'no time zone'),
            ('29 Dec 2026, 10:24 am AEST', 'on AEDT'),
            ('yesterday 10:24 AEDT', 'not a date'),
            ('28 Dec 2026, 10:24 am AEDT', 'before it was submitted'),
        ):
            code, out = self.add('0.8.1', '2026-12-28T11:46Z', available)
            self.assertEqual(code, 1, available)
            self.assertIn(why, out)
            self.assertFalse(self.path.exists())

    def test_a_row_is_added_once_and_replaced_only_when_asked(self):
        self.assertEqual(self.add('0.8.1', '2026-12-28T11:46Z', '2026-12-28T12:46Z', '--at-most')[0], 0)
        code, out = self.add('0.8.1', '2026-12-28T11:46Z', '2026-12-28T12:16Z')
        self.assertEqual(code, 1)
        self.assertIn('already there', out)
        self.assertEqual(self.add('0.8.1', '2026-12-28T11:46Z', '2026-12-28T12:16Z', '--replace')[0], 0)
        rows = srt.read(self.path)
        self.assertEqual([(r['minutes'], r['certainty']) for r in rows], [('30', 'exact')])

    def test_the_figures_leave_out_an_at_most_and_keep_the_stores_apart(self):
        self.add('0.8.1', '2026-12-01T00:00Z', '2026-12-01T10:00Z')
        self.add('0.8.2', '2026-12-02T00:00Z', '2026-12-02T05:00Z')
        self.add('0.8.3', '2026-12-03T00:00Z', '2026-12-05T00:00Z', '--at-most')
        self.add('0.8.2', '2026-12-02T00:00Z', '2026-12-02T00:20Z', store='Google Play')
        code, out = self.run_it()
        self.assertEqual(code, 0)
        self.assertEqual(out.splitlines(), [
            'App Store: average 7 h 30 min, minimum 5 h 00 min (0.8.2), maximum 10 h 00 min (0.8.1), from 2',
            '  left out: 0.8.3, at most 48 h 00 min',
            'Google Play: average 20 min, minimum 20 min (0.8.2), maximum 20 min (0.8.2), from 1',
        ])

    def test_every_row_of_the_real_file_agrees_with_its_own_times(self):
        rows = srt.read(srt.DATA)
        self.assertGreaterEqual(len(rows), 29)
        for r in rows:
            made = srt.make_row(r['store'], r['version'], r['build'], r['submitted_utc'], r['available_utc'],
                                r['certainty'] == srt.AT_MOST, r['source'])
            self.assertEqual(r, made)
            self.assertTrue(r['source'], r)
        self.assertEqual(len({(r['store'], r['version']) for r in rows}), len(rows))


if __name__ == '__main__':
    unittest.main()
