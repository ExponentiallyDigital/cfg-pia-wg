#!/usr/bin/env python3
"""App Store Connect, driven from the repo through its API, so nobody types the listing in by hand.

  python scripts/app_store_connect.py listing [--check]   the listing, screenshots, age rating, review notes (ID-455)
  python scripts/app_store_connect.py testers             an internal TestFlight group with Andrew in it (ID-465)
  python scripts/app_store_connect.py age-rating          every age rating question and its answer, read only (ID-695)
  python scripts/app_store_connect.py waiting             everything waiting at Apple, beta builds included, read only (ID-1256)
  python scripts/app_store_connect.py whats-new --build N --notes FILE   a build's TestFlight notes (ID-432)
  python scripts/app_store_connect.py attach-build --build N   the build the App Store version is submitted with (ID-436)
  python scripts/app_store_connect.py has-build --build N      whether Apple already has that build number (ID-468)
  python scripts/app_store_connect.py promote --build N --to alpha|beta|production [--dry-run]   Play's tracks, on the App Store (ID-468)
  python scripts/app_store_connect.py note-certificates --to FILE        the team's certificates before a CI archive (ID-469)
  python scripts/app_store_connect.py revoke-new-certificates --since FILE   the Development ones this run made, revoked (ID-469, ID-941)

--check reads and checks every file and says what it would send, and sends nothing; it needs no key.
Otherwise the key comes from the environment, as release.yml's iOS job has it (ID-463):
APP_STORE_CONNECT_KEY_ID, APP_STORE_CONNECT_ISSUER_ID and APP_STORE_CONNECT_API_KEY (the .p8 text).

What the API can't do stays by hand: the App Privacy answers, and attaching the demo video.
Needs PyJWT with cryptography, and requests, at the versions the workflows pin.
"""
import argparse
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_STORE = os.path.join(ROOT, 'app-store')
BUNDLE_ID = 'com.exponentiallydigital.cfgpiawg'
LOCALE = 'en-AU'
# The fields a language has of its own in its listing.md, with Apple's limits.
OWN_FIELDS = {'Name': 30, 'Subtitle': 30, 'Promotional text': 170, 'Keywords': 100}
BASE = 'https://api.appstoreconnect.apple.com'

# App Store Connect's own ids for the categories listing.md names.
CATEGORIES = {'Utilities': 'UTILITIES', 'Productivity': 'PRODUCTIVITY'}

# Screenshot folders and the display slot each one fills (scripts/app-store-screenshots.py).
SCREENSHOT_SETS = [('iphone', 'APP_IPHONE_67'), ('ipad', 'APP_IPAD_PRO_3GEN_129')]

# What a person calls each slot, in the run's log (ID-1339).
DEVICES = {'APP_IPHONE_67': 'iPhone', 'APP_IPAD_PRO_3GEN_129': 'iPad'}

