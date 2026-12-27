#!/usr/bin/env python3
"""Runs one step of a language's translation with a low-cost model, in pieces, and checks what comes back (ID-1258).

  python scripts/language_run.py STEP FOLDER CODE [--only NUMBERS] [--at-once N]

STEP is `translate` (the English to CODE/tr), `back` (CODE/tr to English, by a reader who is given nothing else), `compare` (that
against the English, giving CODE/fix/compare.txt), `fluency` (CODE/tr alone, giving CODE/fix/fluency.txt) or `settle` (both of
those as one file of corrections, CODE/fix/all.txt, for language_units.py fix, less any that would lose a placeholder or break a
limit, and any named in CODE/fix/leave.txt, `STEP NUMBER` a line, which is where a person turns one down: a reader who has not
seen the English now and then changes what it says). FOLDER is language_units.py's. --only 5,9-12 does those pieces alone.

The model is given the brief in scripts/language_briefs, CODE/labels.md and the text, and has no tools: it can read and change
nothing. What it returns is refused unless it has every piece it was given, and asked for again up to three times. A step that
stopped part way goes on from where it was.
"""
import argparse
import concurrent.futures
import os
import re
import subprocess
import sys
import tempfile

import language_units as units_of

MODEL = 'haiku'
WORDS = 1100
BRIEFS = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'language_briefs')


def ask(system, text):
    """The model's answer, with no tools, settings, memory or saved session."""
    with tempfile.TemporaryDirectory() as empty:
        brief = os.path.join(empty, 'brief.md')
        units_of.write(brief, system)
        done = subprocess.run(['claude', '-p', '--model', MODEL, '--tools', '', '--safe-mode', '--strict-mcp-config', '--no-session-persistence',
                               '--system-prompt-file', brief], input=text, capture_output=True, encoding='utf-8', cwd=empty, timeout=600)
    if done.returncode:
        raise RuntimeError(f'the model gave no answer: {(done.stderr or done.stdout).strip()[:300]}')
    return done.stdout


def parse(answer):
    """The pieces in an answer, {number: text}: a text's lines are one text, and a fence round the whole is left out."""
    blocks = re.split(r'(?m)^@@ (\d+)[^\n]*\n?', re.sub(r'(?m)^```\w*\s*$', '', answer.replace('\r\n', '\n')))
    return {int(n): units_of.unescape(t.strip('\n')) for n, t in zip(blocks[1::2], blocks[2::2])}


def chunks(numbers, size):
    """[numbers] in groups of about WORDS words, by [size] of each."""
    out, group, words = [], [], 0
    for n in numbers:
        if group and words + size(n) > WORDS:
            out.append(group)
            group, words = [], 0
        group.append(n)
        words += size(n)
    return out + [group] if group else out


def chosen(only, last):
    if not only:
        return list(range(1, last + 1))
    out = []
    for piece in only.split(','):
        first, _, end = piece.partition('-')
        out += range(int(first), int(end or first) + 1)
    return out


class Run:
    def __init__(self, folder, code):
        self.folder, self.code, self.home = folder, code, os.path.join(folder, code)
        self.units = units_of.frozen(folder)
        with open(os.path.join(self.home, 'labels.md'), encoding='utf-8') as f:
            self.labels = f.read()
        self.tr = self.load('tr')

    def load(self, kind):
        return units_of.load_folder(os.path.join(self.home, kind))

    def brief(self, step):
        with open(os.path.join(BRIEFS, f'{step}.md'), encoding='utf-8') as f:
            return f.read()

    def rows(self, numbers, texts, names=False):
        def name(n):
            u = self.units[n - 1]
            return u.name + (f' (at most {u.limit} characters)' if u.limit else '') if names else ''
        return units_of.dump((n, name(n), texts[n]) for n in numbers)

    def english(self):
        return {n: u.text for n, u in enumerate(self.units, 1)}

    def fill(self, step, numbers, make, accept):
        """Asks for [numbers] until each has an accepted text, three times at most: ({number: text}, [those refused])."""
        got, wanted, why = {}, list(numbers), {}
        for _ in range(3):
            said = ''.join(f'{n}: {w}\n' for n, w in why.items())
            text = make(wanted) + (f'\n# Your last answer was refused for these pieces. Correct them:\n{said}' if said else '')
            answer = parse(ask(self.brief(step), text))
            why = {}
            for n in wanted:
                fault = 'it was missing' if n not in answer else accept(n, answer[n])
                if fault:
                    why[n] = fault
                else:
                    got[n] = answer[n]
            wanted = [n for n in wanted if n not in got]
            if not wanted:
                break
        return got, [(n, why[n]) for n in wanted]

    def translate(self, numbers):
        english = self.english()
        # What the app calls its buttons, and the usual length, are known only once the app's part is in.
        by_name = {self.units[n - 1].name: t for n, t in self.tr.items()}
        known, usual = units_of.app_names(self.units, by_name), units_of.usual_length(self.units, by_name)

        def accept(n, text):
            unit = self.units[n - 1]
            # Whether a name is one of the app's is known once every part is in: `check` does that.
            found = [f for f in units_of.faults(unit, text, self.code, [text]) if ', which no string' not in f] + units_of.bold(unit, text, self.code)
            mine = {unit.name: text}
            found += [d for _, d in units_of.missing_labels([unit], mine, known) + units_of.out_of_step([unit], mine, usual)]
            return '; '.join(found)
        return self.fill('translate', numbers, lambda ns: f'{self.labels}\n# The pieces to translate\n\n{self.rows(ns, english, True)}', accept)

    def back(self, numbers):
        def accept(_, text):
            return '' if text.strip() else 'it was empty'
        return self.fill('back', numbers, lambda ns: self.rows(ns, self.tr), accept)

    def corrections(self, step, numbers):
        text = f'{self.labels}\n# The translation\n\n{self.rows(numbers, self.tr)}'
        if step == 'compare':
            text += f'\n# The English it was made from\n\n{self.rows(numbers, self.english(), True)}\n# What a reader who had not seen the English says it says\n\n{self.rows(numbers, self.load("back"))}'
        answer = re.sub(r'(?m)^```\w*\s*$', '', ask(self.brief(step), text).replace('\r\n', '\n'))
        blocks, dropped = [], []
        for block in re.findall(r'(?ms)^@@ \d+.*?^===\s*$', answer):
            try:
                (n, old, new), = units_of.corrections(block)
            except (SystemExit, ValueError):
                dropped.append(block)
                continue
            # The words decide, not the number: a reader now and then writes the one of the piece beside it.
            holds = [n] if n in numbers and self.tr[n].count(old) == 1 else [m for m in numbers if old and self.tr[m].count(old) == 1]
            if len(holds) == 1 and old and old != new:
                blocks.append(re.sub(r'^@@ \d+', f'@@ {holds[0]}', block))
            else:
                dropped.append(block)
        return blocks, dropped


    def settle(self):
        """The readers' corrections put together, `compare`'s first: ({number: new text}, [what was left out, and why])."""
        new, out = {}, []
        leave = os.path.join(self.home, 'fix', 'leave.txt')
        turned_down = set()
        if os.path.exists(leave):
            with open(leave, encoding='utf-8') as f:
                turned_down = {tuple(line.split()[:2]) for line in f if line.strip()}
        for step in ('compare', 'fluency'):
            path = os.path.join(self.home, 'fix', f'{step}.txt')
            with open(path, encoding='utf-8') as f:
                wanted = units_of.corrections(f.read())
            for n, old, better in wanted:
                if (step, str(n)) in turned_down:
                    continue
                now = new.get(n, self.tr[n])
                text = now.replace(old, better)
                unit = self.units[n - 1]
                broken = set(units_of.faults(unit, text, self.code, [text])) - set(units_of.faults(unit, now, self.code, [now]))
                if now.count(old) != 1:
                    out.append(f'{n} {step}: its words are no longer there: {old[:80]}')
                elif broken:
                    out.append(f'{n} {step}: {"; ".join(broken)}')
                else:
                    new[n] = text
        return new, out


