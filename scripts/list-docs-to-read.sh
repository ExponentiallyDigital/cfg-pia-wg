#!/bin/sh
# list-docs-to-read.sh - straight after a memory summary, names what to read before anything is edited (ID-1215).
#
# check-docs-read.sh, check-process-read.sh and check-house-style-read.sh refuse an edit or a commit until their file has
# been read since the last compaction. Claude found out from the refusal, 26 times from 19 to 26 December 2026, and once
# (2026-12-26) six files were refused and the links to them written anyway.
#
# A Claude Code SessionStart hook with the matcher `compact` (.claude/settings.json), which runs after a compaction and
# whose plain output is put in Claude's context (https://code.claude.com/docs/en/hooks, read 2026-12-27). The line
# numbers are worked out from the files as they are, the way those three hooks work them out. It always exits 0.
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root" || exit 0

context=.claude/CONTEXT.md
[ -f "$context" ] || exit 0
end=$(grep -n '^### Conventions in force' "$context" | head -1 | cut -d: -f1)
[ -n "$end" ] || exit 0

echo "The conversation was just summarised, so what was read before it no longer counts. Read these with the Read tool now, before the first edit or commit, or the hooks refuse it:"
echo "- $context, lines 1 to $((end - 1)): before any Edit, Write, commit or push."
[ -f CHANGE-PROCESS.md ] && echo "- CHANGE-PROCESS.md, all of it: before CHANGELOG.md or BACKLOG.md is changed, and before a commit."
if [ -f ARCHITECTURE.md ]; then
  first=$(grep -n '^## 13\. ' ARCHITECTURE.md | head -1 | cut -d: -f1)
  if [ -n "$first" ]; then
    last=$(awk -v s="$first" 'NR > s && /^## / { print NR - 1; f = 1; exit } END { if (!f) print NR }' ARCHITECTURE.md)
    echo "- ARCHITECTURE.md, lines $first to $last (house style): only before a screen, widget or colour file is changed."
  fi
fi
echo "Then check the work in the summary against those rules, and run: python scripts/work_item.py open"
exit 0
