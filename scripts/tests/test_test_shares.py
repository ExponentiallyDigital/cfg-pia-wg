"""test_shares.py: no test is left out or run twice, and the joined coverage is that of one run (ID-1338)."""
import unittest

import test_shares


class TestShares(unittest.TestCase):
    def test_every_test_file_is_in_exactly_one_share_and_the_shares_are_even(self):
        files = test_shares.test_files()
        self.assertGreater(len(files), 300)
        for of in (1, 2, 3, 4):
            shares = test_shares.shares(files, of)
            self.assertEqual(sorted(f for s in shares for f in s), sorted(files))
            weights = [sum(files[f] for f in s) for s in shares]
            self.assertLess(max(weights) - min(weights), max(files.values()))

    def test_a_line_or_branch_taken_in_any_share_is_taken(self):
        one = 'SF:lib/a.dart\nDA:1,2\nDA:2,0\nBRDA:1,0,0,-\nBRDA:1,0,1,3\nLF:2\nLH:1\nend_of_record\n'
        two = 'SF:lib/a.dart\nDA:1,1\nDA:2,4\nBRDA:1,0,0,1\nBRDA:1,0,1,0\nLF:2\nLH:2\nend_of_record\nSF:lib/b.dart\nDA:9,0\nLF:1\nLH:0\nend_of_record\n'
        self.assertEqual(test_shares.join([one, two]),
                         'SF:lib/a.dart\nDA:1,3\nDA:2,4\nBRDA:1,0,0,1\nBRDA:1,0,1,3\nLF:2\nLH:2\nend_of_record\n'
                         'SF:lib/b.dart\nDA:9,0\nLF:1\nLH:0\nend_of_record\n')

    def test_a_record_it_does_not_know_stops_it(self):
        with self.assertRaisesRegex(ValueError, 'FNDA:1,main'):
            test_shares.join(['SF:lib/a.dart\nFNDA:1,main\nend_of_record\n'])


if __name__ == '__main__':
    unittest.main()
