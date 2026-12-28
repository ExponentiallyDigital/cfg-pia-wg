# Plan: delete dead GitHub caches (ID-1213)

## What was seen on 26 December 2026

The repository held 11.6 GB of caches against GitHub's 10 GB limit, so older ones were being thrown out, and a macOS job found no cache. About 7.3 GB belonged to a deleted temporary branch (5 GB) and a closed pull request (2.3 GB). Deleting those 10 by hand left 4.5 GB.

A pull request's job can read the caches of its own ref and of `main`, so another ref's caches are of no use to it.

## What to build

A workflow that runs when a pull request closes and when a branch is deleted, and deletes that ref's caches (`GET` and `DELETE /repos/{owner}/{repo}/actions/caches`). It needs `actions: write`, on that job only.

## The check

Seen to delete a closed pull request's caches, and to leave `main`'s and an open pull request's alone.

## Not covered

The package cache is keyed to the lock file, so it misses on the first build after any package change. That costs about 16 seconds and is not worth changing.
