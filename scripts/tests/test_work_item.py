"""work_item.py: items are added, moved and closed as CHANGE-PROCESS.md says, and what breaks a rule is refused (ID-1220)."""
import contextlib
import io
import tempfile
import unittest
from pathlib import Path

import work_item
from work_item import Records, Refused

BACKLOG = """# BACKLOG.md

## 1. Current Release - sequenced planned work

- ID-10 BLD: the first
  - Known: nothing recorded.
  - DoD: it works.
  - Now: waiting on something.

- ID-11 BUG: the second

## 2. Blocked - waiting on something

- ID-12 TST: a blocked one
  - Now: waits for Apple.

---

## 3. Next Release - sequenced planned work

- ID-13 ADD: a later one

### 3.1 Pending

`<none>`

## 4. Backlog (sequenced)

### 4.1. Unconfirmed BUGs

`<none>`

### 4.2. FTR - future implementation
"""
CHANGELOG = """# CHANGELOG.md

## 1. Implemented - chronological change history

2026-01-02 v0.0.2 build 2 - in progress

- ID-9 DOC: built already
  - Closed 2026-01-02: seen.

2026-01-01 v0.0.1 build 1 - the first

- ID-8 DOC: released. See ID-20.
  - Closed 2026-01-01: seen.
"""


class WorkItemTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.put(BACKLOG, CHANGELOG)

    def put(self, backlog, changelog):
        for name, text in (('BACKLOG.md', backlog), ('CHANGELOG.md', changelog)):
            with open(self.root / name, 'w', encoding='utf-8', newline='') as f:
                f.write(text)

    def text(self, name):
        with open(self.root / name, encoding='utf-8', newline='') as f:
            return f.read()

    def run_it(self, *argv):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(work_item.run(list(argv), self.root), 0)
        return out.getvalue()

    def refused(self, words, *argv):
        with self.assertRaises(Refused) as caught:
            self.run_it(*argv)
        self.assertIn(words, str(caught.exception))
        self.assertEqual((self.text('BACKLOG.md'), self.text('CHANGELOG.md')), (BACKLOG, CHANGELOG), 'nothing was written')

    def test_a_new_item_takes_the_next_number_across_both_files_even_one_only_mentioned(self):
        out = self.run_it('add', '--to', 'current', '--type', 'BLD', '--title', 'a new one')
        self.assertIn('- ID-21 BLD: a new one', out)
        self.assertIn('- ID-11 BUG: the second\n\n- ID-21 BLD: a new one\n\n## 2. Blocked', self.text('BACKLOG.md'))

    def test_it_goes_to_the_top_or_after_an_item_with_one_blank_line_round_it(self):
        self.run_it('add', '--to', 'current', '--type', 'BLD', '--title', 'on top', '--top')
        self.assertIn('planned work\n\n- ID-21 BLD: on top\n\n- ID-10 BLD', self.text('BACKLOG.md'))
        self.run_it('add', '--to', 'current', '--type', 'BLD', '--title', 'between', '--after', 'ID-10')
        self.assertIn('something.\n\n- ID-22 BLD: between\n\n- ID-11 BUG', self.text('BACKLOG.md'))

    def test_the_lines_are_written_in_order(self):
        (self.root / '.claude/plans').mkdir(parents=True)
        (self.root / '.claude/plans/plan_x.md').write_text('x', encoding='utf-8')
        self.run_it('add', '--to', 'next', '--type', 'ADD', '--title', 't', '--now', 'n', '--plan', 'plan_x.md', '--dod', 'd', '--known', 'k')
        self.assertIn('- ID-13 ADD: a later one\n\n- ID-21 ADD: t\n  - Known: k\n  - DoD: d\n  - Plan: [plan_x.md](.claude/plans/plan_x.md)\n'
                      '  - Now: n\n\n### 3.1 Pending', self.text('BACKLOG.md'))

    def test_an_empty_section_loses_its_none(self):
        self.run_it('add', '--to', 'unconfirmed', '--type', 'BUG', '--title', 'odd')
        self.assertIn('### 4.1. Unconfirmed BUGs\n\n- ID-21 BUG: odd\n\n### 4.2.', self.text('BACKLOG.md'))
        self.assertIn('### 3.1 Pending\n\n`<none>`', self.text('BACKLOG.md'), 'and only that one')

    def test_what_the_rules_refuse_is_refused_and_nothing_is_written(self):
        base = ['add', '--to', 'current', '--type', 'BLD', '--title']
        self.refused('3 sentences', *base, 'One. Two. Three.')
        self.refused('Known', *base, 'x', '--dod', 'y')
        self.refused('bold', *base, 'a **bold** word')
        self.refused('more than one line', *base, 'a\nb')
        self.refused('empty', *base, ' ')
        self.refused('no plan file', *base, 'x', '--plan', 'plan_none.md')
        self.refused('not a prefix code', 'add', '--to', 'current', '--type', 'XYZ', '--title', 'x')
        self.refused('not in that section', *base, 'x', '--after', 'ID-13')
        self.refused('not an item', 'now', 'ID-20', 'only mentioned')

    def test_a_move_within_the_backlog_keeps_the_item_whole(self):
        self.run_it('move', 'ID-10', '--to', 'next')
        text = self.text('BACKLOG.md')
        self.assertIn('planned work\n\n- ID-11 BUG: the second\n\n## 2.', text)
        self.assertIn('later one\n\n- ID-10 BLD: the first\n  - Known: nothing recorded.\n  - DoD: it works.\n  - Now: waiting on something.\n\n### 3.1', text)

    def test_built_work_goes_to_the_bottom_of_the_open_block_only(self):
        self.run_it('move', 'ID-11', '--to', 'block')
        self.assertIn('Closed 2026-01-02: seen.\n\n- ID-11 BUG: the second\n\n2026-01-01 v0.0.1', self.text('CHANGELOG.md'))
        self.assertNotIn('ID-11', self.text('BACKLOG.md'))

    def test_the_block_takes_no_other_place_and_built_work_does_not_go_back(self):
        self.refused('oldest first', 'move', 'ID-11', '--to', 'block', '--top')
        self.refused('work that is built stays', 'move', 'ID-9', '--to', 'current')

    def test_a_finished_newest_block_is_not_added_to(self):
        done = CHANGELOG.replace('in progress', 'all done')
        self.put(BACKLOG, done)
        with self.assertRaises(Refused):
            self.run_it('close', 'ID-11', 'seen.')
        self.assertEqual(self.text('CHANGELOG.md'), done)

    def test_closing_moves_the_item_and_drops_its_now_line(self):
        self.run_it('close', 'ID-10', 'a test shows it.')
        today = work_item.datetime.date.today().isoformat()
        self.assertIn(f'- ID-10 BLD: the first\n  - Known: nothing recorded.\n  - DoD: it works.\n  - Closed {today}: a test shows it.\n\n2026-01-01',
                      self.text('CHANGELOG.md'))
        self.assertNotIn('ID-10', self.text('BACKLOG.md'))

    def test_an_item_closes_once_and_never_in_a_released_block(self):
        self.refused('already has a closing line', 'close', 'ID-9', 'again.')
        self.refused('released block', 'close', 'ID-8', 'again.')

    def test_a_partly_done_item_names_one_remainder_that_exists(self):
        self.refused('not an item', 'partly', 'ID-10', 'half is built', '--remainder', 'ID-99')
        self.refused('own remainder', 'partly', 'ID-10', 'half is built', '--remainder', 'ID-10')
        self.run_it('partly', 'ID-10', 'half is built.', '--remainder', 'ID-11')
        self.assertRegex(self.text('CHANGELOG.md'), r'  - Partly done \d{4}-\d\d-\d\d: half is built\. Remainder: ID-11\.\n')

    def test_the_now_line_is_replaced_not_added_to(self):
        self.run_it('now', 'ID-10', 'moving.')
        text = self.text('BACKLOG.md')
        self.assertIn('  - DoD: it works.\n  - Now: moving.\n\n- ID-11', text)
        self.assertNotIn('waiting on something.\n', text)

    def test_line_endings_and_everything_else_are_kept(self):
        self.put(BACKLOG.replace('\n', '\r\n'), CHANGELOG)
        self.run_it('now', 'ID-10', 'moving.')
        self.assertEqual(self.text('BACKLOG.md'), BACKLOG.replace('waiting on something.\n\n- ID-11', 'moving.\n\n- ID-11').replace('\n', '\r\n'))
        self.assertEqual(self.text('CHANGELOG.md'), CHANGELOG)

    def test_open_lists_current_and_blocked_with_where_each_stands(self):
        self.assertEqual(self.run_it('open'), 'ID-10 (current): waiting on something.\nID-11 (current): no Now: line\nID-12 (blocked): waits for Apple.\n')

    def test_a_count_of_all_is_questioned_and_still_written(self):
        for text in ('all thirteen new languages are In Review', 'Every one of the 12 pages was read', 'all of the twenty-two passed'):
            self.assertIn('count it from the items it names', work_item.count_warning(text), text)
        for text in ('all is well', 'thirteen languages are In Review', 'every page was read', 'all tests pass', 'overall 12', '', None):
            self.assertIsNone(work_item.count_warning(text), text)

    def test_the_real_files_are_read(self):
        records = Records(work_item.ROOT)
        self.assertTrue(work_item.open_items(records))
        self.assertGreater(int(records.next_id()[3:]), 1226)


if __name__ == '__main__':
    unittest.main()
