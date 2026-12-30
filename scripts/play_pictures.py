#!/usr/bin/env python3
"""play_pictures.py - puts the store pictures that changed into an open Google Play edit (ID-1350).

Usage:  python scripts/play_pictures.py EDIT_ID FOLDERS

Run by .github/workflows/play_listing.yml, which opens the edit and commits it. FOLDERS is the file tool/play_listing.dart
writes, a line for each listing: its language and its folder, such as `fr-FR play-store/fr`.

Google can list a set with each picture's hash, take one away and add one at the end, and it can't put one in between
(the edits.images reference, read 2026-12-30). So the pictures at the start of a set that are the same as ours stay, and from
the first that differs the rest is sent again, which keeps the order. When no hash agrees that is the whole set, as before.

Environment:
  ACCESS_TOKEN   a token for the Android Publisher API
  PACKAGE_NAME   the application id
"""
import glob
import hashlib
import os
import sys
import time

import requests

HOST = 'https://androidpublisher.googleapis.com'
APPLICATIONS = 'androidpublisher/v3/applications'
# Google's name for each set, our folder, and what a person calls it.
TYPES = {'phoneScreenshots': ('phone', 'phone'), 'sevenInchScreenshots': ('tablet-7', '7-inch tablet'),
         'tenInchScreenshots': ('tablet-10', '10-inch tablet')}
TRIES = 5


def lasted(seconds):
    """[seconds] in words: '41 s', '3 min 5 s'."""
    minutes, rest = divmod(round(seconds), 60)
    return f'{minutes} min {rest} s' if minutes else f'{rest} s'


def alike(theirs, ours):
    """How many hashes at the start of [theirs] and [ours] are the same."""
    n = 0
    while n < min(len(theirs), len(ours)) and theirs[n] == ours[n]:
        n += 1
    return n


class Edit:
    """The pictures of one open edit."""

    def __init__(self, package, edit_id, token, session=None, sleep=time.sleep):
        self.at = f'{APPLICATIONS}/{package}/edits/{edit_id}/listings'
        self.token, self.session, self.sleep = token, session or requests.Session(), sleep

    def call(self, method, path, data=None):
        """Google's answer. One 503 among 264 pictures ended a run on 2026-12-27, so a passing failure is tried again (ID-1243)."""
        url = f'{HOST}/upload/{self.at}/{path}?uploadType=media' if data else f'{HOST}/{self.at}/{path}'
        headers = {'Authorization': f'Bearer {self.token}', **({'Content-Type': 'image/png'} if data else {})}
        for n in range(1, TRIES + 1):
            said = 'no answer'
            try:
                answer = self.session.request(method, url, data=data, headers=headers, timeout=120)
                if answer.status_code < 300:
                    return answer.json() if answer.text else {}
                said = f'HTTP {answer.status_code}: {answer.text[:500]}'
                if answer.status_code != 429 and answer.status_code < 500:
                    break
            except requests.RequestException as e:
                said = type(e).__name__
            if n < TRIES:
                self.sleep(2 ** n)
        sys.exit(f'::error::{method} {path} answered {said}')

    def pictures(self, place):
        return self.call('GET', place).get('images') or []

    def send(self, language, kind, files):
        """Makes [files] the set of [language] for the screen [kind]: how many were kept, and how many sent."""
        place, bodies = f'{language}/{kind}', []
        for path in files:
            with open(path, 'rb') as f:
                bodies.append(f.read())
        there = self.pictures(place)
        same = alike([p.get('sha256', '').lower() for p in there], [hashlib.sha256(b).hexdigest() for b in bodies])
        for old in there[same:]:
            self.call('DELETE', f'{place}/{old["id"]}')
        for body in bodies[same:]:
            self.call('POST', place, body)
        if len(there) != same or len(bodies) != same:
            now = self.pictures(place)
            if len(now) != len(files) or [p['id'] for p in now[:same]] != [p['id'] for p in there[:same]]:
                sys.exit(f'::error::{place} holds {len(now)} pictures after sending, where {len(files)} were meant')
        return same, len(files) - same


def main(edit_id, folders):
    edit = Edit(os.environ['PACKAGE_NAME'], edit_id, os.environ['ACCESS_TOKEN'])
    with open(folders, encoding='utf-8') as f:
        listings = [line.split() for line in f if line.strip()]
    began, totals, rows, n = time.monotonic(), [0, 0], [], 0
    for language, folder in listings:
        since, own = time.monotonic(), []
        for kind, (device, called) in TYPES.items():
            files = sorted(glob.glob(f'{folder}/screenshots/{device}/*.png'))
            if not files:
                sys.exit(f'::error::no pictures in {folder}/screenshots/{device}')
            kept, sent = edit.send(language, kind, files)
            totals = [totals[0] + kept, totals[1] + sent]
            n += 1
            own.append(f'{called} {kept} kept, {sent} sent')
            print(f'{language}, {called}: {kept} kept, {sent} sent ({n} of {len(listings) * len(TYPES)})', flush=True)
        rows.append(f'| {language} | {"; ".join(own)} | {lasted(time.monotonic() - since)} |')
    took = lasted(time.monotonic() - began)
    print(f'::notice::Google Play pictures: {totals[0]} kept, {totals[1]} sent, in {took}')
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a', encoding='utf-8') as f:
            f.write('### Google Play listing\n\n| Language | Pictures | Took |\n| --- | --- | --- |\n' + '\n'.join(rows)
                    + f'\n\nThe pictures took {took}.\n')


if __name__ == '__main__':
    main(*sys.argv[1:])
