#!/usr/bin/env python3
"""How long the stores take with a release, kept in scripts/ci-data/store-review-times.csv (ID-1312).

  python scripts/store_review_times.py             the average, minimum and maximum for each store
  python scripts/store_review_times.py add --store "App Store" --version 0.8.265 --build 635
         --submitted 2026-12-28T11:46Z --available "29 Dec 2026, 10:24 am AEDT" [--at-most] [--source "..."] [--replace]

--submitted is when the release went to the store: the promotion's "sent to App Review" line for the App Store, its
"promoted from beta to production" line for Google Play, and for TestFlight the end of the release run's "Upload to
TestFlight" step. --available is the time of the email that Andrew got from the store, which counts as the time it was
approved, for every store and track (Andrew, 2026-12-31). It can differ a little from the real one. A time carries its
zone: AEDT, AEST, PST, PDT, GMT, UTC or Z, or the long Pacific names Apple writes. The file holds UTC, to the minute.

--at-most is for a release known only to have been available by that time. It is kept and shown, and left out of the
figures. TestFlight's rows are how soon an internal tester has a build, which waits for no review.
"""
import argparse
import csv
import io
import re
import sys
from datetime import datetime, timedelta
from pathlib import Path

import patient_save

DATA = Path(__file__).with_name('ci-data') / 'store-review-times.csv'
FIELDS = ['store', 'version', 'build', 'submitted_utc', 'available_utc', 'minutes', 'certainty', 'source']
STORES = ('App Store', 'Google Play', 'TestFlight')
EXACT, AT_MOST = 'exact', 'at most'
ZONES = {'AEDT': 11, 'AEST': 10, 'PST': -8, 'PDT': -7, 'GMT': 0, 'UTC': 0, 'Z': 0}
SHAPES = ('%Y-%m-%dT%H:%M', '%Y-%m-%d %H:%M', '%d %b %Y %H:%M', '%d %b %Y %I:%M %p', '%b %d %Y %H:%M', '%b %d %Y %I:%M %p')
STAMP = '%Y-%m-%dT%H:%MZ'


def utc(said):
    """The time [said], with its zone, in UTC. A time with no zone, or one that can't be right, is refused."""
    text = said.strip()
    for name, short in (('Pacific Standard Time', 'PST'), ('Pacific Daylight Time', 'PDT')):
        text = re.sub(name, short, text, flags=re.I)
    zoned = re.fullmatch(r'(.*?\d(?:\s*[ap]m)?)\s*(' + '|'.join(ZONES) + ')', text, flags=re.I)
    if not zoned:
        raise ValueError(f'"{said}" names no time zone: end it with one of {", ".join(ZONES)}')
    zone = zoned[2].upper()
    plain = ' '.join(re.sub(r',|\bat\b', ' ', zoned[1]).split())
    plain = re.sub(r'(\d)([ap]m)$', r'\1 \2', plain, flags=re.I)
    for shape in SHAPES:
        try:
            local = datetime.strptime(plain, shape)
            break
        except ValueError:
            continue
    else:
        raise ValueError(f'"{said}" is not a date and time this reads, such as "29 Dec 2026, 10:24 am AEDT"')
    if zone == 'AEST' and local.month in (11, 12, 1, 2, 3):
        raise ValueError(f'"{said}": Melbourne is on AEDT on that date, so check which was meant')
    return local - timedelta(hours=ZONES[zone])


def make_row(store, version, build, submitted, available, at_most=False, source=''):
    start, end = utc(submitted), utc(available)
    if end < start:
        raise ValueError(f'{store} {version}: available {end:{STAMP}} is before it was submitted, {start:{STAMP}}')
    return {
        'store': store, 'version': version, 'build': str(build), 'submitted_utc': start.strftime(STAMP),
        'available_utc': end.strftime(STAMP), 'minutes': str(int((end - start).total_seconds()) // 60),
        'certainty': AT_MOST if at_most else EXACT, 'source': source,
    }


def read(path):
    if not path.exists():
        return []
    with path.open(encoding='utf-8', newline='') as f:
        return list(csv.DictReader(f))


def write(path, rows):
    rows = sorted(rows, key=lambda r: (STORES.index(r['store']), r['submitted_utc']))
    out = io.StringIO()
    w = csv.DictWriter(out, FIELDS, lineterminator='\n')
    w.writeheader()
    w.writerows(rows)
    patient_save.patiently(lambda: path.write_text(out.getvalue(), encoding='utf-8', newline='\n'))
    if path.read_text(encoding='utf-8') != out.getvalue() or read(path) != rows:
        raise OSError(f'{path} does not read back as it was written')


def add(path, row, replace=False):
    rows = read(path)
    same = [r for r in rows if (r['store'], r['version']) == (row['store'], row['version'])]
    if same and not replace:
        raise ValueError(f"{row['store']} {row['version']} is already there: {same[0]['available_utc']}, {same[0]['certainty']}. "
                         'Use --replace to correct it')
    write(path, [r for r in rows if r not in same] + [row])


def spell(minutes):
    whole = round(minutes)
    return f'{whole // 60} h {whole % 60:02d} min' if whole >= 60 else f'{whole} min'


def report(rows):
    lines = []
    for store in STORES:
        exact = [(int(r['minutes']), r['version']) for r in rows if r['store'] == store and r['certainty'] == EXACT]
        if exact:
            low, high = min(exact), max(exact)
            mean = sum(m for m, _ in exact) / len(exact)
            lines.append(f'{store}: average {spell(mean)}, minimum {spell(low[0])} ({low[1]}), '
                         f'maximum {spell(high[0])} ({high[1]}), from {len(exact)}')
        for r in rows:
            if r['store'] == store and r['certainty'] == AT_MOST:
                lines.append(f"  left out: {r['version']}, at most {spell(int(r['minutes']))}")
    return '\n'.join(lines)


def main(argv=None, path=DATA):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest='what')
    a = sub.add_parser('add')
    a.add_argument('--store', required=True, choices=STORES)
    for name in ('--version', '--submitted', '--available'):
        a.add_argument(name, required=True)
    a.add_argument('--build', required=True, type=int)
    a.add_argument('--source', default='')
    a.add_argument('--at-most', action='store_true')
    a.add_argument('--replace', action='store_true')
    args = p.parse_args(argv)
    if args.what == 'add':
        try:
            row = make_row(args.store, args.version, args.build, args.submitted, args.available, args.at_most, args.source)
            add(path, row, args.replace)
        except ValueError as e:
            print(f'refused, and nothing was written: {e}')
            return 1
        print('read back: ' + ','.join(next(r for r in read(path) if r == row).values()))
    print(report(read(path)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
