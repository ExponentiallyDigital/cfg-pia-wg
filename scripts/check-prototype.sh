#!/bin/sh
# check-prototype.sh - runs the five code rules on a prototype's Dart files, before it is shown for approval (ID-1254).
#
#   sh scripts/check-prototype.sh FILE_OR_FOLDER...
#
# The rules are complexity, parameters, repeated text, nested ternaries and duplicated code: the same checks the full test makes
# on lib/. A file with the name of one in lib/ is read as its new version. Run from the project's folder. Exits 1 on a breach.

[ -f pubspec.yaml ] && [ -d lib ] || { echo "STOP: run this from the project's folder."; exit 2; }
[ $# -gt 0 ] || { echo "Usage: sh scripts/check-prototype.sh FILE_OR_FOLDER..."; exit 2; }

files=""
for given in "$@"; do
    [ -e "$given" ] || { echo "STOP: $given does not exist."; exit 2; }
    found=$(find "$given" -type f -name '*.dart')
    [ -n "$found" ] || { echo "STOP: $given has no Dart file."; exit 2; }
    # Dart on Windows can't open Git Bash's /c/... paths.
    command -v cygpath >/dev/null 2>&1 && found=$(printf '%s\n' "$found" | cygpath -m -f -)
    files="$files$found
"
done

echo "Checking:"
printf '%s' "$files"
PROTOTYPE_FILES="$files" flutter test --no-pub test/support/prototype_rules.dart
