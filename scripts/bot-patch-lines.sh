#!/bin/sh
# bot-patch-lines.sh - reads a diff on stdin and names every changed line a weekly update has no business changing.
#
# open-bot-pr.sh checks which files a proposal touches; this checks what it does to them (ID-1170). The proposal is
# written by a job that has just run new upstream code, so a line that runs something, points a download somewhere else
# or drops a check must not reach a pull request unnoticed. Every added and removed line must have one of the shapes the
# real update gives that file. THIRD-PARTY-NOTICES.md is text nothing runs, and is not read.
#
# Usage: git diff -U0 ... | sh scripts/bot-patch-lines.sh
# Exit 0: every line has a known shape. Exit 1: the others are printed, as `file: line`.

awk -v q="'" '
  BEGIN { bad = 0; v = "[0-9]+([.][0-9]+)*" }
  /^diff --git / { file = ""; hunk = 0; next }
  # Headers are read only before a hunk begins: a changed line can look like one.
  !hunk && /^--- a\// { file = substr($0, 7); sub(/\r$/, "", file); next }
  !hunk && /^[+][+][+] / { next }
  /^@@/ { hunk = 1; next }
  !hunk || !/^[+-]/ { next }
  {
    line = substr($0, 2); sub(/\r$/, "", line)
    if (file == "THIRD-PARTY-NOTICES.md" || line == "") next
    ok = 0
    if (file == "pubspec.yaml")
      ok = line ~ ("^  flutter: " v "$")
    else if (file == "pubspec.lock")
      ok = line ~ /^(packages|sdks):$/ ||
           line ~ /^  [a-z0-9_]+:$/ ||
           line ~ /^    dependency: (transitive|"direct main"|"direct dev"|"direct overridden")$/ ||
           line ~ /^    description:( flutter)?$/ ||
           line ~ /^      name: [a-z0-9_]+$/ ||
           line ~ /^      sha256: "?[0-9a-f]+"?$/ ||
           line == "      url: \"https://pub.dev\"" ||
           line ~ /^    source: (hosted|sdk)$/ ||
           line ~ /^    version: "[0-9A-Za-z.+-]+"$/ ||
           line ~ /^  (dart|flutter): "[<>=^0-9A-Za-z. +-]+"$/
    else if (file ~ /[.]lockfile$/)
      ok = line ~ /^#/ || line ~ /^empty=[A-Za-z0-9_,-]*$/ || line ~ /^[A-Za-z0-9_.-]+:[A-Za-z0-9_.-]+:[A-Za-z0-9_.+-]+=[A-Za-z0-9_,-]+$/
    else if (file ~ /^ios\/.*\/Package[.]resolved$/)
      # Only the commit and version of a pin: which packages there are, and where they come from, never changes here (ID-1298).
      ok = (line ~ /^        "revision" : "[0-9a-f]+",$/ && length(line) == 64) || line ~ ("^        \"version\" : \"" v "\"$")
    else if (file == "android/gradle/wrapper/gradle-wrapper.properties")
      ok = line ~ /^distributionSha256Sum=[0-9a-f]+$/ ||
           line ~ ("^distributionUrl=https\\\\://services[.]gradle[.]org/distributions/gradle-" v "-(all|bin)[.]zip$")
    else if (file == "android/settings.gradle.kts")
      ok = line ~ ("^ *id[(]\"(com[.]android[.]application|org[.]jetbrains[.]kotlin[.]android)\"[)] version \"" v "\" apply false$")
    else if (file == "tool/android_tools.dart")
      ok = line ~ ("^const String kCodeqlKotlinMax = " q v q ";$")
    else if (file == "lib/binary_installer.dart")
      ok = line ~ ("^ +version: " q "v?" v q ",$") ||
           line ~ ("^ +url: " q "https://github[.]com/(jqlang/jq|muquit/mailsend-go)/releases/download/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+" q ",$") ||
           line ~ ("^ +sha256: " q "[0-9a-f]+" q ",$") ||
           line ~ /^ +bytes: [0-9]+,$/ ||
           line ~ ("^ +memberName: " q "mailsend-go-[A-Za-z0-9._-]+" q ",$")
    if (!ok) { print file ": " line; bad = 1 }
  }
  END { exit bad }
'
