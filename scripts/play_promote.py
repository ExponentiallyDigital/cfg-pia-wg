#!/usr/bin/env python3
"""play_promote.py - move the release on one Google Play track to another (ID-179).

Run by .github/workflows/promote.yml. It replaces kevin-david/promote-play-release, which still
declares the Node 20 runtime GitHub is retiring and has had no release since April 2025. It does
exactly what that action did with its defaults: open an edit, copy every release on the source
track to the target at full rollout (status completed, in-app update priority 0), commit.

Environment:
  PLAY_JSON      the service account key, raw JSON
  PACKAGE_NAME   the application id
  FROM_TRACK     internal, alpha or beta
  TO_TRACK       alpha, beta or production
  DRY_RUN        "true" to show what would move and change nothing (the edit is thrown away)
  BUILD          the version code the source track must carry, or nothing is promoted (ID-468)
"""
import json
import os
import re
import sys

from google.auth.transport.requests import AuthorizedSession
from google.oauth2 import service_account

API = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications'


def moving(releases: list, wanted: str) -> list:
    """The releases to promote: the one carrying the build named, or all of them when none does (ID-1181)."""
    named = [r for r in releases if wanted in r.get('versionCodes', [])]
    return named if wanted and named else releases


def called(release: dict) -> str:
    """'build 636 (0.8.266)' for the release that Play names '636 (v0.8.266)', in the words the App Store's side uses (ID-1339)."""
    version = re.search(r'\(v?([^)]+)\)', release.get('name', ''))
    return f"build {', '.join(release.get('versionCodes', []))}" + (f' ({version[1]})' if version else '')


def refusal(source: str, target: str) -> str:
    """Why [source] can't be promoted to [target], or nothing: production comes only from beta (ID-1211)."""
    if target == 'production' and source != 'beta':
        return f'production is promoted only from beta, not from {source}, so nothing was promoted.'
    return ''


def main() -> None:
    package = os.environ['PACKAGE_NAME']
    source = os.environ['FROM_TRACK']
    target = os.environ['TO_TRACK']
    dry_run = os.environ.get('DRY_RUN') == 'true'
    if refusal(source, target):
        sys.exit(f'::error::{refusal(source, target)}')

    creds = service_account.Credentials.from_service_account_info(
        json.loads(os.environ['PLAY_JSON']), scopes=['https://www.googleapis.com/auth/androidpublisher'])
    session = AuthorizedSession(creds)

    def call(method: str, path: str, body: dict | None = None) -> dict:
        response = session.request(method, f'{API}/{package}{path}', json=body, timeout=60)
        if response.status_code >= 300:
            sys.exit(f'::error::{method} {path} answered HTTP {response.status_code}: {response.text[:500]}')
        return response.json() if response.text else {}

    edit = call('POST', '/edits')['id']
    releases = call('GET', f'/edits/{edit}/tracks/{source}').get('releases') or []
    if not releases:
        call('DELETE', f'/edits/{edit}')
        sys.exit(f'::error::There is no release on {source} to promote.')

    releases = moving(releases, os.environ.get('BUILD', '').strip())

    for release in releases:
        release['status'] = 'completed'
        release['inAppUpdatePriority'] = 0
        release.pop('userFraction', None)
    listing = '; '.join(f"{r.get('name', '(unnamed)')}, version code {', '.join(r.get('versionCodes', []))}" for r in releases)
    print(f'On {source}: {listing}')
    # ID-468: the App Store job promotes the build named, so Play must be moving the same one.
    build = os.environ.get('BUILD', '').strip()
    if build and not any(build in r.get('versionCodes', []) for r in releases):
        call('DELETE', f'/edits/{edit}')
        sys.exit(f'::error::{source} carries {listing}, not build {build}, so nothing was promoted.')

    summary = os.environ.get('GITHUB_STEP_SUMMARY')
    if dry_run:
        call('DELETE', f'/edits/{edit}')
        line = f'Dry run: would promote {listing} from {source} to {target}. Nothing was changed.'
    else:
        call('PUT', f'/edits/{edit}/tracks/{target}', {'track': target, 'releases': releases})
        call('POST', f'/edits/{edit}:commit')
        line = f"Google Play: {'; '.join(map(called, releases))} promoted from {source} to {target}."
    print(line)
    if summary:
        with open(summary, 'a', encoding='utf-8') as f:
            f.write(line + '\n')


if __name__ == '__main__':
    main()
