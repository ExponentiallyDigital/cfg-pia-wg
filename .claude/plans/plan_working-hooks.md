# Plan: hooks and a router script (ID-1215, ID-1210, ID-1218, ID-1216)

The hooks are listed in `.claude/settings.json`. `scripts/check-bash-rules.sh` refuses commands before they run, and each rule there has a test. A new rule is not done until its test has been seen to fail without it.

## ID-1215: after a memory summary

Edits are refused until CONTEXT.md section 1 (and, by file, ARCHITECTURE section 13 and CHANGE-PROCESS.md) has been read since the last summary. From 19 to 26 December that refused 26 calls.

The same refusal also follows any change that makes CONTEXT.md longer: on 26 December two new lines caused six plan files to be refused, and the links to them were written anyway.

The hook should print, straight after a summary, each file and line range to read. To confirm first: that Claude Code runs a `SessionStart` hook with the source `compact`, from its own documentation. `scripts/check-docs-read.sh` already works out what has been read.

## ID-1210: no watchers of my own

Refuse `gh run watch` and `gh pr checks --watch`, and say to use `sh scripts/watch-pr.sh <number>`, which reads each step, cancels a run with a failed step and reruns it once. On 26 December it was not used, and Andrew reported the failed step first.

The hook sees only Claude's own command, so the scripts can go on using what they use. A release run has no such script: it is polled in short steps, each one reported.

## ID-1218: Git Bash paths given to Python

With `MSYS_NO_PATHCONV=1` set, Python receives `/c/Users/...` as written and looks for `C:\c\Users\...`. Refuse that combination, and say to give `C:/...`.

## ID-1216: one script for the router

Today each command is built by hand: WSL, `ssh` with WSL's own key, and the script on standard input to `/bin/sh`. Six were refused for using `sh` (a Broadcom tool on the router) or `command -v` (the router lacks it). The missing tools are listed in CONTEXT.md section 4.7 (ID-855).

The script takes a file of shell commands, reads the login and address from a file git ignores (never a tracked one), tries a login once only (a wrong name makes the router drop SSH for a while) and filters the post-quantum warning. The hook then refuses any other `ssh` to the router.

## Not covered

Whether Claude Code can run a hook at the point of a summary is not yet checked.
