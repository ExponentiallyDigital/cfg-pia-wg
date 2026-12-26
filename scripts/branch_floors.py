#!/usr/bin/env python3
"""The guard and watchdog files each keep their branch coverage (ID-719).

  python scripts/branch_floors.py [coverage/lcov.info]

Reads the branch records `flutter test --coverage --branch-coverage` writes, and fails when a file below is under its
figure, or has no records at all. The figures are floors: raise one when its file's coverage rises, and lower one only
with a reason in the change. A file with no branch data is a failure, never a pass, so a run without --branch-coverage
can't look clean.
"""
import sys

# The files a pinned device's safety rests on, and the percentage of their branches the tests must take.
FLOORS = {
    'lib/fail_closed_guard.dart': 97,  # 98.3 on 2026-12-26
    'lib/merlin_guard.dart': 80,  # 83.3, of only 18 branches
    'lib/router_watchdog.dart': 93,  # 94.5
}


def branch_percentages(lcov_text):
    """{path: (taken, found)} from an lcov file's BRDA records, paths with forward slashes."""
    totals, path = {}, None
    for line in lcov_text.splitlines():
        if line.startswith('SF:'):
            path = line[3:].strip().replace('\\', '/')
            path = path[path.rfind('lib/'):] if 'lib/' in path else path
        elif line.startswith('BRDA:') and path:
            taken, found = totals.get(path, (0, 0))
            hit = line.rsplit(',', 1)[1].strip() not in ('0', '-')
            totals[path] = (taken + hit, found + 1)
    return totals


def check(lcov_text, floors):
    """(lines to print, how many files failed)."""
    totals = branch_percentages(lcov_text)
    lines, failed = [], 0
    for path, floor in floors.items():
        taken, found = totals.get(path, (0, 0))
        percent = 100 * taken / found if found else 0.0
        ok = found > 0 and percent >= floor
        failed += not ok
        lines.append(f"{'ok:  ' if ok else 'FAIL:'} {path}: {percent:.1f}% of {found} branches, floor {floor}%"
                     + ('' if found else ' (no branch data: run flutter test --coverage --branch-coverage)'))
    return lines, failed


def main(argv):
    path = argv[1] if len(argv) > 1 else 'coverage/lcov.info'
    with open(path, encoding='utf-8') as f:
        lines, failed = check(f.read(), FLOORS)
    print('\n'.join(lines))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
