# Plan: gates on the branches, the tags and the store secrets (ID-919)

Where the item stands is its `Now:` line in BACKLOG.md or its closing line in CHANGELOG.md, not here. This is finding F-02 of the security review of December 2026. Most of it is GitHub settings, which are Andrew's to change; the workflow edit that goes with them is small.

## Why

What success looks like: nobody can ship a build to users with one stolen credential. Today one is enough, and this was read on 2026-12-19:

- `main` and `dev` aren't protected, and the repository has no rulesets and no environments.
- `release.yml` can be started by hand from any branch, and its publish job runs on a `v*` tag or on any manual start. Its version check compares the tag typed in with the branch's own `pubspec.yaml`, which stops a mistake and not an attacker.
- `promote.yml` has no gate either, production included.

There is one collaborator, so this isn't about trusting people. It is about a leaked token, a signed-in browser or a tool acting on text it shouldn't have.

## Design

**Rulesets (Settings > Rules > Rulesets):**

1. `main`: no force push, no deletion, changes by pull request, and the quality checks required. No approvals required, because a sole maintainer can't approve their own pull request.
2. `dev`: no force push and no deletion. Not "by pull request": Andrew and Claude commit straight to it, and every commit is pushed.
3. Tags matching `v*`: only the repository admin can create them, and nobody can move or delete one.

**Environments (Settings > Environments):**

4. `store-upload` for Play's internal track and TestFlight, open to `main`, `dev` and `v*` tags. `dev` has to be there, since dry runs start from it (ID-416).
5. `store-production` for the production promotion, open to `main` only, with Andrew as the required reviewer. Leave "Prevent self-review" off, or they can't approve their own run.
6. Move the store and signing secrets from the repository into those environments, and delete the repository copies. An environment protects nothing while the same secret is still readable from the repository. This is the step that makes the rest count.

**Workflows:** add `environment:` to the jobs that use a moved secret in `release.yml`, `promote.yml`, `play_listing.yml` and `app_store_listing.yml`.

## Order

Who does what, so that a release is never broken in between:

1. Andrew creates both environments and copies the secrets in. The repository copies stay for now.
2. Claude adds the `environment:` lines on `dev`, then runs the dry runs and the two listing workflows.
3. Andrew deletes the repository copies once those pass, and a second dry run proves nothing still reads them.
4. Andrew adds the rulesets last.

## Tests

Each of these is tried, and has to be refused:

- a force push to a throwaway branch that the `main` rule is pointed at for the test, never to `main` itself;
- a job on a `try/` branch that names `store-upload`;
- a `v*` tag pushed with a token that isn't an admin's.

Then a dry run and the next real release have to pass. These are settings on GitHub, so `check-claims.sh` can't hold them. Add a read of the rulesets and environments to the weekly workflow, failing when one is missing, if its token is allowed to read them.

## Andrew's decisions

- Whether approving each production promotion by hand is worth the extra step. Recommended: yes, for `store-production` only. It changes the standing rule that a release Andrew asks for is driven to the end without waiting, because the run now stops until they approve it.
- Whether the rules apply to admins too. Recommended: yes for `main`, with the bypass left to a deliberate change of settings.

## Not covered

- A stolen GitHub session with admin rights, which can undo any of this. Known: nothing recorded; two-factor sign-in and the session list are the defence there.

## Not known yet

- Whether the workflow token can read rulesets and environments.
- Whether Play App Signing is on. Andrew says it should be; it hasn't been read back. With it on, a stolen upload key can upload a build and can't sign one that installs over the real app from outside Play.

## Log

- 2026-12-19: plan written. Nothing changed on GitHub.
