#!/usr/bin/env python3
"""Records how long each GitHub Actions job took, in scripts/ci-data/ci-job-times.csv (ID-1032), and each step, in ci-step-times.csv (ID-1241).

Run from the repository's root, with gh logged in:  python scripts/ci-job-times.py
It adds the jobs of finished runs that are not recorded yet, so run it before each commit (CHANGE-PROCESS.md section 8).

  --limit N    how many of the latest runs to look at (default 100)
  --summary    print each job's run count and its median and longest minutes, and change nothing
  --from FILE  read runs and their jobs from a JSON file instead of gh (the tests)
  --out FILE   the record to read and write
  --steps FILE         the record of step times: the last 20 successful times of each step, in seconds, the newest last
  --rebuild-steps N    write the record of step times again from the latest N finished runs, and change nothing else
  --slow FILE          read one run, as gh run view --json workflowName,jobs gives it (- for standard input), and print each step that is
                       still running and well past its recorded times; watch-pr.sh and drive-release.sh say what it prints
  --now TIME           the time --slow measures to (the tests)

How every attempt of each job ended is in ci-job-outcomes.csv (ID-1248), since a run shows only its last one: on 2026-12-27 this
record had the iPhone simulator check failing 4 times in 44, and it was 25 in 48. A job that has begun to fail is named after each
update, and by watch-pr.sh.
  --trend              name each job whose last 10 attempts failed far more than those before, and change nothing
  --uncaused LOG       the same, for the jobs with no cause written in LOG since they began to fail: a line that
                       scripts/log-failure.sh adds, "FAILING MORE: <job> (<workflow>) -> <cause>" (ID-1344)
  --machines           each job's attempts on each kind of machine, and how they ended, and change nothing
  --outcomes FILE      that record
"""
import argparse
import csv
import json
import re
import statistics
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

import patient_save

DATA = Path(__file__).with_name("ci-data")
RECORD = DATA / "ci-job-times.csv"
COLUMNS = ["run_id", "started_utc", "workflow", "event", "job", "conclusion", "minutes"]
STEP_RECORD = DATA / "ci-step-times.csv"
STEP_COLUMNS = ["workflow", "job", "step", "seconds"]
KEEP = 20  # how many times of a step are kept
OUTCOMES = DATA / "ci-job-outcomes.csv"
OUTCOME_COLUMNS = ["run_id", "attempt", "started_utc", "workflow", "job", "machine", "outcome"]
RECENT = 10  # the attempts a job is judged on
BEFORE = 40  # the attempts before those that it is judged against
MANY = 4  # fewer failures than this in RECENT are left alone
FEWEST = 3  # with fewer recorded times than this, nothing is known about what is usual


# What ID-1339 renamed, on 2026-12-31. The records are kept by name, so a run made under an old one is written under the new, and
# a renamed step still has its history. The same for two jobs of an earlier rename.
RENAMED_WORKFLOWS = {"Update Play listing": "Update Google Play listing", "Re-run a job that never got a runner": "Check for a job that got no machine"}
RENAMED_JOBS = {"Update the store listings": "Update the Google Play listings", "Update the en-AU store listing": "Update the Google Play listings",
                "Update the en-AU App Store listing": "Update the App Store listings", "Promote Google Play Track": "Promote on Google Play"}
RENAMED_STEPS = {
    "Install the API client's packages": "Install the store's API packages", "Install google-auth": "Install the store's API packages",
    "Check the listing files": "Check the listing text and screenshots", "Check the listing text": "Check the listing text and screenshots",
    "Publish the store listing": "Publish the listing",
    "Checkout the App Store Connect script": "Checkout the App Store script", "Checkout the promote script": "Checkout the Google Play script",
    "Promote track on Google Play": "Promote on Google Play", "Upload release to Google Play Store": "Upload to Google Play",
    "Upload to App Store Connect for TestFlight": "Upload to TestFlight",
    "Upload the recorded .ipa to App Store Connect for TestFlight": "Upload the recorded build to TestFlight",
    "Analyze": "Flutter analyze", "Test": "Flutter tests", "Debug build": "Build debug APK",
}


