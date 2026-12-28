#!/usr/bin/env python3
"""Adds, moves, closes and updates the work items in BACKLOG.md and CHANGELOG.md, as CHANGE-PROCESS.md says (ID-1220).

  python scripts/work_item.py add --to SECTION --type BLD --title "..." [--known "..."] [--dod "..."] [--plan plan_x.md]
                                  [--now "..."] [--top | --after ID-N]
  python scripts/work_item.py move ID-N --to SECTION [--top | --after ID-N]
  python scripts/work_item.py now ID-N "where it stands"
  python scripts/work_item.py close ID-N "the evidence"
  python scripts/work_item.py partly ID-N "what is built and the evidence" --remainder ID-M
  python scripts/work_item.py open          each open item of Current Release and Blocked, with its Now: line

SECTION is current, blocked, next or unconfirmed (BACKLOG.md), or block (the bottom of CHANGELOG.md's newest block).
Without --top or --after an item goes to the bottom of its section. close and partly move an item that is still in
BACKLOG.md to the block, and take its Now: line away.

On 2026-12-26 most throwaway scripts did one of these from memory of the file, and the full test found their mistakes
late. This refuses what the tests would fail on, and what they no longer check: a line of more than two sentences, a
DoD: with no Known:, bold, and a remainder that is not an item. Andrew edits BACKLOG.md himself, so both files are read
fresh each time, only the item asked about is changed, and each file is read back before it is said to be written.
"""
import argparse
import datetime
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BACKLOG = 'BACKLOG.md'
CHANGELOG = 'CHANGELOG.md'
BLOCK = 'block'
SECTIONS = {
    'current': '## 1. Current Release',
    'blocked': '## 2. Blocked',
    'next': '## 3. Next Release',
    'unconfirmed': '### 4.1. Unconfirmed BUGs',
}
# CHANGE-PROCESS.md section 2.
PREFIXES = ('ADD ARC BLD BUG CFG CHG DEC DELETE DOC FIX FTR GUI INF MOD NOTE OPS REL SEC TST UI').split()
NONE = '`<none>`'

ITEM = re.compile(r'^- (ID-\d+) ')
BLOCK_HEADER = re.compile(r'^\d{4}-\d\d-\d\d v\d+\.\d+\.\d+ build \d+ - ')


class Refused(Exception):
    """What was asked breaks a rule of CHANGE-PROCESS.md, or names something that isn't there."""


def sentence_count(text):
    """How many sentences [text] has, counted as test/unit/work_item_length_test.dart does."""
    t = re.sub(r'`[^`]*`', 'x', text)
    t = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', t)
    t = re.sub(r'https?://\S+', 'x', t)
    t = re.sub(r'\b(e\.g|i\.e|vs|etc|approx|no)\.', 'x', t, flags=re.IGNORECASE).strip()
    return len(re.findall(r'[.!?](?=\s+[A-Z"(\[])', t)) + 1 if t else 0


def checked(name, text):
    """[text] when it may be a line of a work item, or a refusal that says why not."""
    text = text.strip()
    if not text:
        raise Refused(f'{name} is empty')
    if '\n' in text:
        raise Refused(f'{name} is more than one line')
    if '**' in text:
        raise Refused(f'{name} has bold in it (CHANGE-PROCESS.md section 3)')
    n = sentence_count(text)
    if n > 2:
        raise Refused(f'{name} is {n} sentences, and a work item line is at most two: the detail goes in the plan file')
    return text


NUMBER = r'\d[\d,]*|two|three|four|five|six|seven|eight|nine|ten|\w+teen|eleven|twelve|(?:twen|thir|for|fif|six|seven|eigh|nine)ty(?:-\w+)?'
COUNTED = re.compile(rf'\b(?:all|every|each)(?: one)?(?: of)?(?: the| its| their)? (?:{NUMBER})\b', re.IGNORECASE)


def count_warning(text):
    """What to check in a line that says all or every with a number, or None. On 2026-12-28 "all thirteen" stood on an
    item that names twelve (ID-1271). It warns and never refuses, since the count can be right."""
    found = COUNTED.search(text or '')
    if not found:
        return None
    return f'check "{found.group(0)}": count it from the items it names, and name them or where they are listed (CONTEXT.md 1.0.3)'


def item_range(lines, item_id):
    """Where [item_id] is in [lines], as start and end, or None."""
    for i, line in enumerate(lines):
        m = ITEM.match(line)
        if m and m.group(1) == item_id:
            end = i + 1
            while end < len(lines) and lines[end].startswith('  '):
                end += 1
            return i, end
    return None


