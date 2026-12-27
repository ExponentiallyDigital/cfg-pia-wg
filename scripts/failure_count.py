#!/usr/bin/env python3
"""Counts the failures log by kind and by day, for the review at a release (ID-1221).

  python scripts/failure_count.py [--since YYYY-MM-DD] [--log FILE]

The log is .claude/testing/failures.log, which scripts/log-failure.sh writes and git ignores. Every entry goes into exactly
one kind, the first below that fits, and the kinds are checked to add up to the whole: on 2026-12-26 a review was written
from a filtered part of the log. Then come Andrew's corrections, each with where it was captured (ID-1226), and the other
entries added by hand, whole. A failure that raised no error is only here if it was added by hand.
"""
import argparse
import re
import sys
from collections import Counter
from pathlib import Path

LOG = Path(__file__).resolve().parent.parent / '.claude' / 'testing' / 'failures.log'
BY_HAND = 'Written by hand'
CORRECTION = "A correction of Andrew's"
OTHER = 'Another command that exited with an error'

# The kind, and what the tool or its answer says. The command that was run is not searched: it can quote any of these.
KINDS = [
    ('Code in a shell heredoc, refused', r'in a bash heredoc'),
    ('Rules not re-read after a summary, refused', r'has not been read in this conversation'),
    ('Commit or push without a fresh test or analysis, refused', r'run the full flutter test|run flutter analyze --fatal-infos'),
    ('A step of the commit process missed, refused', r'CHANGE-PROCESS\.md section 8|ID-1106|ID-1059\): commit before|ID-1059: commit before'),
    ('sed -i or the formatter, refused', r'never sed -i|never run the formatter'),
    ('A router command it lacks, or built by hand, refused', r'Router \(ID-855\)|ID-1216'),
    ('A watcher of its own, refused', r'ID-1210'),
    ('A write claimed without reading it back, refused', r'without reading it back'),
    ('A Git Bash path given to Python', r"ID-1218|can't open file '[^']*[Cc]:\\+c\\+"),
    ('Another refusal by a hook', r'PreToolUse:\w+ hook error'),
    ('A malformed tool call', r'InputValidationError|unexpected parameter|required parameter'),
    ('An edit that did not match the file', r'String to replace not found|old_string and new_string are exactly|not unique|uniquely identify'
     r'|File has not been read yet|File has been modified|File does not exist'),
    ("A script's anchor did not match", r'AssertionError|substring not found|NOMATCH|NO LITERAL'),
    ('A file too big, or a tool missing', r'is not installed|allow_large|exceeds maximum allowed'),
    ('SSH, the MacBook or signing', r'ssh: connect|Permission denied \(publickey|errSecInternalComponent|Host key verification|Unable to locate a Java'),
    ('The browser', r'(?s)^mcp__claude-in-chrome'),
]


class Entry:
    """One line of the log: when, which tool, and what came back."""

    def __init__(self, line):
        parts = line.split(' | ')
        self.line = line
        self.day = line[:10] if re.match(r'\d{4}-\d\d-\d\d', line) else 'no date'
        self.tool = parts[1] if len(parts) > 1 else ''
        self.said = ' | '.join(parts[3:]) if len(parts) > 3 else ' | '.join(parts[2:])
        self.note = ' | '.join(parts[2:])

    @property
    def kind(self):
        if self.tool == 'by hand':
            return CORRECTION if self.note.startswith('CORRECTION:') else BY_HAND
        text = f'{self.tool} {self.said}'
        return next((name for name, pattern in KINDS if re.search(pattern, text)), OTHER)


def entries(text, since=''):
    return [e for e in (Entry(line) for line in text.splitlines() if line.strip()) if e.day >= since]


def report(found):
    """The lines of the report on [found], which must account for every entry."""
    if not found:
        return ['no entries']
    days = sorted({e.day for e in found})
    total = Counter(e.kind for e in found)
    by_day = Counter((e.kind, e.day) for e in found)
    if sum(total.values()) != len(found):
        raise AssertionError('the kinds do not add up to the entries')
    out = [f'{len(found)} entries, {days[0]} to {days[-1]}', '']
    for kind, n in sorted(total.items(), key=lambda k: (-k[1], k[0])):
        each = ', '.join(f'{day[5:] if day[:1].isdigit() else day}: {by_day[kind, day]}' for day in days if by_day[kind, day])
        out.append(f'{n:4}  {kind} ({each})')
    out.append(f'{sum(total.values()):4}  in all')
    for title, kind in (("Andrew's corrections, and where each was captured", CORRECTION), ('Written by hand', BY_HAND)):
        chosen = [e for e in found if e.kind == kind]
        out += ['', f'{title} ({len(chosen)})'] + [f'  {e.day} {e.note}' for e in chosen]
    return out


def main(argv):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--since', default='')
    p.add_argument('--log', type=Path, default=LOG)
    args = p.parse_args(argv)
    if not args.log.is_file():
        print(f'there is no log at {args.log}', file=sys.stderr)
        return 1
    print('\n'.join(report(entries(args.log.read_text(encoding='utf-8', errors='replace'), args.since))))
    return 0


if __name__ == '__main__':
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8')
    sys.exit(main(sys.argv[1:]))
