#!/usr/bin/env python3
"""Whether Google Play's internal track already carries a version code (ID-1181).

release.yml asks on a re-run only: Play refuses an upload of a build it has, which stopped the job before the GitHub
release. Prints `found=true` or `found=false` for $GITHUB_OUTPUT. Any failure to ask prints false, so the upload is
tried and Play answers for itself.

  PLAY_JSON     the service account's key
  PACKAGE_NAME  the app's package
"""
import json
import os
import sys

API = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications'


def carries(releases: list, code: str) -> bool:
    return any(code in r.get('versionCodes', []) for r in releases)


def main() -> None:
    code = sys.argv[1]
    found = False
    try:
        from google.auth.transport.requests import AuthorizedSession
        from google.oauth2 import service_account

        creds = service_account.Credentials.from_service_account_info(
            json.loads(os.environ['PLAY_JSON']), scopes=['https://www.googleapis.com/auth/androidpublisher'])
        session = AuthorizedSession(creds)
        base = f"{API}/{os.environ['PACKAGE_NAME']}"
        edit = session.post(f'{base}/edits', timeout=60).json()['id']
        found = carries(session.get(f'{base}/edits/{edit}/tracks/internal', timeout=60).json().get('releases') or [], code)
        session.delete(f'{base}/edits/{edit}', timeout=60)
    except Exception as e:  # noqa: BLE001 - said, and the upload then goes ahead
        print(f'::warning::Could not ask Google Play what it holds: {type(e).__name__}', file=sys.stderr)
    print(f"found={'true' if found else 'false'}")


if __name__ == '__main__':
    main()