# Version states whose metadata can still be changed.
EDITABLE = {'PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'INVALID_BINARY'}

# The age rating questions (privacy_and_age_rating.md: every one None or No, so 4+). Only those the
# API returns are sent, so a question Apple adds or drops can't fail the run.
AGE_NONE = [
    'alcoholTobaccoOrDrugUseOrReferences', 'contests', 'gamblingSimulated', 'gunsOrOtherWeapons',
    'horrorOrFearThemes', 'matureOrSuggestiveThemes', 'medicalOrTreatmentInformation',
    'profanityOrCrudeHumor', 'sexualContentGraphicAndNudity', 'sexualContentOrNudity',
    'violenceCartoonOrFantasy', 'violenceRealistic', 'violenceRealisticProlongedGraphicOrSadistic',
]
AGE_NO = [
    'advertising', 'ageAssurance', 'datingAndRelationships', 'gambling', 'healthOrWellnessTopics', 'lootBox', 'messagingAndChat',
    'parentalControls', 'sharedLocation', 'socialMedia', 'socialMediaAgeRestricted', 'unrestrictedWebAccess', 'userGeneratedContent',
]
# The declaration's other attributes: overrides and extra information, not questions, so left as they are.
AGE_NOT_ASKED = {
    'ageRatingOverride', 'ageRatingOverrideV2', 'developerAgeRatingInfoUrl', 'gracRatingClassificationNumber',
    'kidsAgeBand', 'koreaAgeRatingOverride',
}


def age_answers(present):
    """The answers to the age rating questions Apple's declaration [present]s, and the questions it has that
    this script doesn't know (ID-510): Apple added two about social media in 2026, found only at submission."""
    answers = {k: 'NONE' for k in AGE_NONE if k in present}
    answers.update({k: False for k in AGE_NO if k in present})
    unknown = sorted(set(present) - set(AGE_NONE) - set(AGE_NO) - AGE_NOT_ASKED)
    return answers, unknown


def age_rating_lines(present):
    """One line for each attribute of the declaration Apple returns, [present], with its current answer, marking each
    one this script doesn't know: two questions about social media were first heard of from a listing run (ID-695)."""
    known = set(AGE_NONE) | set(AGE_NO) | AGE_NOT_ASKED
    return [f'{name}: {json.dumps(present[name])}' + ('' if name in known else '   <- not answered by this script')
            for name in sorted(present)]


def die(message):
    print(f'::error::{message}')
    sys.exit(1)


def lasted(seconds):
    """[seconds] in words: '41 s', '3 min 5 s'."""
    minutes, rest = divmod(round(seconds), 60)
    return f'{minutes} min {rest} s' if minutes else f'{rest} s'


def summarise(text):
    """[text], Markdown, on the run's own page, when GitHub gives a file for it."""
    path = os.environ.get('GITHUB_STEP_SUMMARY')
    if path:
        with open(path, 'a', encoding='utf-8') as f:
            f.write(text + '\n')


# ── The files ──────────────────────────────────────────────────────────────────────────────

def read(name):
    with open(os.path.join(APP_STORE, name), encoding='utf-8') as f:
        return f.read()


def listing_fields(text):
    """listing.md's values: the first line under each `## Heading (limit)`, keyed by the heading."""
    fields = {}
    for m in re.finditer(r'^## ([^\n(]+?)\s*(?:\([^)]*\))?\n\n([^\n]+)', text, re.M):
        fields[m.group(1).strip()] = m.group(2).strip()
    return fields


def review_notes(text):
    """review_notes.md below its first `---` line: the text App Review reads, as it is."""
    parts = re.split(r'^---\s*$', text, maxsplit=1, flags=re.M)
    if len(parts) != 2:
        die('app-store/review_notes.md has no --- line above the notes')
    return parts[1].strip()


def gather():
    fields = listing_fields(read('listing.md'))
    need = ['Name', 'Subtitle', 'Promotional text', 'Keywords', 'Primary category', 'Secondary category',
            'Support URL', 'Marketing URL', 'Privacy policy URL', 'Copyright']
    missing = [n for n in need if n not in fields]
    if missing:
        die(f'app-store/listing.md is missing {", ".join(missing)}')
    for n in ('Primary category', 'Secondary category'):
        if fields[n] not in CATEGORIES:
            die(f'{n} "{fields[n]}" is not one of {", ".join(CATEGORIES)}')
    plan = {
        'fields': fields,
        'description': read('description.md').strip(),
        'notes': review_notes(read('review_notes.md')),
    }
    plan['others'] = {locale: other_language(folder) for locale, folder in other_locales().items()}
    if '[VIDEO LINK]' in plan['notes']:
        die('app-store/review_notes.md still has the [VIDEO LINK] placeholder')
    plan['screenshots'] = screenshot_sets('')
    if not os.path.isfile(IAP_SCREENSHOT):
        die('no app-store/screenshots/iap-review.png: run test/release/paywall_screenshot_test.dart (its header says how)')
    return plan


def other_locales():
    """The listing's other languages, with the folder under app-store/ each takes its text from (ID-1048). Read only when a
    listing is made: a promotion checks out this script alone (promote.yml), without the list (ID-1092)."""
    with open(os.path.join(ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
        languages = json.load(f).values()
    return {locale: l['storeFolder'] for l in languages if l['storeFolder'] for locale in l['appStore']}


def screenshot_sets(folder):
    """The screenshots under app-store/<folder>/screenshots/, by the display slot each set fills."""
    sets = {}
    for device, slot in SCREENSHOT_SETS:
        shown = '/'.join(p for p in ('app-store', folder, 'screenshots', device) if p)
        d = os.path.join(APP_STORE, folder, 'screenshots', device)
        files = sorted(os.path.join(d, f) for f in os.listdir(d) if f.endswith('.png')) if os.path.isdir(d) else []
        if not files:
            die(f'no screenshots in {shown}: run scripts/app-store-screenshots.py')
        sets[slot] = files
    return sets


def other_language(folder):
    """app-store/<folder>'s own fields, description and screenshots."""
    fields = listing_fields(read(os.path.join(folder, 'listing.md')))
    for name, limit in OWN_FIELDS.items():
        if name not in fields:
            die(f'app-store/{folder}/listing.md is missing {name}')
        if len(fields[name]) > limit:
            die(f'app-store/{folder}/listing.md: {name} is {len(fields[name])} characters; Apple takes {limit}')
    description = read(os.path.join(folder, 'description.md')).strip()
    if not description or len(description) > 4000:
        die(f'app-store/{folder}/description.md is {len(description)} characters; Apple takes 1 to 4,000')
    return {'fields': fields, 'description': description, 'screenshots': screenshot_sets(folder)}


def show(plan):
    f = plan['fields']
    for n in ('Name', 'Subtitle', 'Promotional text', 'Keywords', 'Primary category', 'Secondary category',
              'Support URL', 'Marketing URL', 'Privacy policy URL', 'Copyright'):
        print(f'  {n}: {f[n]}')
    print(f'  Description: {len(plan["description"])} characters')
    print(f'  Review notes: {len(plan["notes"])} characters')
    for slot, files in plan['screenshots'].items():
        print(f'  {slot}: {len(files)} screenshots')
    for locale, other in plan['others'].items():
        print(f'  {locale}: description {len(other["description"])} characters, name "{other["fields"]["Name"]}", '
              f'subtitle "{other["fields"]["Subtitle"]}"')
    print(f'  {IAP_PRODUCT}: review screenshot {os.path.basename(IAP_SCREENSHOT)}')


# ── The API ────────────────────────────────────────────────────────────────────────────────

class Api:
    def __init__(self):
        import jwt  # PyJWT
        import requests
        self._jwt, self._http = jwt, requests
        self.key_id = os.environ.get('APP_STORE_CONNECT_KEY_ID', '')
        self.issuer = os.environ.get('APP_STORE_CONNECT_ISSUER_ID', '')
        self.key = os.environ.get('APP_STORE_CONNECT_API_KEY', '')
        missing = [n for n, v in (('APP_STORE_CONNECT_KEY_ID', self.key_id), ('APP_STORE_CONNECT_ISSUER_ID', self.issuer),
                                  ('APP_STORE_CONNECT_API_KEY', self.key)) if not v]
        if missing:
            die(f'these are empty: {", ".join(missing)} (ID-463)')

    def _token(self):
        now = int(time.time())
        claims = {'iss': self.issuer, 'iat': now, 'exp': now + 1100, 'aud': 'appstoreconnect-v1'}
        return self._jwt.encode(claims, self.key, algorithm='ES256', headers={'kid': self.key_id, 'typ': 'JWT'})

    def call(self, method, path, body=None, params=None):
        url = path if path.startswith('http') else BASE + path
        r = self._http.request(method, url, json=body, params=params, timeout=60,
                               headers={'Authorization': f'Bearer {self._token()}'})
        if r.status_code >= 400:
            die(f'{method} {path}: HTTP {r.status_code} {r.text[:1500]}')
        return r.json() if r.content else {}

    def get(self, path, **params):
        return self.call('GET', path, params=params or None)

    def patch(self, kind, id_, attributes=None, relationships=None):
        data = {'type': kind, 'id': id_}
        if attributes:
            data['attributes'] = attributes
        if relationships:
            data['relationships'] = relationships
        return self.call('PATCH', f'/v1/{kind}/{id_}', {'data': data})

    def post(self, kind, attributes, relationships):
        data = {'type': kind, 'relationships': relationships}
        if attributes:
            data['attributes'] = attributes
        return self.call('POST', f'/v1/{kind}', {'data': data})['data']


def rel(kind, id_):
    return {'data': {'type': kind, 'id': id_}}


def app_id(api):
    apps = api.get('/v1/apps', **{'filter[bundleId]': BUNDLE_ID})['data']
    if not apps:
        die(f'no App Store Connect app for {BUNDLE_ID} (ID-427)')
    return apps[0]['id']


def editable_app_info(api, app):
    infos = api.get(f'/v1/apps/{app}/appInfos')['data']
    done = {'READY_FOR_DISTRIBUTION', 'READY_FOR_SALE', 'REPLACED_WITH_NEW_INFO'}
    for info in infos:
        state = info['attributes'].get('state') or info['attributes'].get('appStoreState')
        if state not in done:
            return info['id']
    return infos[0]['id']


def editable_version(api, app, version_string):
    versions = api.get(f'/v1/apps/{app}/appStoreVersions', **{'filter[platform]': 'IOS'})['data']
    for v in versions:
        a = v['attributes']
        if (a.get('appVersionState') or a.get('appStoreState')) in EDITABLE:
            return v['id']
    print(f'  no editable version: creating {version_string}')
    return api.post('appStoreVersions', {'platform': 'IOS', 'versionString': version_string},
                    {'app': rel('apps', app)})['id']


def localization(api, path, kind, parent_kind, parent_id, create, locale=LOCALE):
    """The [locale] localization under [path], made with [create]'s attributes when there isn't one."""
    for loc in api.get(path)['data']:
        if loc['attributes'].get('locale') == locale:
            return loc['id']
    return api.post(kind, {'locale': locale, **create}, {parent_kind: rel(parent_kind + 's', parent_id)})['id']


def pubspec_version():
    with open(os.path.join(ROOT, 'pubspec.yaml'), encoding='utf-8') as f:
        m = re.search(r'^version:\s*([0-9.]+)\+(\d+)', f.read(), re.M)
    if not m:
        die('no version in pubspec.yaml')
    return m.group(1), m.group(2)


class Pictures:
    """The pictures sent to one place, and how to read, replace and order them, until Apple has finished with each."""

    def __init__(self, api, label, path, kind, parent):
        self.api, self.label, self.path, self.kind, self.parent = api, label, path, kind, parent
        self.sent = []  # [its id, its file, when it was sent, how often it was sent again]
        self.kept = 0  # how many of them Apple had already

    def send(self, file, clock=time.monotonic):
        self.sent.append([upload(self.api, file, self.kind, *self.parent), file, clock(), 0])

    def keep(self, id_, file, clock=time.monotonic):
        """One that Apple has already: it keeps its place in the order, and is waited for as the others are."""
        self.sent.append([id_, file, clock(), 0])

    def put_in_order(self):
        self.api.call('PATCH', f'/v1/appScreenshotSets/{self.parent[2]}/relationships/appScreenshots',
                      {'data': [{'type': self.kind, 'id': s[0]} for s in self.sent]})

    def unfinished(self):
        """[(its place in [sent], Apple's state for it)] for each picture that isn't COMPLETE; one Apple doesn't list is MISSING."""
        found = self.api.get(self.path).get('data') or []
        states = {p['id']: ((p['attributes'].get('assetDeliveryState') or {}).get('state') or 'NO STATE')
                  for p in (found if isinstance(found, list) else [found])}
        return [(i, states.get(s[0], 'MISSING')) for i, s in enumerate(self.sent) if states.get(s[0]) != 'COMPLETE']

    def send_again(self, i, state, clock):
        """Replaces picture [i], in its own place: Apple shows a set in its order, and puts a new picture last."""
        old, file, _, times = self.sent[i]
        if state != 'MISSING':
            self.api.call('DELETE', f'/v1/{self.kind}/{old}')
        self.sent[i] = [upload(self.api, file, self.kind, *self.parent), file, clock(), times + 1]
        if self.kind == 'appScreenshots' and len(self.sent) > 1:
            self.put_in_order()


def is_ours(picture, file):
    """Whether Apple's [picture] is [file] and is finished with, by the checksum that was given when it was sent (ID-1350)."""
    attributes = picture['attributes']
    state = (attributes.get('assetDeliveryState') or {}).get('state')
    with open(file, 'rb') as f:
        return state == 'COMPLETE' and attributes.get('sourceFileChecksum') == hashlib.md5(f.read()).hexdigest()


# How long Apple gets to finish with a picture before it is sent again, how often that is done, and how long the whole wait may take:
# sending all of them took 15 minutes on 2026-12-27, and the workflow's job may run for 45.
PICTURE_STUCK, PICTURE_TIMES, PICTURE_LIMIT = 8 * 60, 2, 25 * 60


def wait_for_pictures(groups, clock=time.monotonic, sleep=time.sleep):
    """Returns only when Apple reports every picture COMPLETE, since a version with one that isn't is refused (ID-1267): on
    2026-12-27 one had stopped at UPLOAD_COMPLETE and held up the release. One that failed or stopped is sent again, by name."""
    start, waiting = clock(), [g for g in groups if g.sent]
    said = start
    total = sum(len(g.sent) for g in waiting)
    print(f'  waiting for Apple to finish with {total} pictures')
    while waiting:
        left = [(g, g.unfinished()) for g in waiting]
        waiting = [g for g, pictures in left if pictures]
        named = [f'{g.label} {os.path.basename(g.sent[i][1])}: {state}' for g, pictures in left for i, state in pictures]
        if waiting and clock() - start > PICTURE_LIMIT:
            die(f'Apple has not finished with {len(named)} of {total} pictures after {PICTURE_LIMIT // 60} minutes: {"; ".join(named[:10])}')
        if waiting and clock() - said >= 30:
            said = clock()
            print(f'  {len(named)} of {total} pictures still to come, after {lasted(said - start)}')
        for g, pictures in left:
            for i, state in pictures:
                _, file, at, times = g.sent[i]
                if state not in ('FAILED', 'MISSING') and clock() - at < PICTURE_STUCK:
                    continue
                name = f'{g.label} {os.path.basename(file)}'
                if times == PICTURE_TIMES:
                    die(f'{name} is {state} after being sent {times + 1} times, so the App Store version would be refused')
                print(f'::warning::{name} stopped at {state}, so it is sent again')
                g.send_again(i, state, clock)
        if waiting:
            sleep(20)
    print(f'  Apple has finished with all {total} pictures, after {lasted(clock() - start)}')


def upload_screenshots(api, version_loc, slot, files, locale=LOCALE, count=''):
    """[files] as the version's pictures for [slot]: the Pictures to wait for. Those Apple has already are kept, and only the
    others are sent (ID-1350). One whose checksum isn't given back counts as changed. [count] says how far the run is."""
    sets = api.get(f'/v1/appStoreVersionLocalizations/{version_loc}/appScreenshotSets')['data']
    found = [s for s in sets if s['attributes'].get('screenshotDisplayType') == slot]
    if found:
        set_id = found[0]['id']
        there = api.get(f'/v1/appScreenshotSets/{set_id}/appScreenshots')['data']
    else:
        there = []
        set_id = api.post('appScreenshotSets', {'screenshotDisplayType': slot},
                          {'appStoreVersionLocalization': rel('appStoreVersionLocalizations', version_loc)})['id']
    pictures = Pictures(api, f'{locale}, {DEVICES.get(slot, slot)}', f'/v1/appScreenshotSets/{set_id}/appScreenshots', 'appScreenshots',
                        ('appScreenshotSet', 'appScreenshotSets', set_id))
    kept = {}
    for path in files:
        same = next((p['id'] for p in there if p['id'] not in kept.values() and is_ours(p, path)), None)
        if same:
            kept[path] = same
    for old in there:
        if old['id'] not in kept.values():
            api.call('DELETE', f'/v1/appScreenshots/{old["id"]}')
    for path in files:
        if path in kept:
            pictures.keep(kept[path], path)
        else:
            pictures.send(path)
    # A new picture goes last, so the set is in our order only when those kept come first, in the order they were in.
    wanted, left = [s[0] for s in pictures.sent], [p['id'] for p in there if p['id'] in kept.values()]
    if wanted[:len(left)] != left:
        pictures.put_in_order()
    pictures.kept = len(kept)
    print(f'  {pictures.label}: {len(kept)} kept, {len(files) - len(kept)} sent{count}')
    return pictures


def cmd_listing(args):
    plan = gather()
    show(plan)
    if args.check:
        print('::notice::Check only: every file reads, and nothing was sent to App Store Connect.')
        return
    api = Api()
    app = app_id(api)
    version_string, _ = pubspec_version()
    began, done = time.monotonic(), []
    try:
        localizations = publish_listing(api, app, plan, version_string)
        done.append(f'the text of {len(localizations)} listings')
        print(f"  {len(localizations)} listings' text: {lasted(time.monotonic() - began)}")
        sent = upload_all_screenshots(api, plan, localizations, done)
        wait_for_pictures(sent + [upload_iap_screenshot(api, app)])
    except BaseException:
        # Apple has no undo, unlike Google Play, so a run that stops says what it had changed (ID-1339).
        print(f'::error::Stopped part way, after {lasted(time.monotonic() - began)}. In App Store Connect already: '
              f'{" and ".join(done) or "perhaps some of the text, and no pictures"}. Running this again sends what is left.')
        raise
    summarise(f'Text, pictures and Apple\'s own work on them took {lasted(time.monotonic() - began)}.')
    print('::notice::The listing is in App Store Connect. Left by hand: App Privacy, and the demo video.')


def upload_all_screenshots(api, plan, localizations, done=None):
    """Each language's screenshots under its own localization of the version (ID-1080): the Pictures to wait for. [done] has the
    number of sets that are sent as its last entry, for a run that stops part way."""
    began, sent, rows = time.monotonic(), [], []
    sets = {locale: plan['screenshots'] if locale == LOCALE else plan['others'][locale]['screenshots'] for locale in localizations}
    total, before = sum(map(len, sets.values())), list(done or [])
    for locale, version_loc in localizations.items():
        since, own = time.monotonic(), []
        for slot, files in sets[locale].items():
            own.append(upload_screenshots(api, version_loc, slot, files, locale, f' ({len(sent) + len(own) + 1} of {total})'))
            if done is not None:
                done[:] = [*before, f'the pictures of {len(sent) + len(own)} of {total} sets']
        sent += own
        rows.append(f'| {locale} | {"; ".join(f"{p.label.split(", ")[1]} {p.kept} kept, {len(p.sent) - p.kept} sent" for p in own)} '
                    f'| {lasted(time.monotonic() - since)} |')
    kept = sum(p.kept for p in sent)
    print(f'  pictures: {kept} kept and {sum(len(p.sent) for p in sent) - kept} sent, in {lasted(time.monotonic() - began)}')
    summarise('### App Store listing\n\n| Language | Pictures | Took |\n| --- | --- | --- |\n' + '\n'.join(rows) + '\n')
    return sent


def publish_listing(api, app, plan, version_string):
    """Everything but the files: app info, age rating, the version's text and the review notes. Returns
    the version's localization of each language, which that language's screenshots go under."""
    f = plan['fields']
    # First, because a new version is what unlocks the app info once the app is on sale: until there is
    # one, Apple refuses any change to the name, subtitle or privacy policy URL (ID-549).
    version = editable_version(api, app, version_string)
    # The version number is pubspec.yaml's, as on Play, and as the build it is submitted with carries:
    # App Store Connect made the record at 1.0 (2026-10-21).
    api.patch('appStoreVersions', version, {'copyright': f['Copyright'], 'versionString': version_string})
    print(f'  version {version_string}, copyright {f["Copyright"]}')

    # privacy_and_age_rating.md, Content rights: Andrew's answer, 2026-10-21.
    api.patch('apps', app, {'contentRightsDeclaration': 'DOES_NOT_USE_THIRD_PARTY_CONTENT'})
    print('  content rights: no third-party content')

    info = editable_app_info(api, app)
    loc = localization(api, f'/v1/appInfos/{info}/appInfoLocalizations', 'appInfoLocalizations', 'appInfo', info,
                       {'name': f['Name']})
    api.patch('appInfoLocalizations', loc, {'name': f['Name'], 'subtitle': f['Subtitle'],
                                            'privacyPolicyUrl': f['Privacy policy URL']})
    api.patch('appInfos', info, relationships={
        'primaryCategory': rel('appCategories', CATEGORIES[f['Primary category']]),
        'secondaryCategory': rel('appCategories', CATEGORIES[f['Secondary category']]),
    })
    print('  name, subtitle, privacy policy URL and categories set')

    age = api.get(f'/v1/appInfos/{info}/ageRatingDeclaration')['data']
    answers, unknown = age_answers(age.get('attributes', {}))
    api.patch('ageRatingDeclarations', age['id'], answers)
    print(f'  age rating: {len(answers)} questions answered None or No')
    if unknown:
        print(f'::warning::Apple asks age rating questions this script does not answer: {", ".join(unknown)}. '
              'Answer them in App Store Connect, then add them to AGE_NONE or AGE_NO.')

    vloc = localization(api, f'/v1/appStoreVersions/{version}/appStoreVersionLocalizations',
                        'appStoreVersionLocalizations', 'appStoreVersion', version, {})
    api.patch('appStoreVersionLocalizations', vloc, {
        'description': plan['description'], 'keywords': f['Keywords'], 'promotionalText': f['Promotional text'],
        'supportUrl': f['Support URL'], 'marketingUrl': f['Marketing URL'],
    })
    print('  description, keywords, promotional text and URLs set')

    # Each other language: its own name, words and screenshots, and the shared URLs (ID-1048, ID-1080, ID-1245).
    localizations = {LOCALE: vloc}
    for locale, other in plan['others'].items():
        own = other['fields']
        info_loc = localization(api, f'/v1/appInfos/{info}/appInfoLocalizations', 'appInfoLocalizations', 'appInfo', info,
                                {'name': own['Name']}, locale)
        api.patch('appInfoLocalizations', info_loc, {'name': own['Name'], 'subtitle': own['Subtitle'],
                                                     'privacyPolicyUrl': f['Privacy policy URL']})
        other_vloc = localization(api, f'/v1/appStoreVersions/{version}/appStoreVersionLocalizations',
                                  'appStoreVersionLocalizations', 'appStoreVersion', version, {}, locale)
        api.patch('appStoreVersionLocalizations', other_vloc, {
            'description': other['description'], 'keywords': own['Keywords'], 'promotionalText': own['Promotional text'],
            'supportUrl': f['Support URL'], 'marketingUrl': f['Marketing URL'],
        })
        localizations[locale] = other_vloc
        print(f'  {locale}: name, subtitle, description, keywords, promotional text and URLs set')

    review = {'notes': plan['notes'], 'demoAccountRequired': False}
    for key, env in (('contactFirstName', 'APP_REVIEW_FIRST_NAME'), ('contactLastName', 'APP_REVIEW_LAST_NAME'),
                     ('contactEmail', 'APP_REVIEW_EMAIL'), ('contactPhone', 'APP_REVIEW_PHONE')):
        if os.environ.get(env):
            review[key] = os.environ[env]
    existing = api.get(f'/v1/appStoreVersions/{version}/appStoreReviewDetail').get('data')
    if existing:
        api.patch('appStoreReviewDetails', existing['id'], review)
        print(f'  review notes set{"" if "contactPhone" in review else "; no APP_REVIEW_PHONE, so the contact phone is left as it is"}')
    elif 'contactPhone' in review:
        api.post('appStoreReviewDetails', review, {'appStoreVersion': rel('appStoreVersions', version)})
        print('  review notes and contact set')
    else:
        # Apple won't make the review details without a phone, in the form +61 4xx xxx xxx (2026-10-20).
        print('::warning::No APP_REVIEW_PHONE secret, so the review notes and contact were not set. Add it, '
              'with the country code (+61 ...), and run this again.')
    return localizations


IAP_PRODUCT = 'lifetime_unlock'
IAP_SCREENSHOT = os.path.join(APP_STORE, 'screenshots', 'iap-review.png')


def upload(api, path, kind, relationship, rel_kind, parent_id):
    """One file through App Store Connect's upload operations, for [kind] (a screenshot of some sort). Returns its id."""
    with open(path, 'rb') as f:
        data = f.read()
    item = api.post(kind, {'fileName': os.path.basename(path), 'fileSize': len(data)},
                    {relationship: rel(rel_kind, parent_id)})
    send_parts(api, item, data, path)
    api.patch(kind, item['id'], {'uploaded': True, 'sourceFileChecksum': hashlib.md5(data).hexdigest()})
    return item['id']


def send_parts(api, item, data, path):
    """[data], in the parts and to the addresses that Apple asked for in [item]."""
    for op in item['attributes']['uploadOperations']:
        chunk = data[op['offset']:op['offset'] + op['length']]
        headers = {h['name']: h['value'] for h in op.get('requestHeaders', [])}
        r = api._http.request(op['method'], op['url'], data=chunk, headers=headers, timeout=120)
        if r.status_code >= 400:
            die(f'uploading {path}: HTTP {r.status_code} {r.text[:500]}')


def upload_iap_screenshot(api, app):
    """The paywall, drawn by test/release/paywall_screenshot_test.dart, as the in-app purchase's
    review screenshot (ID-454), replacing one already there unless it is the same: the Pictures to wait for."""
    found = api.get(f'/v1/apps/{app}/inAppPurchasesV2', **{'filter[productId]': IAP_PRODUCT})['data']
    if not found:
        die(f'no in-app purchase {IAP_PRODUCT} (ID-464)')
    iap = found[0]['id']
    old = api.get(f'/v2/inAppPurchases/{iap}/appStoreReviewScreenshot').get('data')
    same = bool(old) and is_ours(old, IAP_SCREENSHOT)
    if old and not same:
        api.call('DELETE', f'/v1/inAppPurchaseAppStoreReviewScreenshots/{old["id"]}')
    picture = Pictures(api, IAP_PRODUCT, f'/v2/inAppPurchases/{iap}/appStoreReviewScreenshot', 'inAppPurchaseAppStoreReviewScreenshots',
                       ('inAppPurchaseV2', 'inAppPurchases', iap))
    if same:
        picture.keep(old['id'], IAP_SCREENSHOT)
    else:
        picture.send(IAP_SCREENSHOT)
    print(f'  {IAP_PRODUCT}: review screenshot {"kept" if same else "sent"}')
    return picture


# The states that mean App Review has a language of the purchase. Any other, known or not, is reported (ID-1139).
WITH_APPLE = {'WAITING_FOR_REVIEW', 'APPROVED'}
# What Apple's API calls a language that is waiting for its review as well as one never sent: on 2026-12-26 it said this for
# Chinese while App Store Connect's page said "Waiting for Review". So it is a warning, and the release report reads the page
# (Andrew, 2026-12-27, ID-1209). A refused language, or a state not known here, still fails the run.
DRAFT = 'PREPARE_FOR_SUBMISSION'


def unsent_iap_languages(api, app):
    """The unlock purchase's languages App Review does not have, as "locale (STATE)", printing every language read. A new
    language of the purchase doesn't go to App Review with the app version: Chinese stayed behind 0.8.261 until it was
    sent by hand (ID-1139). No languages at all stops the run, so an answer of another shape can't pass as all sent."""
    found = api.get(f'/v1/apps/{app}/inAppPurchasesV2', **{'filter[productId]': IAP_PRODUCT})['data']
    if not found:
        die(f'no in-app purchase {IAP_PRODUCT} (ID-464)')
    listed = api.get(f'/v2/inAppPurchases/{found[0]["id"]}/inAppPurchaseLocalizations', limit=200)['data']
    if not listed:
        die(f'Apple returned no languages for the purchase {IAP_PRODUCT}, so whether App Review has them is unknown (ID-1139)')
    read = sorted((l['attributes'].get('locale') or '?', l['attributes'].get('state') or 'no state') for l in listed)
    print('  the purchase\'s languages: ' + ', '.join(f'{locale} {state}' for locale, state in read))
    # Apple lists an approved language twice once the purchase has a draft, so one copy with App Review is enough (ID-1200).
    sent = {locale for locale, state in read if state in WITH_APPLE}
    return [f'{locale} ({state})' for locale, state in read if locale not in sent]


class ReadOnly:
    """[api] with everything but GET taken away, for a command that must change nothing."""

    def __init__(self, api):
        self.get = api.get


WAITING = {'WAITING_FOR_REVIEW', 'IN_REVIEW', 'WAITING_FOR_EXPORT_COMPLIANCE', 'PENDING_APPLE_RELEASE', 'PROCESSING_FOR_DISTRIBUTION',
           'PROCESSING_FOR_APP_STORE'}


def waiting_at_apple(api, app):
    """What Apple has and has not decided: one line for each app version, beta build and purchase wording, and lines that
    start with "?" for what Apple's API doesn't settle. On 2026-12-26 two were reported and four were waiting: the text of
    App Store Connect's page leaves its beta rows out (ID-1256)."""
    lines, unsure = [], []
    for v in api.get(f'/v1/apps/{app}/appStoreVersions', **{'filter[platform]': 'IOS', 'limit': 200})['data']:
        state = v['attributes'].get('appVersionState') or v['attributes'].get('appStoreState')
        if state in WAITING:
            lines.append(f'app version {v["attributes"].get("versionString")}: {state}')
    # Newest first, and only those a tester could still get: an expired build's review no longer matters.
    builds = api.get('/v1/builds', **{'filter[app]': app, 'filter[expired]': 'false', 'sort': '-uploadedDate', 'limit': 200,
                                      'include': 'buildBetaDetail'})
    details = {d['id']: d['attributes'].get('externalBuildState') for d in builds.get('included', []) if d['type'] == 'buildBetaDetails'}
    for b in builds['data']:
        detail = ((b.get('relationships') or {}).get('buildBetaDetail') or {}).get('data') or {}
        state = details.get(detail.get('id'))
        if state is None:
            unsure.append(f'? beta build {b["attributes"].get("version")}: Apple gave no TestFlight state')
        elif state in ('WAITING_FOR_BETA_REVIEW', 'IN_BETA_REVIEW'):
            lines.append(f'beta build {b["attributes"].get("version")}: {state}')
    for p in api.get(f'/v1/apps/{app}/inAppPurchasesV2', **{'filter[productId]': IAP_PRODUCT})['data']:
        listed = api.get(f'/v2/inAppPurchases/{p["id"]}/inAppPurchaseLocalizations', limit=200)['data']
        for locale, state in sorted((l['attributes'].get('locale') or '?', l['attributes'].get('state') or 'no state') for l in listed):
            if state in ('WAITING_FOR_REVIEW', 'IN_REVIEW'):
                lines.append(f'purchase wording {locale}: {state}')
            elif state != 'APPROVED':
                # The API says PREPARE_FOR_SUBMISSION of one that is waiting, too (ID-1209).
                unsure.append(f'? purchase wording {locale}: {state}. Read it on the purchase\'s page')
    return lines, unsure


def cmd_waiting(args, api=None):
    """Lists what is waiting at Apple, and changes nothing."""
    api = ReadOnly(api or Api())
    lines, unsure = waiting_at_apple(api, app_id(api))
    print(f'Waiting at Apple: {len(lines)}')
    for line in lines + unsure:
        print(f'  {line}')


def cmd_age_rating(args, api=None):
    """Reads the age rating declaration and prints it. Sends nothing."""
    api = api or Api()
    info = editable_app_info(api, app_id(api))
    for line in age_rating_lines(api.get(f'/v1/appInfos/{info}/ageRatingDeclaration')['data'].get('attributes', {})):
        print(line)


def cmd_testers(args):
    api = Api()
    app = app_id(api)
    email = os.environ.get('TESTFLIGHT_TESTER_EMAIL', '')
    if not email:
        die('TESTFLIGHT_TESTER_EMAIL is empty')
    groups = [g for g in api.get(f'/v1/apps/{app}/betaGroups')['data'] if g['attributes'].get('isInternalGroup')]
    if groups:
        group = groups[0]['id']
    else:
        group = api.post('betaGroups', {'name': 'Internal', 'isInternalGroup': True, 'hasAccessToAllBuilds': True},
                         {'app': rel('apps', app)})['id']
        print('  internal group "Internal" made, with every build')
    in_group = api.get(f'/v1/betaGroups/{group}/betaTesters')['data']
    if any(t['attributes'].get('email', '').lower() == email.lower() for t in in_group):
        print(f'  {email} is already a tester')
        return
    known = api.get('/v1/betaTesters', **{'filter[email]': email})['data']
    if known:
        api.call('POST', f'/v1/betaGroups/{group}/relationships/betaTesters',
                 {'data': [{'type': 'betaTesters', 'id': known[0]['id']}]})
    else:
        api.post('betaTesters', {'email': email, 'firstName': os.environ.get('APP_REVIEW_FIRST_NAME', ''),
                                 'lastName': os.environ.get('APP_REVIEW_LAST_NAME', '')},
                 {'betaGroups': {'data': [{'type': 'betaGroups', 'id': group}]}})
    print(f'  {email} added to the internal group')


def notes_by_locale(path):
    """The release's note for each App Store language (ID-1097): the English file at [path], and beside it the one
    tool/release_notes.dart wrote for each other language under its Google Play locale."""
    def text(file):
        if not os.path.isfile(file):
            die(f'{file} is not there: tool/release_notes.dart writes it')
        with open(file, encoding='utf-8') as f:
            found = f.read().strip()
        if not found:
            die(f'{file} is empty')
        return found

    notes = {LOCALE: text(path)}
    with open(os.path.join(ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
        languages = json.load(f).values()
    for language in languages:
        if language['storeFolder']:
            own = text(os.path.join(os.path.dirname(path), 'whatsnew-' + language['googlePlay'][0]))
            notes.update({locale: own for locale in language['appStore']})
    return notes


def cmd_whats_new(args):
    notes = notes_by_locale(args.notes)
    api = Api()
    app = app_id(api)
    # Apple takes some minutes to process an upload before the build can carry notes.
    build = None
    for _ in range(40):
        found = api.get('/v1/builds', **{'filter[app]': app, 'filter[version]': args.build})['data']
        if found and found[0]['attributes'].get('processingState') == 'VALID':
            build = found[0]
            break
        state = found[0]['attributes'].get('processingState') if found else 'not there yet'
        print(f'  build {args.build}: {state}; waiting')
        time.sleep(60)
    if not build:
        die(f'build {args.build} did not finish processing in 40 minutes')
    a = build['attributes']
    # ID-430: Info.plist answers the encryption question, so a processed build carries the answer.
    print(f'  build {args.build}: usesNonExemptEncryption = {a.get("usesNonExemptEncryption")}')
    there = {l['attributes'].get('locale'): l['id']
             for l in api.get(f'/v1/builds/{build["id"]}/betaBuildLocalizations')['data']}
    for locale, note in notes.items():
        if locale in there:
            api.patch('betaBuildLocalizations', there[locale], {'whatsNew': note})
        else:
            api.post('betaBuildLocalizations', {'locale': locale, 'whatsNew': note}, {'build': rel('builds', build['id'])})
        print(f'  build {args.build}: TestFlight notes set for {locale} ({len(note)} characters)')


def cmd_attach_build(args):
    """The processed build [args.build] becomes the one the App Store version is submitted with (ID-436).
    Apple takes only a build whose version number is the version's, so a mismatch stops here."""
    api = Api()
    app = app_id(api)
    build, build_version = processed_build(api, app, args.build)
    version_string, _ = pubspec_version()
    version = editable_version(api, app, version_string)
    store_version = api.get(f'/v1/appStoreVersions/{version}')['data']['attributes']['versionString']
    if store_version != build_version:
        die(f'the App Store version is {store_version} and build {args.build} is {build_version}; they must match')
    api.call('PATCH', f'/v1/appStoreVersions/{version}/relationships/build', {'data': {'type': 'builds', 'id': build['id']}})
    print(f'  build {args.build} ({build_version}) attached to App Store version {store_version}')


def processed_build(api, app, number):
    """Build [number] once Apple has processed it, and its version number, such as 0.8.164."""
    found = api.get('/v1/builds', **{'filter[app]': app, 'filter[version]': number})['data']
    if not found or found[0]['attributes'].get('processingState') != 'VALID':
        die(f'build {number} is not processed yet')
    build = found[0]
    return build, api.get(f'/v1/builds/{build["id"]}/preReleaseVersion')['data']['attributes']['version']


# How long Apple may take over an app after it has all of it, before this stops asking: the notes' step goes on waiting.
UPLOAD_LIMIT = 20 * 60


def cmd_upload_build(args, api=None, clock=time.monotonic, sleep=time.sleep):
    """Sends a signed .ipa to App Store Connect without a Mac (ID-1345), by the interface's own Build uploads (4.1, read 2026-12-31):
    an upload for the version and the build, the file in the parts Apple asks for, and its word that it has it."""
    api = api or Api()
    version, build = pubspec_version()
    with open(args.ipa, 'rb') as f:
        data = f.read()
    made = api.post('buildUploads', {'cfBundleShortVersionString': version, 'cfBundleVersion': build, 'platform': 'IOS'},
                    {'app': rel('apps', app_id(api))})
    item = api.post('buildUploadFiles', {'assetType': 'ASSET', 'fileName': os.path.basename(args.ipa), 'fileSize': len(data), 'uti': 'com.apple.ipa'},
                    {'buildUpload': rel('buildUploads', made['id'])})
    send_parts(api, item, data, args.ipa)
    api.patch('buildUploadFiles', item['id'], {'uploaded': True})
    print(f'  build {build} ({version}): {len(data) / 1e6:.0f} MB sent, waiting for Apple to take it')
    start = clock()
    while True:
        said = api.get(f'/v1/buildUploads/{made["id"]}')['data']['attributes'].get('state') or {}
        state = said.get('state')
        if state == 'COMPLETE':
            print(f'  Apple has build {build}, after {lasted(clock() - start)}')
            return
        if state == 'FAILED':
            die(f'Apple refused build {build}: ' + ('; '.join(e.get('description') or e.get('code', '') for e in said.get('errors') or []) or 'it gave no reason'))
        if clock() - start > UPLOAD_LIMIT:
            # It has the file, so another upload of this build would be refused.
            if state == 'PROCESSING':
                print(f'::warning::Apple has build {build} and was still processing it after {lasted(UPLOAD_LIMIT)}')
                return
            die(f'Apple has not taken build {build} after {lasted(UPLOAD_LIMIT)}: {state or "no state"}')
        sleep(20)


def cmd_has_build(args):
    """Whether Apple already has build [args.build], for release.yml (ID-468). Apple refuses a build number
    twice, and a build can go up from a manual run, as 534 did for the first submission, before its tag."""
    api = Api()
    found = api.get('/v1/builds', **{'filter[app]': app_id(api), 'filter[version]': args.build})['data']
    print(f'  build {args.build}: ' + ('already in App Store Connect, so it is not uploaded again' if found
                                       else 'not in App Store Connect yet'))
    out = os.environ.get('GITHUB_OUTPUT')
    if out:
        with open(out, 'a', encoding='utf-8') as f:
            f.write(f'uploaded={"true" if found else "false"}\n')


# ── Promotion: Play's tracks, on the App Store (ID-468) ─────────────────────────────────────
#
# promote.yml runs this beside Play's own promotion. Play's internal track is TestFlight's Internal
# group, which gets every build on the tag (ID-465), so there is nothing to promote to. alpha and beta,
# Play's closed and open testing, are the external group below, after Beta App Review. production is
# App Review, then the release. Every step is safe to run again: what is done already is reported.

EXTERNAL_GROUP = 'Family and friends'

# appVersionState, or the older appStoreState Apple still sends beside it.
WITH_APP_REVIEW = {'WAITING_FOR_REVIEW', 'IN_REVIEW', 'READY_FOR_REVIEW', 'WAITING_FOR_EXPORT_COMPLIANCE', 'ACCEPTED'}
RELEASED = {'READY_FOR_SALE', 'READY_FOR_DISTRIBUTION', 'PENDING_APPLE_RELEASE', 'PROCESSING_FOR_DISTRIBUTION',
            'PROCESSING_FOR_APP_STORE'}


def production_step(state, attached, build):
    """What production does next with an App Store version in [state] carrying the build [attached]
    (None for none), to release build [build]: one of attach, submit, wait, release, done or stop,
    and why, for the log."""
    if state in EDITABLE:
        if attached == build:
            return 'submit', f'{state}, with this build attached: send it to App Review'
        return 'attach', f'{state}: attach this build, then send it to App Review'
    if attached != build:
        return 'stop', f'{state}, but with build {attached or "none"}, not this one'
    if state in WITH_APP_REVIEW:
        return 'wait', f'{state}: with App Review already. Run this again once Apple approves it'
    if state == 'PENDING_DEVELOPER_RELEASE':
        return 'release', 'approved, and waiting to be released by hand: release it'
    if state in RELEASED:
        return 'done', f'{state}: released already'
    return 'stop', f'{state}: not a state this knows what to do with'


def testflight_step(state):
    """What alpha or beta does next with a build whose external TestFlight state is [state]: one of
    submit, wait, done or stop, and why."""
    if state == 'READY_FOR_BETA_SUBMISSION':
        return 'submit', 'not sent to Beta App Review yet: send it'
    if state in ('WAITING_FOR_BETA_REVIEW', 'IN_BETA_REVIEW'):
        return 'wait', f'{state}: with Beta App Review already. The group gets it once Apple approves it'
    if state in ('BETA_APPROVED', 'READY_FOR_BETA_TESTING', 'IN_BETA_TESTING'):
        return 'done', f'{state}: approved for external testers'
    return 'stop', f'{state}: it can\'t go to external testers'


def submit_for_review(api, app, version):
    """App Store version [version] into a review submission, and the submission to App Review. An open
    submission is used when there is one, as Apple keeps only one at a time."""
    subs = api.get('/v1/reviewSubmissions', **{'filter[app]': app, 'filter[platform]': 'IOS'})['data']
    open_ = [s for s in subs if s['attributes'].get('state') in ('READY_FOR_REVIEW', 'UNRESOLVED_ISSUES')]
    sub = open_[0]['id'] if open_ else api.post('reviewSubmissions', {'platform': 'IOS'}, {'app': rel('apps', app)})['id']
    items = api.get(f'/v1/reviewSubmissions/{sub}/items', include='appStoreVersion')['data']
    if not any(((i.get('relationships') or {}).get('appStoreVersion') or {}).get('data', {}) == {'type': 'appStoreVersions', 'id': version}
               for i in items):
        api.post('reviewSubmissionItems', None, {'reviewSubmission': rel('reviewSubmissions', sub),
                                                 'appStoreVersion': rel('appStoreVersions', version)})
    api.patch('reviewSubmissions', sub, {'submitted': True})


def build_notes(api, build_id):
    """The build's TestFlight notes by language, set by whats-new from the release's Play notes. Read from App Store
    Connect, not from files: a promotion checks out this script alone (ID-1092). Empty without the en-AU one."""
    notes = {l['attributes'].get('locale'): (l['attributes'].get('whatsNew') or '').strip()
             for l in api.get(f'/v1/builds/{build_id}/betaBuildLocalizations')['data']}
    return notes if notes.get(LOCALE) else {}


def note_for(notes, localization):
    """The note a version's [localization] takes: its own language's, else the English (ID-1097)."""
    return notes.get(localization.get('attributes', {}).get('locale')) or notes[LOCALE]


def promote_testflight(api, app, build, number, dry_run):
    groups = [g for g in api.get(f'/v1/apps/{app}/betaGroups')['data']
              if g['attributes'].get('name') == EXTERNAL_GROUP and not g['attributes'].get('isInternalGroup')]
    if not groups:
        die(f'no external TestFlight group "{EXTERNAL_GROUP}"')
    group = groups[0]['id']
    in_group = any(b['id'] == build['id'] for b in api.get(f'/v1/betaGroups/{group}/builds', limit=200)['data'])
    state = api.get(f'/v1/builds/{build["id"]}/buildBetaDetail')['data']['attributes'].get('externalBuildState')
    step, why = testflight_step(state)
    lines = [f'TestFlight group {EXTERNAL_GROUP}: build {number} ' + ('is in it' if in_group else 'is not in it yet'),
             f'Beta App Review: {why}']
    if step == 'stop':
        die('; '.join(lines))
    if dry_run:
        return lines + ['Dry run: nothing was changed.']
    if not in_group:
        api.call('POST', f'/v1/betaGroups/{group}/relationships/builds', {'data': [{'type': 'builds', 'id': build['id']}]})
        lines.append(f'Added build {number} to {EXTERNAL_GROUP}.')
    if step == 'submit':
        api.post('betaAppReviewSubmissions', None, {'build': rel('builds', build['id'])})
        lines.append(f'Sent build {number} to Beta App Review; {EXTERNAL_GROUP} gets it once Apple approves it.')
    return lines


def set_whats_new(api, version, build, number, dry_run):
    """What's New for a version made by the listing run, by the release's attach or by hand, from the build's
    TestFlight notes, which are this release's note from CHANGELOG.md: Apple won't take an update without one
    (ID-549). Written whenever it differs, not only when empty (ID-813): Apple copies the last version's
    What's New into a version made after it, so 0.8.232 and 0.8.234 went out with 0.8.225's, and a copied note
    can't be told from one written for this version. Returns the line for the log, or None when it already
    matched."""
    path = f'/v1/appStoreVersions/{version}/appStoreVersionLocalizations'
    locs = api.get(path)['data']
    notes = build_notes(api, build['id'])
    if not notes:
        die(f"build {number} has no TestFlight notes to set the App Store version's \"What's New\" from")
    stale = [l for l in locs if (l['attributes'].get('whatsNew') or '').strip() != note_for(notes, l)]
    if locs and not stale:
        return None
    carried = any((l['attributes'].get('whatsNew') or '').strip() for l in stale)
    replaced = ' in place of the one it had, carried over from an earlier version' if carried else ''
    if dry_run:
        return f"\"What's New\" differs: would set it from build {number}'s TestFlight notes{replaced}."
    wanted = [(l['id'], note_for(notes, l)) for l in stale] or [
        (localization(api, path, 'appStoreVersionLocalizations', 'appStoreVersion', version, {}), notes[LOCALE])]
    for vloc, note in wanted:
        api.patch('appStoreVersionLocalizations', vloc, {'whatsNew': note})
    return f"\"What's New\" set from build {number}'s TestFlight notes{replaced}."


def promote_production(api, app, build, number, build_version, dry_run):
    found = api.get(f'/v1/apps/{app}/appStoreVersions',
                    **{'filter[platform]': 'IOS', 'filter[versionString]': build_version})['data']
    lines = []
    if not found:
        # A later version: made from the last one, whose listing Apple copies, with "What's New" from
        # the build's TestFlight notes, which an update must have.
        notes = build_notes(api, build['id'])
        if not notes:
            die(f'build {number} has no TestFlight notes for "What\'s New"')
        if dry_run:
            return [f'App Store version {build_version}: not made yet. Would make it, with "What\'s New" from '
                    f'build {number}\'s TestFlight notes, attach the build and send it to App Review.',
                    'Dry run: nothing was changed.']
        version = editable_version(api, app, build_version)
        api.patch('appStoreVersions', version, {'versionString': build_version})
        # Apple copies the last version's languages into the new one, and each one's note with it.
        path = f'/v1/appStoreVersions/{version}/appStoreVersionLocalizations'
        wanted = [(l['id'], note_for(notes, l)) for l in api.get(path)['data']] or [
            (localization(api, path, 'appStoreVersionLocalizations', 'appStoreVersion', version, {}), notes[LOCALE])]
        for vloc, note in wanted:
            api.patch('appStoreVersionLocalizations', vloc, {'whatsNew': note})
        lines.append(f'App Store version {build_version} made, with "What\'s New" from the TestFlight notes.')
    else:
        version = found[0]['id']
    a = api.get(f'/v1/appStoreVersions/{version}')['data']['attributes']
    state = a.get('appVersionState') or a.get('appStoreState')
    attached = (api.get(f'/v1/appStoreVersions/{version}/build').get('data') or {}).get('id')
    step, why = production_step(state, attached, build['id'])
    lines.append(f'App Store version {build_version}: {why}')
    if step == 'stop':
        die('; '.join(lines))
    # Only while the version can still be edited: one with App Review, or approved, is left as it is (ID-813).
    if found and step in ('attach', 'submit'):
        line = set_whats_new(api, version, build, number, dry_run)
        if line:
            lines.append(line)
    if dry_run:
        return lines + ['Dry run: nothing was changed.']
    if step == 'attach':
        api.call('PATCH', f'/v1/appStoreVersions/{version}/relationships/build', {'data': {'type': 'builds', 'id': build['id']}})
        lines.append(f'Attached build {number}.')
    if step in ('attach', 'submit'):
        submit_for_review(api, app, version)
        lines.append(f'App Store: build {number} ({build_version}) sent to App Review. It is released when approved, or by '
                     'running this again, as the version\'s release option says.')
    if step == 'release':
        api.post('appStoreVersionReleaseRequests', None, {'appStoreVersion': rel('appStoreVersions', version)})
        lines.append(f'App Store: build {number} ({build_version}) released.')
    return lines


def cmd_promote(args):
    api = Api()
    app = app_id(api)
    build, build_version = processed_build(api, app, args.build)
    if args.to == 'production':
        lines = promote_production(api, app, build, args.build, build_version, args.dry_run)
    else:
        lines = promote_testflight(api, app, build, args.build, args.dry_run)
    for line in lines:
        print(f'  {line}')
    summarise(f'**App Store, build {args.build} ({build_version}) to {args.to}:** ' + ' '.join(lines))
    # Last, so that the version has gone to App Review whatever this finds (ID-1139).
    if args.to == 'production':
        unsent = unsent_iap_languages(api, app)
        drafts = [u for u in unsent if u.endswith(f'({DRAFT})')]
        if drafts:
            words = (f'Apple calls these languages of the unlock purchase drafts: {", ".join(drafts)}. It says so of one that is '
                     'waiting for review too, so read each on the purchase\'s page in App Store Connect, and send any that was never sent')
            print(f'  {words}.' if args.dry_run else f'::warning::{words}.')
        unsent = [u for u in unsent if u not in drafts]
        if unsent:
            words = (f'the unlock purchase has languages App Review does not have: {", ".join(unsent)}. In App Store Connect, '
                     'open the purchase, Add for Review, Submit for Review')
            if args.dry_run:
                print(f'  {words}.')
            else:
                die(f'{words}, then run the production promotion again with stores set to App Store only')


# ── The certificates a CI run makes (ID-469) ────────────────────────────────────────────────
#
# Each runner starts with an empty keychain, so Xcode's automatic signing makes a new Development
# certificate for the archive every run, and nothing ever removed one: 7 by 2026-10-25, against a cap
# Apple puts on how many a team can have. The .ipa is signed with the cloud-managed Distribution
# certificate, which is reused, so the Development one is never needed after the run. release.yml notes
# the team's certificates before the archive and revokes the new Development ones at the end.
#
# New to the team is not the same as made by this run (ID-941): Xcode on somebody's Mac can make one while
# the job runs. The run's own has its private key in the runner's keychain, so only a certificate whose
# SHA-1 fingerprint `security find-identity` lists there is revoked, and any other is reported and left.

DEVELOPMENT_TYPES = {'DEVELOPMENT', 'IOS_DEVELOPMENT', 'MAC_APP_DEVELOPMENT'}


def all_certificates(api):
    """Every certificate the team has: Apple answers 200 at a time, and `links.next` is the next page."""
    page = api.get('/v1/certificates', limit=200)
    certificates = list(page['data'])
    while (page.get('links') or {}).get('next'):
        page = api.get(page['links']['next'])
        certificates += page['data']
    return certificates


def certificate_ids(api):
    return [c['id'] for c in all_certificates(api)]


def keychain_fingerprints():
    """The SHA-1 fingerprints of the signing identities in this machine's keychain, as `security` prints them."""
    try:
        r = subprocess.run(['security', 'find-identity', '-p', 'codesigning'], capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return set()
    return {m.upper() for m in re.findall(r'^\s*\d+\) ([0-9A-Fa-f]{40}) ', r.stdout, re.M)}


def fingerprint(cert):
    """The SHA-1 of the certificate itself, or an empty string when Apple's answer does not carry it."""
    content = cert['attributes'].get('certificateContent') or ''
    return hashlib.sha1(base64.b64decode(content)).hexdigest().upper() if content else ''


def new_certificates(before, now, own):
    """The certificates in [now] not in [before]: the Development ones whose fingerprint is in [own], the
    keychain's, to revoke, and any others, which are left alone and reported. A Distribution certificate is
    shared by every run and signs what Apple has, and a Development one made elsewhere is somebody else's."""
    new = [c for c in now if c['id'] not in before]
    mine = [c for c in new if c['attributes'].get('certificateType') in DEVELOPMENT_TYPES and fingerprint(c) in own]
    return mine, [c for c in new if c not in mine]


def describe(cert):
    a = cert['attributes']
    return f'{a.get("certificateType")} "{a.get("name") or a.get("displayName")}", expires {a.get("expirationDate", "?")[:10]}'


def cmd_note_certificates(args):
    ids = certificate_ids(Api())
    with open(args.to, 'w', encoding='utf-8') as f:
        f.write('\n'.join(ids) + '\n')
    print(f'  {len(ids)} certificates before the archive')


def cmd_revoke_new_certificates(args):
    api = Api()
    with open(args.since, encoding='utf-8') as f:
        before = {line.strip() for line in f if line.strip()}
    own = keychain_fingerprints()
    print(f'  {len(own)} signing identities in this runner\'s keychain')
    dev, other = new_certificates(before, all_certificates(api), own)
    for cert in dev:
        api.call('DELETE', f'/v1/certificates/{cert["id"]}')
        print(f'  revoked {describe(cert)}: made by this run, and needed by nothing after it')
    for cert in other:
        print(f'::warning::{describe(cert)} is new since the archive and is not in this runner\'s keychain, '
              'so it is left alone; check it in Certificates, IDs & Profiles')
    if not dev and not other:
        print('  no new certificates')


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest='cmd', required=True)
    l = sub.add_parser('listing')
    l.add_argument('--check', action='store_true')
    sub.add_parser('testers')
    sub.add_parser('age-rating')
    sub.add_parser('waiting')
    w = sub.add_parser('whats-new')
    w.add_argument('--build', required=True)
    w.add_argument('--notes', required=True)
    a = sub.add_parser('attach-build')
    a.add_argument('--build', required=True)
    h = sub.add_parser('has-build')
    h.add_argument('--build', required=True)
    ub = sub.add_parser('upload-build')
    ub.add_argument('--ipa', required=True)
    pr = sub.add_parser('promote')
    pr.add_argument('--build', required=True)
    pr.add_argument('--to', required=True, choices=['alpha', 'beta', 'production'])
    pr.add_argument('--dry-run', action='store_true')
    nc = sub.add_parser('note-certificates')
    nc.add_argument('--to', required=True)
    rc = sub.add_parser('revoke-new-certificates')
    rc.add_argument('--since', required=True)
    args = p.parse_args()
    {'listing': cmd_listing, 'age-rating': cmd_age_rating, 'testers': cmd_testers, 'waiting': cmd_waiting, 'whats-new': cmd_whats_new,
     'attach-build': cmd_attach_build, 'has-build': cmd_has_build, 'upload-build': cmd_upload_build, 'promote': cmd_promote,
     'note-certificates': cmd_note_certificates, 'revoke-new-certificates': cmd_revoke_new_certificates}[args.cmd](args)


if __name__ == '__main__':
    main()
