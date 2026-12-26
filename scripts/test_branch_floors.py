#!/usr/bin/env python3
"""Tests for branch_floors.py (ID-719): it fails a file under its floor, and one with no branch data."""
import unittest

import branch_floors

LCOV = '''SF:lib\\a.dart
BRDA:1,0,0,1
BRDA:2,0,0,0
BRDA:3,0,0,5
BRDA:4,0,0,-
end_of_record
SF:/home/x/repo/lib/b.dart
DA:1,1
end_of_record
'''


class BranchFloors(unittest.TestCase):
    def test_a_file_at_its_floor_passes_and_one_above_it_fails(self):
        self.assertEqual(branch_floors.check(LCOV, {'lib/a.dart': 50})[1], 0)
        lines, failed = branch_floors.check(LCOV, {'lib/a.dart': 51})
        self.assertEqual(failed, 1)
        self.assertIn('50.0% of 4 branches, floor 51%', lines[0])

    def test_a_file_with_no_branch_data_fails_whatever_its_floor(self):
        lines, failed = branch_floors.check(LCOV, {'lib/b.dart': 0, 'lib/c.dart': 0})
        self.assertEqual(failed, 2)
        self.assertIn('no branch data', lines[0])


if __name__ == '__main__':
    unittest.main()
