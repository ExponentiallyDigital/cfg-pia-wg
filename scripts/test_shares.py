#!/usr/bin/env python3
"""Shares the Flutter tests out between jobs that run at once, and joins their coverage again (ID-1338).

  python scripts/test_shares.py files SHARE OF          the test files of one share, one on each line; SHARE counts from 1
  python scripts/test_shares.py join OUT IN [IN...]     one lcov file from the shares' own

Every *_test.dart under test/ is in exactly one share: the largest first, each to the share that has least so far. They are
shared by file, since Flutter's own --total-shards has every share build and load all of them. The quality workflow uses it.
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def shares(sizes, of):
    """[of] lists of the names in [sizes], a name to its size, as even as this simple way makes them."""
    out, weight = [[] for _ in range(of)], [0] * of
    for name in sorted(sizes, key=lambda n: (-sizes[n], n)):
        i = weight.index(min(weight))
        out[i].append(name)
        weight[i] += sizes[name]
    return [sorted(s) for s in out]


def test_files():
    return {p.relative_to(ROOT).as_posix(): p.stat().st_size for p in (ROOT / 'test').rglob('*_test.dart')}


def join(texts):
    """One lcov text from [texts]. A line or a branch taken in any of them is taken, and its counts are added up."""
    files = {}
    for text in texts:
        lines = branches = None
        for raw in text.splitlines():
            kind, _, rest = raw.strip().partition(':')
            if kind == 'SF':
                lines, branches = files.setdefault(rest, ({}, {}))
            elif kind == 'DA':
                line, hits = rest.split(',')[:2]
                lines[int(line)] = lines.get(int(line), 0) + int(hits)
            elif kind == 'BRDA':
                where, _, hits = rest.rpartition(',')
                key = tuple(int(n) if n.isdigit() else n for n in where.split(','))
                branches[key] = branches.get(key, 0) + (0 if hits == '-' else int(hits))
            elif kind not in ('LF', 'LH', 'BRF', 'BRH', 'end_of_record', ''):
                # Dropped unseen it would be missing from the figures.
                raise ValueError(f'an lcov record this does not know: {raw}')
    out = []
    for name, (lines, branches) in sorted(files.items()):
        out.append(f'SF:{name}')
        out += [f'DA:{line},{hits}' for line, hits in sorted(lines.items())]
        out += [f'BRDA:{",".join(map(str, key))},{hits}' for key, hits in sorted(branches.items())]
        out += [f'LF:{len(lines)}', f'LH:{sum(h > 0 for h in lines.values())}', 'end_of_record']
    return '\n'.join(out) + '\n'


def main(argv):
    if len(argv) == 3 and argv[0] == 'files' and 1 <= int(argv[1]) <= int(argv[2]):
        print('\n'.join(shares(test_files(), int(argv[2]))[int(argv[1]) - 1]))
    elif len(argv) >= 3 and argv[0] == 'join':
        text = join([Path(p).read_text(encoding='utf-8') for p in argv[2:]])
        Path(argv[1]).write_text(text, encoding='utf-8', newline='\n')
        print(f'{len(argv) - 2} shares joined: {text.count("SF:")} files')
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main(sys.argv[1:])
