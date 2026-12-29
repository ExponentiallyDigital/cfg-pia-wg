#!/bin/sh
# check-read-back.sh - nothing is reported as saved or updated until it has been read back (ID-1129).
#
# CONTEXT.md section 1 has long said that nothing is reported as done unless the real state was read back. On 2026-12-24
# a key was reported "saved" without reading the file, and the same night several editing scripts printed "updated" for
# having reached that line. Section 1.1 says a rule broken again moves up a rung, to a check.
#
# Called by a Claude Code PreToolUse hook on Bash and PowerShell (.claude/settings.json) as `pre`, with the tool call's
# JSON on stdin. It reads the command, and every script file the command runs that git does not track (a throwaway
# script; the project's own are read and tested as code). It denies, with the reason, one that writes a file, reports
# that something was saved, written, stored or updated, and reads nothing after its last write.
#
# It sees text, not behaviour, so it is a net: the rule is still to print what was read.
#
# Output is the hook's JSON on stdout, or nothing. It always exits 0, and allows when jq or the command is missing, so a
# fault here never stops work.
[ "$1" = "pre" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

# shellcheck disable=SC1091 # command-lib.sh, checked as a file of its own
. "$(cd "$(dirname "$0")" && pwd)/command-lib.sh"
input=$(cat)
command=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null | tr -d '\r')
[ -n "$command" ] || exit 0
tool=$(printf '%s' "$input" | jq -r '.tool_name // empty' 2>/dev/null | tr -d '\r')

# Succeeds when the code on stdin writes, reports success, and reads nothing from its last write on. $1: py, sh or ps.
unread() {
  awk -v lang="$1" '
    function py_open(line, writing,    n, parts, i, mode) {
      n = split(line, parts, "open\\(")
      for (i = 2; i <= n; i++) {
        mode = parts[i] ~ /,[ \t]*(mode[ \t]*=[ \t]*)?["\047][waxr]?b?[+]?[wax]/ || parts[i] ~ /,[ \t]*(mode[ \t]*=[ \t]*)?["\047][wax]/
        if (mode == writing) return 1
      }
      return 0
    }
    {
      l = $0
      sub(/^[ \t]*#.*/, "", l)
      low = tolower(l)
      writes = 0; reads = 0
      if (lang == "py") {
        writes = py_open(l, 1) || l ~ /\.write_(text|bytes)\(|json\.dump\(/
        reads = py_open(l, 0) || l ~ /\.read(_text|_bytes|lines)?\(|json\.load\(/
        if (low ~ /print\(.*(saved|written|wrote|updated|stored)/) reports = 1
      } else {
        bare = l
        gsub(/[0-9&]?>>?[ \t]*\/dev\/null|[0-9]>&[0-9]|>&[0-9]|[0-9]>>?[ \t]*\$null|>[ \t]*\$null/, "", bare)
        # A ">" or "->" inside quotes is text, not a redirect.
        gsub(/"[^"$]*"|\047[^\047]*\047/, "Q", bare)
        writes = bare ~ /(^|[^-=<>])>>?[ \t]*[A-Za-z0-9_."$\/~{Q]/ || bare ~ /(Set-Content|Add-Content|Out-File)/
        reads = bare ~ /(^|[ \t;&|(])(cat|grep|wc|head|tail|cmp|diff|md5sum|sha256sum|stat|jq|Get-Content|Select-String)([ \t]|$)/ || bare ~ /sed[ \t]+-n|\[[ \t]+-s[ \t]|test[ \t]+-s/
        if (low ~ /(echo|printf|write-host|write-output)[^;|&]*(saved|written|wrote|updated|stored)/) reports = 1
      }
      if (writes) last_write = NR
      if (reads) last_read = NR
    }
    END { exit !(reports && last_write && last_read < last_write) }
  '
}

deny() {
  reason="$1 writes a file and then says it was saved, written, stored or updated without reading it back. Read the file after the last write and print from what was read, or drop the claim. (CONTEXT.md section 1, ID-1129)"
  jq -nc --arg reason "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}

case "$tool" in PowerShell) lang="ps" ;; *) lang="sh" ;; esac
printf '%s\n' "$command" | unread "$lang" && deny "This command"
case "$command" in
  *python*" -c"*) printf '%s\n' "$command" | unread py && deny "This inline Python" ;;
esac

# The script files the command runs. One it only displays, searches or copies is not judged (ID-1310).
for word in $(printf '%s' "$command" | commands_run | tr -s ' \t\n;&|()<>"'"'" '\n' | grep -E '\.(py|sh|ps1)$'); do
  file=$(printf '%s' "$word" | tr '\\' '/')
  [ -f "$file" ] || continue
  git ls-files --error-unmatch -- "$file" >/dev/null 2>&1 && continue
  case "$file" in *.py) kind="py" ;; *.ps1) kind="ps" ;; *) kind="sh" ;; esac
  unread "$kind" <"$file" && deny "The script $word"
done
exit 0