def section_range(lines, section):
    """The lines of [section]: from the one after its heading to the next heading, rule or release block."""
    if section == BLOCK:
        found = [i for i, line in enumerate(lines) if BLOCK_HEADER.match(line)]
        if not found:
            raise Refused(f'{CHANGELOG} has no release block')
        if not lines[found[0]].endswith(' - in progress'):
            raise Refused(f'the newest block is finished ("{lines[found[0]]}"): open the next one first (CHANGE-PROCESS.md section 8, step 4)')
        return found[0] + 1, found[1] if len(found) > 1 else len(lines)
    start = next((i for i, line in enumerate(lines) if line.startswith(SECTIONS[section])), None)
    if start is None:
        raise Refused(f'{BACKLOG} has no "{SECTIONS[section]}" heading')
    end = start + 1
    while end < len(lines) and not lines[end].startswith('#') and lines[end] != '---':
        end += 1
    return start + 1, end


def without(lines, item_id):
    """[lines] with [item_id] taken out, and the item's own lines."""
    start, end = item_range(lines, item_id)
    item = lines[start:end]
    # The blank line after it goes with it, so one is left between its neighbours.
    if end < len(lines) and lines[end] == '':
        end += 1
    return lines[:start] + lines[end:], item


def placed(lines, section, item, top=False, after=None):
    """[lines] with [item] put into [section]: at the top, after another item, or at the bottom."""
    start, end = section_range(lines, section)
    if section == BLOCK and (top or after):
        raise Refused('a release block runs oldest first, so an item only goes to its bottom (CHANGE-PROCESS.md section 1)')
    body = [line for line in lines[start:end] if line != NONE]
    while body and body[-1] == '':
        body.pop()
    if after:
        found = item_range(body, after)
        if not found:
            raise Refused(f'{after} is not in that section')
        at = found[1]
    elif top:
        at = next((i for i, line in enumerate(body) if ITEM.match(line)), len(body))
    else:
        at = len(body)
    before, rest = body[:at], body[at:]
    while before and before[-1] == '':
        before.pop()
    while rest and rest[0] == '':
        rest.pop(0)
    new = before + [''] + item + ([''] + rest if rest else [])
    return lines[:start] + new + [''] + lines[end:]


class Records:
    """The two files as they are now."""

    def __init__(self, root):
        self.root = Path(root)
        self.newline = {}
        self.lines = {name: self._read(name) for name in (BACKLOG, CHANGELOG)}
        self.was = {name: list(lines) for name, lines in self.lines.items()}

    def _read(self, name):
        with open(self.root / name, encoding='utf-8', newline='') as f:
            text = f.read()
        self.newline[name] = '\r\n' if '\r\n' in text else '\n'
        return text.replace('\r\n', '\n').split('\n')

    def next_id(self):
        numbers = [int(n) for lines in self.lines.values() for line in lines for n in re.findall(r'\bID-(\d+)', line)]
        return f'ID-{max(numbers) + 1}'

    def where(self, item_id):
        """The file [item_id] is an item of."""
        for name, lines in self.lines.items():
            if item_range(lines, item_id):
                return name
        raise Refused(f'{item_id} is not an item in {BACKLOG} or {CHANGELOG}')

    def write(self):
        """Writes what changed and reads it back. The names of the files written."""
        written = []
        for name, lines in self.lines.items():
            if lines == self.was[name]:
                continue
            text = self.newline[name].join(lines)
            with open(self.root / name, 'w', encoding='utf-8', newline='') as f:
                f.write(text)
            with open(self.root / name, encoding='utf-8', newline='') as f:
                if f.read() != text:
                    raise Refused(f'{name} does not read back as it was written')
            written.append(name)
        return written


def add(records, section, prefix, title, known=None, dod=None, plan=None, now=None, top=False, after=None):
    if prefix not in PREFIXES:
        raise Refused(f'{prefix} is not a prefix code (CHANGE-PROCESS.md section 2)')
    if dod and not known:
        raise Refused('a DoD: needs a Known: line: what is already recorded on it, or "nothing recorded" after searching (ID-854)')
    item_id = records.next_id()
    item = [f'- {item_id} {prefix}: {checked("the first line", title)}']
    for name, text in (('Known', known), ('DoD', dod)):
        if text:
            item.append(f'  - {name}: {checked(name + ":", text)}')
    if plan:
        if not (records.root / '.claude' / 'plans' / plan).is_file():
            raise Refused(f'there is no plan file .claude/plans/{plan}: write it first')
        item.append(f'  - Plan: [{plan}](.claude/plans/{plan})')
    if now:
        item.append(f'  - Now: {checked("Now:", now)}')
    name = CHANGELOG if section == BLOCK else BACKLOG
    records.lines[name] = placed(records.lines[name], section, item, top, after)
    return item_id


