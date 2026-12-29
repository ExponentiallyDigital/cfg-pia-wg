#!/bin/sh
# command-lib.sh - what a command runs, apart from what it only names (ID-1310). Sourced by the hooks that judge a command
# (check-read-back.sh, check-bash-rules.sh, check-docs-read.sh and check-records-current.sh), never run.
#
# Those hooks looked for a script's name, or for words such as a commit, anywhere in the command. So `cat` of a script was
# refused as if it had been run (2026-12-28 and 2026-12-29), and a search for the words of a commit counted as one.

# Prints each command on stdin without the parts that only show, search, list or copy something. Commands are separated by
# the character \036. A part stays when it isn't sure: one with a $( ) or a backtick in it, one piped into anything that
# isn't such a command itself, and the whole of a command that has a heredoc or a quote that never closes.
commands_run() {
  awk '
    BEGIN { RS = "\036"; SQ = "\047"; DQ = "\"" }
    # Whether a part, by its first word, only shows, searches, lists or copies.
    function harmless(part,    p, w, rest) {
      p = part
      while (match(p, /^([ \t\r\n({!]+|(then|do|else)[ \t\n]+|[A-Za-z_][A-Za-z0-9_]*=[^ \t\n"\047$`]*[ \t]+)/)) p = substr(p, RLENGTH + 1)
      if (p ~ /\$\(|`|<\(/) return 0
      w = p; sub(/[ \t\r\n].*$/, "", w)
      rest = substr(p, length(w) + 1)
      if (w == "") return 1
      if (w == "sed") return rest !~ /[ \t]-[A-Za-z]*i|--in-place/
      if (w == "awk") return rest !~ /system/
      if (w == "git") return rest ~ /^[ \t]+(grep|log|show|diff|blame|ls-files|status)([ \t]|$)/
      return w ~ /^(cat|grep|egrep|fgrep|rg|head|tail|less|wc|echo|printf|ls|stat|diff|cmp|file|sort|uniq|cut|tr|jq|test|\[|cp|mv|chmod|shellcheck|md5sum|sha256sum|Get-Content|Select-String|Test-Path|Write-Output|Write-Host)$/
    }
    # Adds the pipeline collected so far, or " : " in its place when every part of it is harmless, so that what stands
    # beside it still reads as before.
    function flush(sep,    i, all) {
      all = 1
      for (i = 1; i <= n; i++) if (!harmless(piece[i])) all = 0
      if (all && piece[1] ~ /[^ \t\r\n]/) out = out " : "
      for (i = 1; i <= n; i++) if (!all) out = out piece[i] (i < n ? "|" : "")
      out = out sep
      n = 0
    }
    {
      if ($0 ~ /<</) { printf "%s\n", $0; next }
      out = ""; n = 0; cur = ""; q = ""; len = length($0)
      for (i = 1; i <= len; i++) {
        c = substr($0, i, 1)
        if (q == SQ) { cur = cur c; if (c == SQ) q = ""; continue }
        if (c == "\\") { cur = cur c substr($0, i + 1, 1); i++; continue }
        if (q == DQ) { cur = cur c; if (c == DQ) q = ""; continue }
        if (c == SQ || c == DQ) { q = c; cur = cur c; continue }
        if (c == "#" && (i == 1 || substr($0, i - 1, 1) ~ /[ \t\n;]/)) {
          while (i < len && substr($0, i + 1, 1) != "\n") i++
          continue
        }
        if (c == "|" && substr($0, i + 1, 1) != "|" && substr($0, i - 1, 1) != "|") { piece[++n] = cur; cur = ""; continue }
        # The & of 2>&1 and &> separates nothing.
        if (c == "&" && (substr($0, i - 1, 1) == ">" || substr($0, i + 1, 1) == ">")) { cur = cur c; continue }
        if (c == ";" || c == "&" || c == "|" || c == "\n") { piece[++n] = cur; cur = ""; flush(c); continue }
        cur = cur c
      }
      if (q != "") { printf "%s\n", $0; next }
      piece[++n] = cur; flush("")
      printf "%s\n", out
    }
  '
}

# Prints the first job on stdin whose result would be lost, or nothing (ID-1333). A command's own result is that of its last
# part, so a job followed by a semicolon, a new line, a pipe, an & or || says nothing when it fails. After && it does.
# What only shows, waits or sets something up is no job. A command that hands its result on (exit $...), that stops at the
# first failure (set -e, with pipefail for a pipe), or that has a heredoc isn't judged.
lost_result() {
  awk '
    BEGIN { RS = "\036"; SQ = "\047"; DQ = "\"" }
    function job(part,    p, w) {
      p = part
      while (match(p, /^([ \t\r\n({!]+|(then|do|else|if|while|until)[ \t\n]+|[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|\047[^\047]*\047|[^ \t\n"\047]*)([ \t]+|$))/)) p = substr(p, RLENGTH + 1)
      w = p; sub(/[ \t\r\n)].*$/, "", w)
      if (w == "" || w ~ /^#/) return ""
      if (w ~ /^(cat|grep|egrep|fgrep|rg|head|tail|less|wc|echo|printf|ls|stat|diff|cmp|file|sort|uniq|cut|tr|jq|sed|awk|date|test|\[|\[\[|true|false|:|cd|pwd|export|set|unset|local|read|sleep|wait|mkdir|touch|rm|source|\.|trap|for|case|esac|do|done|then|fi|else|in|exit|return|break|continue|\}|\)|time)$/) return ""
      return substr(p, 1, 60)
    }
    {
      if ($0 ~ /<</ || $0 ~ /(^|[;&|\n{(])[ \t]*exit[ \t]+"?\$/) next
      stops = $0 ~ /(^|[;\n \t])set[ \t]+-[a-z]*e/; pipes = stops && $0 ~ /pipefail/
      n = 0; cur = ""; q = ""; len = length($0)
      for (i = 1; i <= len; i++) {
        c = substr($0, i, 1); two = substr($0, i, 2)
        if (q == SQ) { cur = cur c; if (c == SQ) q = ""; continue }
        if (c == "\\") { cur = cur c substr($0, i + 1, 1); i++; continue }
        if (q == DQ) { cur = cur c; if (c == DQ) q = ""; continue }
        if (c == SQ || c == DQ) { q = c; cur = cur c; continue }
        if (c == "#" && (i == 1 || substr($0, i - 1, 1) ~ /[ \t\n;]/)) { while (i < len && substr($0, i + 1, 1) != "\n") i++; continue }
        if (two == "&&" || two == "||") { part[++n] = cur; after[n] = two; cur = ""; i++; continue }
        if (c == "&" && (substr($0, i - 1, 1) == ">" || substr($0, i + 1, 1) == ">")) { cur = cur c; continue }
        if (c == ";" || c == "&" || c == "|" || c == "\n") { part[++n] = cur; after[n] = c; cur = ""; continue }
        cur = cur c
      }
      part[++n] = cur; after[n] = ""
      while (n > 1 && part[n] ~ /^[ \t\r\n]*$/ && after[n - 1] ~ /^[;\n]$/) { n--; after[n] = "" }
      for (i = 1; i < n; i++) {
        what = job(part[i])
        if (what == "") continue
        # Its result goes on through each && to the end, or as far as something that drops it.
        for (j = i; j < n; j++) {
          if (after[j] == "&&") continue
          if (after[j] == "||" && part[j + 1] ~ /^[ \t]*(exit|return)([ \t]|$)/) break
          if (after[j] == "|" ? pipes : stops && after[j] != "&") break
          print what; exit
        }
      }
    }
  '
}