def settle(run):
    new, out = run.settle()
    path = os.path.join(run.home, 'fix', 'all.txt')

    def one_line(text):
        return text.replace('\\', '\\\\').replace('\n', '\\n')
    units_of.write(path, ''.join(f'@@ {n}\n{one_line(run.tr[n])}\n->\n{one_line(new[n])}\n===\n' for n in sorted(new)))
    print('\n'.join(out))
    print(f'{run.code} settle: {len(new)} pieces to correct in {path}, {len(out)} corrections left out')
    return 0


def write_texts(run, step, numbers, got):
    names = step == 'translate'
    kind = 'tr' if names else 'back'
    path = os.path.join(run.home, kind, f'{numbers[0]:04}.txt')
    # A repeat of some pieces can start at the number an earlier file is named for: what that holds stays.
    texts = {**(units_of.load(path) if os.path.exists(path) else {}), **got}
    units_of.write(path, units_of.dump((n, run.units[n - 1].name if names else '', texts[n]) for n in sorted(texts)))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('step', choices=['translate', 'back', 'compare', 'fluency', 'settle'])
    p.add_argument('folder')
    p.add_argument('code')
    p.add_argument('--only')
    p.add_argument('--at-once', type=int, default=6)
    args = p.parse_args()
    run = Run(args.folder, args.code)
    if args.step == 'settle':
        return settle(run)
    numbers = chosen(args.only, len(run.units))
    texts = args.step in ('translate', 'back')
    if texts:
        have = run.load('tr' if args.step == 'translate' else 'back')
        numbers = [n for n in numbers if n not in have]
    source = run.english()
    groups = chunks(numbers, lambda n: len(source[n].split()) + 2)
    problems = 0
    with concurrent.futures.ThreadPoolExecutor(args.at_once) as pool:
        work = {pool.submit(getattr(run, args.step), g) if texts else pool.submit(run.corrections, args.step, g): g for g in groups}
        results = {}
        for done in concurrent.futures.as_completed(work):
            group = work[done]
            try:
                good, bad = done.result()
            except (RuntimeError, subprocess.TimeoutExpired) as e:
                print(f'{args.code} {args.step} {group[0]}-{group[-1]}: {e}', flush=True)
                problems += 1
                continue
            if texts:
                write_texts(run, args.step, group, good)
                for n, why in bad:
                    print(f'{args.code} {args.step} {n}: still refused: {why}', flush=True)
                problems += len(bad)
            else:
                results[group[0]] = (good, bad)
    if not texts:
        for i, name in ((0, args.step), (1, f'{args.step}-dropped')):
            units_of.write(os.path.join(run.home, 'fix', f'{name}.txt'), '\n'.join(b for k in sorted(results) for b in results[k][i]) + '\n')
        print(f'{args.code} {args.step}: {sum(len(r[0]) for r in results.values())} corrections, {sum(len(r[1]) for r in results.values())} that fit no text')
    else:
        have = run.load('tr' if args.step == 'translate' else 'back')
        print(f'{args.code} {args.step}: {len(have)} of {len(run.units)} pieces read back')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    sys.exit(main())