def move(records, item_id, section, top=False, after=None):
    source = records.where(item_id)
    if source == CHANGELOG:
        raise Refused(f'{item_id} is in {CHANGELOG}, where work that is built stays: track what is left with a new item')
    if after == item_id:
        raise Refused(f'{item_id} cannot go after itself')
    records.lines[source], item = without(records.lines[source], item_id)
    target = CHANGELOG if section == BLOCK else BACKLOG
    records.lines[target] = placed(records.lines[target], section, item, top, after)


def set_now(records, item_id, text):
    name = records.where(item_id)
    lines = records.lines[name]
    start, end = item_range(lines, item_id)
    item = [line for line in lines[start:end] if not line.startswith('  - Now: ')]
    records.lines[name] = lines[:start] + item + [f'  - Now: {checked("Now:", text)}'] + lines[end:]


def finish(records, item_id, text, remainder=None, today=None):
    """Closes [item_id], or marks it partly done with [remainder], at the bottom of the block unless it is there already."""
    today = today or datetime.date.today().isoformat()
    text = checked('the evidence', text)
    if remainder:
        records.where(remainder)
        if remainder == item_id:
            raise Refused(f'{item_id} cannot be its own remainder')
        text = checked('the line', f'{text.rstrip(".")}. Remainder: {remainder}.')
        line = f'  - Partly done {today}: {text}'
    else:
        line = f'  - Closed {today}: {text}'
    if records.where(item_id) == BACKLOG:
        move(records, item_id, BLOCK)
    lines = records.lines[CHANGELOG]
    start, end = item_range(lines, item_id)
    first, stop = section_range(lines, BLOCK)
    if not first <= start < stop:
        raise Refused(f'{item_id} is in a released block, which is never edited')
    if any(re.match(r'  - (Closed|Partly done) ', kept) for kept in lines[start:end]):
        raise Refused(f'{item_id} already has a closing line')
    item = [kept for kept in lines[start:end] if not kept.startswith('  - Now: ')]
    records.lines[CHANGELOG] = lines[:start] + item + [line] + lines[end:]


def open_items(records):
    """Each item of Current Release and Blocked with where it stands, one line each."""
    out = []
    lines = records.lines[BACKLOG]
    for section in ('current', 'blocked'):
        start, end = section_range(lines, section)
        for line in lines[start:end]:
            m = ITEM.match(line)
            if not m:
                continue
            first, last = item_range(lines, m.group(1))
            now = next((k[len('  - Now: '):] for k in lines[first:last] if k.startswith('  - Now: ')), 'no Now: line')
            out.append(f'{m.group(1)} ({section}): {now}')
    return out


def parser():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest='command', required=True)
    places = [*SECTIONS, BLOCK]

    def place(s):
        s.add_argument('--to', required=True, choices=places)
        g = s.add_mutually_exclusive_group()
        g.add_argument('--top', action='store_true')
        g.add_argument('--after')

    a = sub.add_parser('add')
    place(a)
    a.add_argument('--type', required=True)
    a.add_argument('--title', required=True)
    for name in ('known', 'dod', 'plan', 'now'):
        a.add_argument(f'--{name}')
    m = sub.add_parser('move')
    m.add_argument('id')
    place(m)
    for name in ('now', 'close', 'partly'):
        s = sub.add_parser(name)
        s.add_argument('id')
        s.add_argument('text')
        if name == 'partly':
            s.add_argument('--remainder', required=True)
    sub.add_parser('open')
    return p


def run(argv, root=ROOT):
    args = parser().parse_args(argv)
    records = Records(root)
    if args.command == 'open':
        print('\n'.join(open_items(records)) or 'no open items')
        return 0
    item_id = getattr(args, 'id', None)
    if args.command == 'add':
        item_id = add(records, args.to, args.type, args.title, args.known, args.dod, args.plan, args.now, args.top, args.after)
    elif args.command == 'move':
        move(records, item_id, args.to, args.top, args.after)
    elif args.command == 'now':
        set_now(records, item_id, args.text)
    else:
        finish(records, item_id, args.text, getattr(args, 'remainder', None))
    written = records.write()
    after = Records(root)
    name = after.where(item_id)
    start, end = item_range(after.lines[name], item_id)
    print(f'read back from {name} (written: {", ".join(written) or "nothing, it was so already"}):')
    print('\n'.join(after.lines[name][start:end]))
    warning = count_warning(getattr(args, 'text', None) or getattr(args, 'now', None))
    if warning:
        print(warning)
    return 0


if __name__ == '__main__':
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8')
    try:
        sys.exit(run(sys.argv[1:]))
    except Refused as why:
        print(f'refused, and nothing was written: {why}', file=sys.stderr)
        sys.exit(1)
