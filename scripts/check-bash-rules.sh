#!/bin/sh
# check-bash-rules.sh - makes the working rules of CLAUDE.md impossible to skip (ID-691).
#
# Andrew's review of 2026-11-23 found rules that were in files and still broken: a release plan that left out
# the play block, a push to CI before the full tests had run, Dart and Python in bash heredocs that collapsed
# their escapes, and requests answered by assuming. A rule in a file only works if it is applied every time, so
# the ones a machine can see are checked here, by three Claude Code hooks (.claude/settings.json):
#
#   pre     PreToolUse on Bash. Denies, with the reason, a command that
#             - puts Dart, Python or another language's code in a heredoc (write the file with the Write tool);
#             - sends the router a tool its BusyBox lacks, `sh` for /bin/sh, or curl to an address (ID-855), or reaches
#               it any other way than scripts/router.sh (ID-1216);
#             - watches a run with `gh run watch` or `gh pr checks --watch` (ID-1210);
#             - hands Python a Git Bash path it can't open (ID-1218);
#             - is `git commit` while CHANGELOG's top block still reads "in progress", has no ```play fence, or
#               differs from the commit subject (CHANGE-PROCESS.md section 8, steps 1 and 2);
#             - is `git commit`, a branch `git push` or `gh workflow run release.yml` while a file has changed
#               since the last full test run that passed started (scripts/full-test.sh records it), or since `flutter analyze --fatal-infos` over the whole
#               project last showed no issue, which is what CI runs (build 602's pull request failed on one info).
#             - is `git commit` with a change under ios/ or to the packages (pubspec.lock, or pubspec.yaml beyond its
#               version line) that the iPhone tests have not been recorded for, or with a screen or widget change beside
#               one in ios/ and no recorded Simulator run (scripts/ios-tests.sh, ID-1106, ID-1251);
#             - runs watch-pr.sh or drive-release.sh in the background or into a file, where nobody reads it (ID-1252);
#             - runs a job in the background with something after it that hides its result (ID-1333);
#             - is `git commit` while a GitHub job that has begun to fail has no cause written down (ID-1344);
#           A commit whose subject starts "throwaway:" is exempt from the section 8 checks, and a push of a
#           tag, or a deletion, from the test check, since neither carries new code.
#   post    PostToolUse on Bash. Records `.claude/analyze-passed` when `flutter analyze --fatal-infos` (no path)
#           prints "No issues found!", which is what `pre` compares file times with. The tests' record is not made
#           here: output doesn't say when a run started, and a background run's is never seen (ID-1107).
#   prompt  UserPromptSubmit. Puts the rules that no machine can see in front of Claude with every request.
#
# Output is the hook's JSON on stdout, or nothing. It always exits 0, so a fault here never stops work:
# without jq, or outside a repository, it checks nothing.
mode="$1"
input=$(cat)

command -v jq > /dev/null 2>&1 || exit 0