def workflow_name(name):
    return RENAMED_WORKFLOWS.get(name, name)


def job_name(name):
    """[name] as it is now; a called workflow's job is "the caller / the job"."""
    caller, slash, own = name.rpartition(" / ")
    return caller + slash + RENAMED_JOBS.get(own, own)


def step_name(name):
    return RENAMED_STEPS.get(name, name)


def moment(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def gh(*args):
    return json.loads(subprocess.run(["gh", *args], check=True, capture_output=True, encoding="utf-8").stdout)


def from_gh(limit, known):
    """The finished runs not yet recorded, each with its jobs."""
    runs = gh("run", "list", "--status", "completed", "--limit", str(limit), "--json", "databaseId,workflowName,event")
    wanted = [run for run in runs if str(run["databaseId"]) not in known]
    with ThreadPoolExecutor(max_workers=8) as pool:
        for run, detail in zip(wanted, pool.map(lambda run: gh("run", "view", str(run["databaseId"]), "--json", "jobs"), wanted)):
            run["jobs"] = detail["jobs"]
    return wanted


def rows(runs):
    """One row for each job that ran. A skipped job took no time and is left out."""
    for run in runs:
        for job in run["jobs"]:
            if job["conclusion"] in ("skipped", "") or not job.get("startedAt") or not job.get("completedAt"):
                continue
            seconds = (moment(job["completedAt"]) - moment(job["startedAt"])).total_seconds()
            yield {
                "run_id": str(run["databaseId"]),
                "started_utc": job["startedAt"],
                "workflow": workflow_name(run["workflowName"]),
                "event": run["event"],
                "job": job_name(job["name"]),
                "conclusion": job["conclusion"],
                "minutes": f"{max(seconds, 0) / 60:.1f}",
            }


def read(path):
    if not path.exists():
        return []
    with path.open(encoding="utf-8", newline="") as handle:
        return list(csv.DictReader(handle))


def started(step):
    """GitHub gives a step that has not started the year 1."""
    return bool(step.get("startedAt")) and not step["startedAt"].startswith("0001")


def step_times(runs, times):
    """Adds each successful step's seconds to times, oldest run first, and keeps the last KEEP of each."""
    jobs = [(run["workflowName"], job) for run in runs for job in run["jobs"] if job.get("startedAt")]
    for workflow, job in sorted(jobs, key=lambda pair: pair[1]["startedAt"]):
        for step in job.get("steps", []):
            if step["conclusion"] == "success" and started(step):
                seconds = (moment(step["completedAt"]) - moment(step["startedAt"])).total_seconds()
                kept = times.setdefault((workflow_name(workflow), job_name(job["name"]), step_name(step["name"])), [])
                kept.append(max(int(seconds), 0))
                del kept[:-KEEP]
    return times


def read_steps(path):
    return {(row["workflow"], row["job"], row["step"]): [int(s) for s in row["seconds"].split()] for row in read(path)}


def write_steps(path, times):
    with patient_save.opened(path, "w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        writer.writerow(STEP_COLUMNS)
        writer.writerows([*key, " ".join(map(str, seconds))] for key, seconds in sorted(times.items()))


def slow(run, times, now):
    """A line for each running step that has taken half as long again as its longest time, and at least two minutes more."""
    for job in run["jobs"]:
        for step in job.get("steps", []):
            seconds = times.get((workflow_name(run["workflowName"]), job_name(job["name"]), step_name(step["name"])), [])
            if step["status"] != "in_progress" or not started(step) or len(seconds) < FEWEST:
                continue
            taken = (now - moment(step["startedAt"])).total_seconds()
            if taken > max(max(seconds) * 1.5, max(seconds) + 120):
                yield (f"{job['name']}: '{step['name']}' has run {taken / 60:.0f} minutes; it usually takes "
                       f"{statistics.median(seconds) / 60:.1f}, and {max(seconds) / 60:.1f} at the longest of its last {len(seconds)}")


def ended(job, messages):
    """How one attempt of a job ended, from GitHub's conclusion and its own messages. None when it says nothing about the job."""
    if job["conclusion"] == "success":
        return "passed"
    if job["conclusion"] in ("skipped", "neutral", None, ""):
        return None
    said = " ".join(messages)
    if "not acquired by Runner" in said:
        return "no machine"
    if "maximum execution time" in said or "has timed out" in said:
        return "ran out of time"
    # A newer push, or a person, stopped it.
    if job["conclusion"] == "cancelled" or "not allowed to deploy" in said:
        return None
    return "failed"


def outcome_rows(run, attempt, jobs, messages):
    """A row for each job that ran in this attempt. A re-run lists the jobs it did not repeat, with their own attempt number."""
    for job in jobs:
        if job.get("run_attempt", attempt) != attempt:
            continue
        outcome = ended(job, messages(job))
        if outcome:
            yield {
                "run_id": str(run["databaseId"]),
                "attempt": str(attempt),
                "started_utc": job["started_at"],
                "workflow": workflow_name(run["workflowName"]),
                "job": job_name(job["name"].split(" / ")[-1]),
                "machine": ",".join(job.get("labels", [])),
                "outcome": outcome,
            }


def outcomes_from_gh(limit, known):
    """The attempts of the latest finished runs that are not recorded yet."""
    runs = gh("run", "list", "--status", "completed", "--limit", str(limit), "--json", "databaseId,workflowName,attempt,headBranch")
    # A ci-test branch fails on purpose (ID-624).
    wanted = [(run, n) for run in runs if not run["headBranch"].startswith("ci-test")
              for n in range(1, run["attempt"] + 1) if (str(run["databaseId"]), str(n)) not in known]

    def messages(job):
        if job["conclusion"] in ("success", "skipped"):
            return []
        return [note["message"] for note in gh("api", f"repos/{{owner}}/{{repo}}/check-runs/{job['id']}/annotations")]

    def look(pair):
        run, n = pair
        jobs = gh("api", f"repos/{{owner}}/{{repo}}/actions/runs/{run['databaseId']}/attempts/{n}/jobs?per_page=100")["jobs"]
        return list(outcome_rows(run, n, jobs, messages))

    with ThreadPoolExecutor(max_workers=12) as pool:
        return [row for found in pool.map(look, wanted) for row in found]


def add_outcomes(path, new):
    everything = {(row["run_id"], row["attempt"], row["job"], row["workflow"]): row for row in read(path) + new}
    with patient_save.opened(path, "w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=OUTCOME_COLUMNS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(sorted(everything.values(), key=lambda row: (row["started_utc"], row["run_id"], row["job"])))


def tally(kept):
    """'3 no machine, 1 failed', the commonest first."""
    counts = {}
    for row in kept:
        if row["outcome"] != "passed":
            counts[row["outcome"]] = counts.get(row["outcome"], 0) + 1
    return ", ".join(f"{n} {name}" for name, n in sorted(counts.items(), key=lambda pair: -pair[1]))


def failing(recorded):
    """(the job's name, when its failing began, the line that names it) for each job whose last RECENT attempts failed MANY times or more, and over twice as often as those before."""
    jobs = {}
    for row in recorded:
        jobs.setdefault((row["workflow"], row["job"]), []).append(row)
    for (workflow, job), found in sorted(jobs.items()):
        recent, before = found[-RECENT:], found[-RECENT - BEFORE:-RECENT]
        bad = sum(row["outcome"] != "passed" for row in recent)
        was = sum(row["outcome"] != "passed" for row in before)
        if len(before) < RECENT or bad < MANY or bad / len(recent) <= 2 * was / len(before):
            continue
        now_on, was_on = {row["machine"] for row in recent}, {row["machine"] for row in before}
        moved = f"; its machine changed from {', '.join(sorted(was_on))} to {', '.join(sorted(now_on))}" if now_on - was_on else ""
        name = f"{job} ({workflow})"
        began = min(row["started_utc"] for row in recent if row["outcome"] != "passed")
        yield name, began, f"{name}: {bad} of its last {len(recent)} attempts did not pass ({tally(recent)}), against {was} of the {len(before)} before{moved}"


def trend(recorded):
    return (line for _, _, line in failing(recorded))


def uncaused(recorded, log):
    """The lines of trend() whose job has no cause in the text [log] since it began to fail, so an old cause excuses no new failing."""
    for name, began, line in failing(recorded):
        said = re.compile(r"(\S+) \| by hand \| FAILING MORE: " + re.escape(name) + r" -> \S")
        if not any(found and found[1] >= began for found in map(said.match, log.splitlines())):
            yield line


def machines(recorded):
    """For each job on each kind of machine: its attempts, how many passed, and how the others ended."""
    kinds = {}
    for row in recorded:
        kinds.setdefault((row["workflow"], row["job"], row["machine"]), []).append(row)
    for (workflow, job, machine), found in sorted(kinds.items()):
        passed = sum(row["outcome"] == "passed" for row in found)
        other = tally(found)
        yield f"{workflow} | {job} | {machine} | {passed} of {len(found)} passed{' | ' + other if other else ''}"


def summary(recorded):
    """For each workflow's job, over its successful runs: how many, the median and the longest."""
    jobs = {}
    for row in recorded:
        if row["conclusion"] == "success":
            jobs.setdefault((row["workflow"], row["job"]), []).append(float(row["minutes"]))
    for (workflow, job), minutes in sorted(jobs.items()):
        yield f"{workflow} | {job} | {len(minutes)} runs | median {statistics.median(minutes):.1f} | longest {max(minutes):.1f}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--limit", type=int, default=100)
    parser.add_argument("--summary", action="store_true")
    parser.add_argument("--from", dest="source", type=Path)
    parser.add_argument("--out", type=Path, default=RECORD)
    parser.add_argument("--steps", type=Path, default=STEP_RECORD)
    parser.add_argument("--rebuild-steps", type=int, metavar="N")
    parser.add_argument("--slow", metavar="FILE")
    parser.add_argument("--trend", action="store_true")
    parser.add_argument("--uncaused", type=Path, metavar="LOG")
    parser.add_argument("--machines", action="store_true")
    parser.add_argument("--outcomes", type=Path, default=OUTCOMES)
    parser.add_argument("--now", type=moment, default=datetime.now(timezone.utc))
    args = parser.parse_args()

    if args.slow:
        text = sys.stdin.read() if args.slow == "-" else Path(args.slow).read_text(encoding="utf-8")
        for line in slow(json.loads(text), read_steps(args.steps), args.now):
            print(line)
        return
    if args.uncaused:
        log = args.uncaused.read_text(encoding="utf-8", errors="replace") if args.uncaused.exists() else ""
        for line in uncaused(read(args.outcomes), log):
            print(line)
        return
    if args.trend or args.machines:
        for line in (trend if args.trend else machines)(read(args.outcomes)):
            print(line)
        return
    if args.rebuild_steps:
        write_steps(args.steps, step_times(from_gh(args.rebuild_steps, set()), {}))
        print(f"{len(read_steps(args.steps))} steps recorded")
        return
    recorded = read(args.out)
    if args.summary:
        print("\n".join(summary(recorded)))
        return
    known = {row["run_id"] for row in recorded}
    runs = json.loads(args.source.read_text(encoding="utf-8")) if args.source else from_gh(args.limit, known)
    write_steps(args.steps, step_times([run for run in runs if str(run["databaseId"]) not in known], read_steps(args.steps)))
    added = [row for row in rows(runs) if row["run_id"] not in known]
    everything = sorted(recorded + added, key=lambda row: (row["started_utc"], row["run_id"], row["job"]))
    with patient_save.opened(args.out, "w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(everything)
    print(f"{len(added)} jobs added, {len(everything)} recorded")
    if not args.source:
        attempts = {(row["run_id"], row["attempt"]) for row in read(args.outcomes)}
        add_outcomes(args.outcomes, outcomes_from_gh(args.limit, attempts))
        for line in trend(read(args.outcomes)):
            print(f"FAILING MORE: {line}")


if __name__ == "__main__":
    main()
