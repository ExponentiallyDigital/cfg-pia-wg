#!/usr/bin/env python3
"""Records how long each GitHub Actions job took, in scripts/ci-job-times.csv (ID-1032).

Run from the repository's root, with gh logged in:  python scripts/ci-job-times.py
It adds the jobs of finished runs that are not recorded yet, so run it before each commit (CHANGE-PROCESS.md section 8).

  --limit N    how many of the latest runs to look at (default 100)
  --summary    print each job's run count and its median and longest minutes, and change nothing
  --from FILE  read runs and their jobs from a JSON file instead of gh (the tests)
  --out FILE   the record to read and write
"""
import argparse
import csv
import json
import statistics
import subprocess
from datetime import datetime
from pathlib import Path

RECORD = Path(__file__).with_name("ci-job-times.csv")
COLUMNS = ["run_id", "started_utc", "workflow", "event", "job", "conclusion", "minutes"]


def moment(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def gh(*args):
    return json.loads(subprocess.run(["gh", *args], check=True, capture_output=True, encoding="utf-8").stdout)


def from_gh(limit, known):
    """The finished runs not yet recorded, each with its jobs."""
    runs = gh("run", "list", "--status", "completed", "--limit", str(limit), "--json", "databaseId,workflowName,event")
    for run in runs:
        if str(run["databaseId"]) not in known:
            run["jobs"] = gh("run", "view", str(run["databaseId"]), "--json", "jobs")["jobs"]
            yield run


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
                "workflow": run["workflowName"],
                "event": run["event"],
                "job": job["name"],
                "conclusion": job["conclusion"],
                "minutes": f"{max(seconds, 0) / 60:.1f}",
            }


def read(path):
    if not path.exists():
        return []
    with path.open(encoding="utf-8", newline="") as handle:
        return list(csv.DictReader(handle))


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
    args = parser.parse_args()

    recorded = read(args.out)
    if args.summary:
        print("\n".join(summary(recorded)))
        return
    known = {row["run_id"] for row in recorded}
    runs = json.loads(args.source.read_text(encoding="utf-8")) if args.source else from_gh(args.limit, known)
    added = [row for row in rows(runs) if row["run_id"] not in known]
    everything = sorted(recorded + added, key=lambda row: (row["started_utc"], row["run_id"], row["job"]))
    with args.out.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(everything)
    print(f"{len(added)} jobs added, {len(everything)} recorded")


if __name__ == "__main__":
    main()