deny() {
  reason="$1"
  jq -nc --arg reason "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}

# Whether a check has passed since the last change: exit 0 when they have. A change is a file git
# reports as changed (the working tree and the index), or one in a commit not yet pushed to origin/dev,
# outside .claude/.
fresh_since() {
  marker="$1"
  [ -f "$marker" ] || return 1
  {
    git status --porcelain --untracked-files=all 2> /dev/null | cut -c4- | sed 's/^.* -> //' | tr -d '"'
    git diff --name-only origin/dev..HEAD 2> /dev/null
  } | while IFS= read -r f; do
    case "$f" in
      .claude/* | '') continue ;;
      *) ;;
    esac
    if [ -e "$f" ] && [ "$f" -nt "$marker" ]; then
      echo "$f"
      break
    fi
  done | grep -q . && return 1
  return 0
}

# Whether anything under the given paths is changed or not yet pushed. When git can't say, it counts as changed
# (ID-1288); with no origin/dev there is nothing to compare.
changed_under() {
  c_out=$(git status --porcelain -- "$@" 2> /dev/null) || return 0
  [ -z "$c_out" ] || return 0
  if ! c_out=$(git diff --name-only origin/dev..HEAD -- "$@" 2> /dev/null); then
    git rev-parse -q --verify origin/dev > /dev/null 2>&1 && return 0
  fi
  [ -n "$c_out" ]
}

# Whether the packages the app is built with changed: the lockfile, or pubspec.yaml beyond its version line.
packages_changed() {
  changed_under pubspec.lock && return 0
  p_out=$(git diff HEAD -- pubspec.yaml 2> /dev/null) || return 0
  {
    printf '%s\n' "$p_out"
    git diff origin/dev..HEAD -- pubspec.yaml 2> /dev/null
  } | grep -E '^[+-][^+-]' | grep -qvE '^[+-]version:'
}

tests_fresh() { fresh_since .claude/full-test-passed; }
analyze_fresh() { fresh_since .claude/analyze-passed; }

# The first tracked file whose change a push would leave behind, so that CI would build a tree that was never
# tested (ID-1059). The files that wait for the next commit don't count: the work item files, and a pubspec.yaml
# whose only change is its version line (CHANGE-PROCESS.md section 8, step 4).
left_behind() {
  git status --porcelain --untracked-files=no 2> /dev/null | cut -c4- | sed 's/^.* -> //' | tr -d '"' |
    while IFS= read -r f; do
      case "$f" in
        .claude/* | CHANGELOG.md | BACKLOG.md | '') continue ;;
        pubspec.yaml)
          git diff HEAD -- pubspec.yaml | grep -E '^[+-][^+-]' | grep -qvE '^[+-]version:' || continue
          ;;
        *) ;;
      esac
      echo "$f"
      break
    done
}

case "$mode" in
  pre)
    cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2> /dev/null)
    [ -n "$cmd" ] || exit 0
    # Found before the directory changes, since this script may have been started by a relative path.
    lib=$(cd "$(dirname "$0")" && pwd)/ios-record-lib.sh
    . "$(dirname "$lib")/router-rules.sh"
    . "$(dirname "$lib")/command-lib.sh"
    root=$(git rev-parse --show-toplevel 2> /dev/null) || exit 0
    cd "$root" || exit 0

    # What the command runs, without what it only searches for or shows (ID-1310). The rules about the text itself, and
    # those that guard the router, read all of it.
    ran=$(printf '%s' "$cmd" | commands_run)

    # A heredoc that carries code. A plain heredoc, a commit message's, is fine.
    if printf '%s' "$cmd" | grep -Eq '<<-?[[:space:]]*["'"'"'\\]?[A-Za-z_]' &&
      { printf '%s' "$cmd" | grep -Eq '(^|[^A-Za-z0-9_.-])(python3?|dart|node|ruby|perl|php)([[:space:]]|$)' ||
        printf '%s' "$cmd" | grep -Eq '>[[:space:]]*[^[:space:]<>|;&]*\.(dart|py|js|rb)([[:space:]]|$)'; }; then
      deny "CLAUDE.md: never put Dart or Python code in a bash heredoc, since it collapses backslashes, \\n and apostrophes. Write the file with the Write tool, then run it. (Andrew, 2026-11-23)"
    fi

    # The formatter run on a file git already has, or on a folder. The project's files were not laid out by today's
    # formatter, so it relays far more than the lines changed: on 2026-12-12 four files gained about 1,200 lines of
    # layout-only diff in build 610 (ID-863). A new file, and a check that writes nothing (--output=none), are fine.
    fmt=$(printf '%s' "$ran" | grep -Eo '(^|[;&|[:space:]])(dart|flutter)[[:space:]]+format([[:space:]][^;&|]*)?' | head -1)
    if [ -n "$fmt" ] && ! printf '%s' "$fmt" | grep -Eq -e '--output(=|[[:space:]]+)none|-o[[:space:]]*none'; then
      for tok in $(printf '%s' "$fmt" | sed -E 's/^.*format//'); do
        case "$tok" in -*) continue ;; esac
        tok=${tok%\"}
        tok=${tok#\"}
        tok=${tok%\'}
        tok=${tok#\'}
        if [ -d "$tok" ] || git ls-files --error-unmatch -- "$tok" > /dev/null 2>&1; then
          deny "ID-863: never run the formatter on a file git already has, or on a folder: it relays far more than the lines you changed (build 610 gained about 1,200 lines of layout-only diff). Lay out what you wrote by hand to 130 columns; a new file may be formatted. '$tok' is tracked or a folder."
        fi
      done
    fi

    # sed rewriting code in place. On 2026-12-23 three edits made by scripts broke what they changed (ID-1059). A
    # bulk change is a script that counts each anchor before it replaces it; one edit is the Edit tool's.
    # A separator inside a quoted sed script, as in '3s/a/b/; 7s/c/d/', ends no command, so it is masked first.
    masked=$(printf '%s' "$ran" | awk '{ out = ""; for (i = 1; i <= length($0); i++) { c = substr($0, i, 1)
      if (q == "") { if (c == "\047" || c == "\"") q = c }
      else if (c == q) q = ""
      else if (c == ";" || c == "&" || c == "|") c = "_"
      out = out c } print out }')
    if printf '%s' "$masked" | grep -Eq '(^|[;&|[:space:]])sed[[:space:]]+([^;&|]*[[:space:]])?(-[A-Za-z]*i|--in-place)[^;&|]*[[:space:]"'"'"'/](lib|test)/'; then
      deny "CONTEXT.md section 1: never sed -i a file under lib/ or test/. Use the Edit tool, or for a bulk change a script file that asserts each anchor's count before it replaces it. (Andrew, 2026-12-23, ID-1059)"
    fi

    # A command for the router: ssh with /bin/sh as the remote shell, the way this project reaches it, or the R helper.
    # What it may not use is in router-rules.sh (ID-855). The local wrapper, `wsl.exe -e sh -c`, is taken out first.
    router_way=
    if { printf '%s' "$cmd" | grep -Eq '(^|[^A-Za-z0-9_.-])ssh[[:space:]][^;&]*/bin/sh' ||
      printf '%s' "$cmd" | grep -Eq '(^|[|;&][[:space:]]*)R([[:space:]]*<<|[[:space:]]*$)|\|[[:space:]]*R([[:space:]]|$)'; }; then
      router_way=yes
      body=$(printf '%s' "$cmd" | sed -E 's/wsl(\.exe)?[[:space:]]+-e[[:space:]]+sh[[:space:]]+-c//g')
      problem=$(router_problem "$body")
      [ -z "$problem" ] || deny "$problem"
    fi
    # Any other way to the router than its script (ID-1216). It is known by the remote /bin/sh, by the R helper, or by the
    # login that the script itself reads. ROUTER_SSH= is how the project's own checks are told the way in.
    if ! printf '%s' "$cmd" | grep -Eq 'ROUTER_SSH='; then
      login=$(sed -n 's/^ROUTER_LOGIN=//p' .claude/testing/router-login 2> /dev/null | tr -d '\r' | head -1)
      way="$router_way"
      for part in "${login%@*}" "${login#*@}"; do
        if [ -n "$part" ] && printf '%s' "$cmd" | grep -Eq '(^|[^A-Za-z0-9_.-])ssh(\.exe)?[[:space:]]' && printf '%s' "$cmd" | grep -Fq -- "$part"; then way=yes; fi
      done
      [ -z "$way" ] || deny "ID-1216: a router command is run with the project's script: write the commands to a file, then sh scripts/router.sh run FILE (or put FILE PATH to copy one). It uses /bin/sh, reads the login, tries it once and checks for what the router lacks."
    fi

    # A watcher of Claude's own (ID-1210). On 2026-12-26 one missed a failed iPhone step that watch-pr.sh acts on, and
    # Andrew reported it first.
    if printf '%s' "$ran" | grep -Eq '(^|[;&|(]|[[:space:]])gh[[:space:]]+(run[[:space:]]+watch([[:space:]]|$)|pr[[:space:]]+checks[^;&|]*[[:space:]]--watch([[:space:]=]|$))'; then
      deny "ID-1210: no watcher of your own. For a pull request use sh scripts/watch-pr.sh <number>, which reads each step, cancels a run with a failed step and re-runs it once. Poll a release run in short steps with gh run view <id> --json status,jobs, and report each one."
    fi

    # A release watcher where nobody reads it (ID-1252). On 26 and 27 December 2026 a failed step and a stuck one were
    # reported by Andrew first. The Monitor tool delivers each line as it comes, and is not a Bash command.
    watcher='(^|[;&|(]|[[:space:]])(sh|bash)[[:space:]]+[^[:space:];&|]*(watch-pr|drive-release)\.sh([[:space:]][^;|]*)?'
    if printf '%s' "$ran" | grep -Eq "$watcher"; then
      part=$(printf '%s' "$ran" | grep -Eo "$watcher" | sed -E 's/[0-9]?>&[0-9]//g')
      background=$(printf '%s' "$input" | jq -r '.tool_input.run_in_background // false' 2> /dev/null | tr -d '\r')
      if [ "$background" = true ] || printf '%s' "$part" | grep -Eq '>|&[[:space:]]*$' || printf '%s' "$cmd" | grep -Eq '(^|[;&|[:space:]])nohup[[:space:]]'; then
        deny "ID-1252: a release watcher is run with the Monitor tool, which delivers each line as it comes, never in the background or into a file nobody reads. Give Monitor the command, such as sh scripts/watch-pr.sh <number>, with timeout_ms 1800000, and tell Andrew what each line says."
      fi
    fi

    # A background job whose failure would be reported as success (ID-1333). On 2026-12-29 a redraw of the pictures stopped
    # part way, a `tail` after it made the whole command succeed, and Andrew was told it was done.
    if [ "$(printf '%s' "$input" | jq -r '.tool_input.run_in_background // false' 2> /dev/null | tr -d '\r')" = true ]; then
      lost=$(printf '%s' "$cmd" | lost_result)
      [ -z "$lost" ] || deny "ID-1333: in the background only the last part's result is reported, so a failure of '$lost' would read as success. End the command with the job itself, its output in a file (job > file 2>&1), join what must come before it with &&, and read the file in the next command."
    fi

    # A Git Bash path handed to Python as written (ID-1218): Python looks for C:\c\Users. Git Bash converts an argument
    # unless MSYS_NO_PATHCONV is set, and never converts one inside -c code.
    if printf '%s' "$cmd" | grep -Eq '(MSYS_NO_PATHCONV=1[^;&|]*|export[[:space:]]+MSYS_NO_PATHCONV=1.*)[[:space:]]python3?(\.exe)?[[:space:]]([^;&|]*[[:space:]"'"'"'=])?/[A-Za-z]/' ||
      printf '%s' "$cmd" | grep -Eq '(^|[;&|[:space:]])python3?(\.exe)?[[:space:]]([^;&|]*[[:space:]])?-c[[:space:]].*["'"'"']/[A-Za-z]/'; then
      deny "ID-1218: Python is given a Git Bash path such as /c/Users as it is written, and looks for C:\\c\\Users. Write it as C:/Users/..."
    fi

    # A commit.
    if printf '%s' "$ran" | grep -Eq '(^|[;&|[:space:]])git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?commit([[:space:]]|$)'; then
      subject=$(printf '%s' "$cmd" | grep -o -m1 -e '-m "[^"]*"' | head -1 | sed 's/^-m "//; s/"$//')
      [ -n "$subject" ] || subject=$(printf '%s' "$cmd" | grep -o -m1 -e "-m '[^']*'" | head -1 | sed "s/^-m '//; s/'\$//")
      [ -n "$subject" ] || subject=$(printf '%s' "$cmd" | sed -n "/<<[-]*[[:space:]]*['\"]*EOF/{n;p;}" | head -1)
      case "$subject" in
        throwaway:*) ;;
        *)
          header=$(sed -n '1,60p' CHANGELOG.md | grep -m1 -E '^[0-9]{4}-[0-9]{2}-[0-9]{2} v[0-9]+\.[0-9]+\.[0-9]+ build [0-9]+ - ')
          if [ -n "$header" ]; then
            case "$header" in
              *' - in progress') deny "CHANGE-PROCESS.md section 8 step 1: the top CHANGELOG block still reads 'in progress'. Replace it with a short summary of what the block contains, and commit with the subject 'vN.N.NN build NNN - <that summary>', word for word." ;;
              *) ;;
            esac
            fence=$(awk -v h="$header" 'BEGIN{f=0} $0==h{f=1; next} f && /^[0-9]{4}-[0-9]{2}-[0-9]{2} v[0-9]/{exit} f && /^```play[ \t]*$/{print "yes"; exit}' CHANGELOG.md)
            [ "$fence" = "yes" ] || deny "CHANGE-PROCESS.md section 8 step 2: the top CHANGELOG block has no \`\`\`play fence under its header. Write one: at most 500 characters, a bullet for each thing a user will notice in order of importance, and the Full changelog link last."
            expected=$(printf '%s' "$header" | sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2} //')
            if [ -n "$subject" ] && [ "$subject" != "$expected" ]; then
              deny "CHANGE-PROCESS.md section 8 step 1: the commit subject must be the block header word for word: '$expected'. The subject given was: '$subject'."
            fi
          fi
          # ID-1344: on 2026-12-30 a job that had begun to fail was named before build 636's commit, and overlooked.
          if [ -f scripts/ci-data/ci-job-outcomes.csv ]; then
            py=python3
            "$py" -c "" > /dev/null 2>&1 || py=python
            failing=$("$py" "$(dirname "$lib")/ci-job-times.py" --uncaused .claude/testing/failures.log --outcomes scripts/ci-data/ci-job-outcomes.csv 2> /dev/null) ||
              deny "ID-1344: scripts/ci-job-times.py failed, so whether a job has begun to fail can't be worked out. Put that right first."
            failing=$(printf '%s' "$failing" | tr -d '\r')
            [ -z "$failing" ] || deny "ID-1344: a GitHub job has begun to fail and no cause is written down since. FAILING MORE: $failing. Read its failed runs, then write the cause with: sh scripts/log-failure.sh add \"FAILING MORE: <job> (<workflow>) -> <the cause, and what shows it>\", the job and workflow as they are named here."
          fi
          # A record that no longer fits is refused whatever this commit changes: a bot's update merged on GitHub arrives
          # with a pull, and is in no commit made here (ID-1251).
          # shellcheck disable=SC1090 # ios-record-lib.sh, checked as a file of its own
          if . "$lib" && { changed_under ios || packages_changed || [ -f "$IOS_TESTS_RECORD" ]; }; then
            digest=$(ios_tests_digest) && [ -n "$digest" ] || deny "ID-1288: git or sort failed, so whether the iPhone tests cover these files can't be worked out. Put that right first."
            record_fits "$IOS_TESTS_RECORD" "$digest" ||
              deny "ID-1106, ID-1251: ios/ or the packages (pubspec.lock, pubspec.yaml) changed, and the iPhone tests are not recorded for them as they are now. Run sh scripts/ios-tests.sh (add --simulator for a screen or widget change)."
            if changed_under ios && changed_under ios/CfgPiaWgWidget lib/screens lib/widgets; then
              digest=$(ios_simulator_digest) && [ -n "$digest" ] || deny "ID-1288: git or sort failed, so whether the iPhone tests cover these files can't be worked out. Put that right first."
              record_fits "$IOS_SIMULATOR_RECORD" "$digest" ||
                deny "ID-1106: this commit changes ios/ and a screen or widget, and no signed Simulator run is recorded for those files as they are now. Run sh scripts/ios-tests.sh --simulator."
            fi
          fi
          tests_fresh || deny "CLAUDE.md: run the full flutter test before committing: a file has changed since the last full run that passed started, or none has run. Run it with sh scripts/full-test.sh, in the foreground or the background (ID-1107). (Andrew, 2026-11-23)"
          analyze_fresh || deny "CLAUDE.md: run flutter analyze --fatal-infos over the whole project before committing, as CI does: a file has changed since it last showed no issue, or it has not run; a run in the background is not seen, so run it in the foreground. (Andrew, 2026-11-30)"
          ;;
      esac
    fi

    # A branch push. A tag, or a deletion, carries no new code.
    if printf '%s' "$ran" | grep -Eq '(^|[;&|[:space:]])git[[:space:]]+push([[:space:]]|$)' &&
      ! printf '%s' "$ran" | grep -Eq 'git[[:space:]]+push[^;&|]*([[:space:]](--delete|-d)([[:space:]]|$)|[[:space:]]:|[[:space:]]v[0-9]+\.[0-9]+\.[0-9]+([[:space:]]|$))'; then
      tests_fresh || deny "CLAUDE.md: run the full flutter test before pushing to CI: a file has changed since the last full run that passed started, or none has run. Run it with sh scripts/full-test.sh, in the foreground or the background (ID-1107). (Andrew, 2026-11-23)"
      analyze_fresh || deny "CLAUDE.md: run flutter analyze --fatal-infos over the whole project before pushing to CI, as CI does: a file has changed since it last showed no issue, or it has not run; a run in the background is not seen, so run it in the foreground. (Andrew, 2026-11-30)"
      # A command that commits everything first leaves nothing behind.
      if ! { printf '%s' "$cmd" | grep -Eq 'git[[:space:]]+commit' &&
        printf '%s' "$cmd" | grep -Eq 'git[[:space:]]+add[[:space:]]+(-A|--all)|git[[:space:]]+commit[[:space:]]+(-[A-Za-z]*a|--all)'; }; then
        left=$(left_behind)
        [ -z "$left" ] || deny "ID-1059: commit before pushing: '$left' is modified and not committed, so CI would build a tree that was never tested, as it did on 2026-12-23."
      fi
    fi

    # A store workflow started from a branch the store keys are not given to (ID-1249): GitHub starts it, then refuses every
    # job. It happened on 2026-12-22 and 2026-12-26. With no --ref it runs from main, which is allowed.
    for call in $(printf '%s' "$ran" | grep -Eo 'gh[[:space:]]+workflow[[:space:]]+run[^;&|]*(release|promote|play_listing|app_store_listing)\.yml[^;&|]*' | tr ' \t' '\037\037'); do
      ref=$(printf '%s' "$call" | tr '\037' ' ' | grep -Eo '(--ref|-r)[ =]+[^ ]+' | head -1 | sed -E "s/^(--ref|-r)[ =]+//; s/[\"']//g")
      case "$ref" in
        '' | main | dev | v[0-9]* | '$'*) ;;
        *) deny "ID-1249: '$ref' may not use the store keys, so GitHub would refuse every job of this workflow. Only main, dev and a v* tag may (the store-upload environment, BUILDING.md). Run it with --ref dev." ;;
      esac
    done

    # A trial build: release.yml's signed builds, publishing nothing.
    if printf '%s' "$ran" | grep -Eq 'gh[[:space:]]+workflow[[:space:]]+run[[:space:]]+release\.yml'; then
      tests_fresh || deny "CLAUDE.md: run the full flutter test before starting a trial build, which costs 10 minutes or more: a file has changed since the last full run that passed started, or none has run. Run it with sh scripts/full-test.sh, in the foreground or the background (ID-1107). (Andrew, 2026-11-23)"
      analyze_fresh || deny "CLAUDE.md: run flutter analyze --fatal-infos over the whole project before starting a trial build, as CI does: a file has changed since it last showed no issue, or it has not run; a run in the background is not seen, so run it in the foreground. (Andrew, 2026-11-30)"
    fi
    ;;
  post)
    cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2> /dev/null)
    [ -n "$cmd" ] || exit 0
    out=$(printf '%s' "$input" | jq -r '.tool_response | tostring' 2> /dev/null)
    # Output too large to hand over whole (ID-1035): the response holds its first part, which has no last line, and the path of
    # the file holding all of it. The verdict is read from that file, and with no file there is none.
    saved=$(printf '%s' "$input" | jq -r '.tool_response.persistedOutputPath? // empty' 2> /dev/null | tr -d '\r')
    if [ -n "$saved" ]; then
      [ -f "$saved" ] || exit 0
      out=$(grep -ohE 'No issues found!' "$saved")
    fi
    root=$(git rev-parse --show-toplevel 2> /dev/null) || exit 0
    if printf '%s' "$cmd" | grep -Eq '(^|[;&|[:space:]])flutter[[:space:]]+analyze([[:space:]]+--[A-Za-z-]+)*[[:space:]]*($|[0-9]?[>|;&])' &&
      printf '%s' "$cmd" | grep -q -- '--fatal-infos'; then
      case "$out" in
        *'No issues found!'*) mkdir -p "$root/.claude" && : > "$root/.claude/analyze-passed" ;;
        *) ;;
      esac
    fi
    ;;
  prompt)
    jq -nc '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: "WORKING RULES (CLAUDE.md, 2026-11-23): restate the outcome in one line and ask if the request has two readings, never assume. On any failure state the root cause first and propose the root-cause fix before any workaround. Look in this conversation and the files before asking Andrew anything. Follow every documented rule (CLAUDE.md, CHANGE-PROCESS.md) and finish all the work asked for. A statement about the router, the emulator or what Andrew did quotes the line it rests on; anything more is marked inferred (ID-822, ID-843). Before saying nothing is needed from Andrew, walk every remaining step and name who must act for it: a debug install logs the emulator out of the router, and only Andrew logs in (ID-856). The test router runs stock, so nothing about Merlin is put to Andrew as something he can see or send (ID-1100). Reply in English only, and never put a fault down to his side without evidence (ID-1101). A question asking him to approve something says what it is, why, and that what he relies on still works (ID-1102). Write a script with the Write tool and run it: no heredoc or <<< in a command that also runs or writes Python, Dart or another language, not even an empty one (ID-1271)."}}'
    ;;
  *) ;;
esac
exit 0
