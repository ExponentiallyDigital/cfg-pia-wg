#!/usr/bin/env python3
"""Reads `snyk code test --json` output (SARIF) on stdin and prints one `rule path` line for each finding (ID-1010).

Exits 1, printing nothing, when the input is not a scan result, so that a failed scan is never read as a clean one.
"""
import json
import sys


def main():
    try:
        runs = json.load(sys.stdin)['runs']
        lines = [
            f"{result['ruleId']} {result['locations'][0]['physicalLocation']['artifactLocation']['uri']}"
            for run in runs
            for result in run['results']
        ]
    except (ValueError, KeyError, IndexError, TypeError):
        return 1
    sys.stdout.write(''.join(f'{line}\n' for line in sorted(lines)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
