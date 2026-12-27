"""failure_count.py: every entry of the failures log is counted once, under the kind its answer shows (ID-1221)."""
import contextlib
import io
import tempfile
import unittest
from pathlib import Path

import failure_count
from failure_count import BY_HAND, CORRECTION, OTHER, Entry, entries, report

T = '2026-01-02T03:04:05.000Z'


def kind(tool, what, said):
    return Entry(f'{T} | {tool} | {what} | {said}').kind


class FailureCountTest(unittest.TestCase):
    def test_each_kind_is_told_from_the_answer(self):
        for said, expected in (
            ('PreToolUse:Bash hook error: CLAUDE.md: never put Dart or Python code in a bash heredoc, since', 'Code in a shell heredoc, refused'),
            ('PreToolUse:Edit hook error: .claude/CONTEXT.md section 1 has not been read in this conversation since',
             'Rules not re-read after a summary, refused'),
            ('PreToolUse:Bash hook error: CLAUDE.md: run the full flutter test before committing', 'Commit or push without a fresh test or analysis, refused'),
            ('PreToolUse:Bash hook error: Router (ID-855): BusyBox on the router has no tee', 'A router command it lacks, or built by hand, refused'),
            ('PreToolUse:Bash hook error: ID-9999: a rule not written yet', 'Another refusal by a hook'),
            ("Exit code 2 python.exe: can't open file 'C:\\\\c\\\\Users\\\\x.py'", 'A Git Bash path given to Python'),
            ('<tool_use_error>String to replace not found in file.', 'An edit that did not match the file'),
            ('Exit code 1 Traceback AssertionError', "A script's anchor did not match"),
            ('Exit code 1', OTHER),
        ):
            self.assertEqual(kind('Bash', 'ls', said), expected, said)
        self.assertEqual(kind('mcp__claude-in-chrome__find', '{}', 'No tab available'), 'The browser')

    def test_what_the_command_quotes_is_not_its_answer(self):
        self.assertEqual(kind('Bash', 'grep "in a bash heredoc" x', 'Exit code 1'), OTHER)

    def test_the_kinds_add_up_and_are_split_by_day(self):
        log = '\n'.join([
            f'{T} | Bash | a | Exit code 1',
            '2026-01-03T00:00:00Z | Bash | b | Exit code 2',
            '2026-01-03T00:00:00Z | by hand | chose another way',
            'a line of no known shape',
            '',
        ])
        out = '\n'.join(report(entries(log)))
        self.assertIn('4 entries', out)
        self.assertIn(f'   3  {OTHER} (01-02: 1, 01-03: 1, no date: 1)', out)
        self.assertIn(f'   1  {BY_HAND} (01-03: 1)', out)
        self.assertIn('   4  in all', out)

    def test_corrections_are_listed_with_where_they_went(self):
        found = entries(f'{T} | by hand | CORRECTION: left alone -> ID-1\n{T} | by hand | something else')
        self.assertEqual([e.kind for e in found], [CORRECTION, BY_HAND])
        out = report(found)
        self.assertIn('  2026-01-02 CORRECTION: left alone -> ID-1', out)
        self.assertIn('  2026-01-02 something else', out)

    def test_since_leaves_the_earlier_ones_out(self):
        log = f'{T} | Bash | a | Exit code 1\n2026-01-03T00:00:00Z | Bash | b | Exit code 2'
        self.assertEqual(len(entries(log, '2026-01-03')), 1)

    def test_the_command_reads_a_log_and_says_when_there_is_none(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'x.log'
            err = io.StringIO()
            with contextlib.redirect_stderr(err):
                self.assertEqual(failure_count.main(['--log', str(path)]), 1)
            self.assertIn('no log', err.getvalue())
            path.write_text(f'{T} | Bash | a | Exit code 1\n', encoding='utf-8')
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(failure_count.main(['--log', str(path)]), 0)
            self.assertIn('1 entries', out.getvalue())


if __name__ == '__main__':
    unittest.main()
