#!/usr/bin/env python3
"""Tests for app_store_connect.py's promotion (ID-468): what each App Store state leads to, and that a
dry run sends nothing. Run by the quality workflow: python3 -m unittest discover -s scripts/tests -t scripts -p 'test_*.py'.
No key and no network: the API is a fake that answers from a table and records what is sent."""
import base64
import hashlib
import io
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import app_store_connect as asc  # noqa: E402


class Quiet(unittest.TestCase):
    """The script prints GitHub workflow commands (`::error::`, `::warning::`), and GitHub reads them from a step's output
    as its own, so a passing run of these tests listed three errors and three warnings that were the tests failing it on
    purpose (ID-961). A test that makes the script print one captures it in [printed] and checks it, so what it says
    is still tested and none of it reaches the run's page. `test/unit/script_tests_quiet_test.dart` fails if one does."""

    def setUp(self):
        self._stdout, self.printed = sys.stdout, io.StringIO()
        sys.stdout = self.printed

    def tearDown(self):
        sys.stdout = self._stdout


class WaitingAtApple(Quiet):
    """The list of 2026-12-26: an app version, two beta builds and a purchase language, where two were reported (ID-1256)."""

    def answers(self):
        def build(n, state):
            return ({'id': f'b{n}', 'attributes': {'version': str(n)}, 'relationships': {'buildBetaDetail': {'data': {'type': 'buildBetaDetails', 'id': f'd{n}'}}}},
                    {'type': 'buildBetaDetails', 'id': f'd{n}', 'attributes': {'externalBuildState': state}})

        builds = [build(633, 'WAITING_FOR_BETA_REVIEW'), build(632, 'IN_BETA_REVIEW'), build(631, 'IN_BETA_TESTING')]
        return {
            '/v1/apps': {'data': [{'id': 'app'}]},
            '/v1/apps/app/appStoreVersions': {'data': [
                {'attributes': {'versionString': '0.8.263', 'appVersionState': 'WAITING_FOR_REVIEW'}},
                {'attributes': {'versionString': '0.8.262', 'appVersionState': 'READY_FOR_DISTRIBUTION'}}]},
            '/v1/builds': {'data': [b for b, _ in builds], 'included': [d for _, d in builds]},
            '/v1/apps/app/inAppPurchasesV2': {'data': [{'id': 'iap'}]},
            '/v2/inAppPurchases/iap/inAppPurchaseLocalizations': {'data': [
                {'attributes': {'locale': 'de-DE', 'state': 'WAITING_FOR_REVIEW'}},
                {'attributes': {'locale': 'ja', 'state': 'PREPARE_FOR_SUBMISSION'}},
                {'attributes': {'locale': 'en-AU', 'state': 'APPROVED'}}]},
        }

    def test_all_four_are_listed_and_a_draft_is_marked_as_not_settled(self):
        api = FakeApi(self.answers())
        asc.cmd_waiting(None, api)
        said = self.printed.getvalue()
        self.assertIn('Waiting at Apple: 4', said)
        for line in ('app version 0.8.263', 'beta build 633', 'beta build 632', 'purchase wording de-DE', '? purchase wording ja'):
            self.assertIn(line, said)
        for line in ('0.8.262', '631', 'en-AU'):
            self.assertNotIn(line, said)
        self.assertEqual(api.sent, [])

    def test_a_build_with_no_state_is_said_and_not_left_out(self):
        answers = self.answers()
        answers['/v1/builds']['included'] = []
        asc.cmd_waiting(None, FakeApi(answers))
        self.assertIn('? beta build 633', self.printed.getvalue())

    def test_the_command_has_no_way_to_change_anything(self):
        api = asc.ReadOnly(FakeApi({}))
        for name in ('call', 'post', 'patch'):
            self.assertFalse(hasattr(api, name))


class FakeApi:
    """GETs answered from [answers] by path; every other call recorded in [sent]."""

    def __init__(self, answers):
        self.answers = answers
        self.sent = []

    def get(self, path, **params):
        if path not in self.answers:
            raise AssertionError(f'unexpected GET {path}')
        return self.answers[path]

    def call(self, method, path, body=None, params=None):
        self.sent.append((method, path))
        return {}

    def patch(self, kind, id_, attributes=None, relationships=None):
        self.sent.append(('PATCH', kind, attributes))
        return {}

    def post(self, kind, attributes, relationships):
        self.sent.append(('POST', kind))
        return {'id': f'new-{kind}'}


BUILD = {'id': 'b534'}


def version_answers(state, attached):
    return {
        '/v1/apps/app/appStoreVersions': {'data': [{'id': 'v1'}]},
        '/v1/appStoreVersions/v1': {'data': {'attributes': {'appVersionState': state}}},
        '/v1/appStoreVersions/v1/build': {'data': {'id': attached} if attached else None},
        '/v1/reviewSubmissions': {'data': []},
        '/v1/reviewSubmissions/new-reviewSubmissions/items': {'data': []},
        '/v1/appStoreVersions/v1/appStoreVersionLocalizations': {
            'data': [{'id': 'vl1', 'attributes': {'locale': 'en-AU', 'whatsNew': 'Notes.'}}]},
        # The build's TestFlight notes, the same as the version's here, so nothing needs writing (ID-813).
        '/v1/builds/b534/betaBuildLocalizations': {'data': [{'attributes': {'locale': 'en-AU', 'whatsNew': 'Notes.'}}]},
    }


class AgeRatingCommand(Quiet):
    """The age-rating command (ID-695), on a declaration with the shape Apple's has and one question invented here."""

    def test_every_question_is_printed_the_unknown_one_marked_and_nothing_sent(self):
        api = FakeApi({
            '/v1/apps': {'data': [{'id': 'app'}]},
            '/v1/apps/app/appInfos': {'data': [{'id': 'i1', 'attributes': {'state': 'PREPARE_FOR_SUBMISSION'}}]},
            '/v1/appInfos/i1/ageRatingDeclaration': {'data': {'id': 'r1', 'attributes': {
                'gambling': False, 'contests': 'NONE', 'kidsAgeBand': None, 'aQuestionAppleAddedLater': None}}},
        })
        asc.cmd_age_rating(None, api=api)
        self.assertEqual(self.printed.getvalue().splitlines(), [
            'aQuestionAppleAddedLater: null   <- not answered by this script',
            'contests: "NONE"',
            'gambling: false',
            'kidsAgeBand: null',
        ])
        self.assertEqual(api.sent, [])


class ProductionStep(unittest.TestCase):
    def test_each_state(self):
        cases = [
            ('PREPARE_FOR_SUBMISSION', None, 'attach'),
            ('PREPARE_FOR_SUBMISSION', 'b530', 'attach'),
            ('PREPARE_FOR_SUBMISSION', 'b534', 'submit'),
            ('REJECTED', 'b534', 'submit'),
            ('WAITING_FOR_REVIEW', 'b534', 'wait'),
            ('IN_REVIEW', 'b534', 'wait'),
            ('PENDING_DEVELOPER_RELEASE', 'b534', 'release'),
            ('READY_FOR_SALE', 'b534', 'done'),
            ('READY_FOR_DISTRIBUTION', 'b534', 'done'),
            # Past the point of changing its build, and carrying another: never released in this one's name.
            ('WAITING_FOR_REVIEW', 'b530', 'stop'),
            ('PENDING_DEVELOPER_RELEASE', 'b530', 'stop'),
            ('SOMETHING_NEW', 'b534', 'stop'),
        ]
        for state, attached, step in cases:
            with self.subTest(state=state, attached=attached):
                self.assertEqual(asc.production_step(state, attached, 'b534')[0], step)


class TestflightStep(unittest.TestCase):
    def test_each_state(self):
        cases = [
            ('READY_FOR_BETA_SUBMISSION', 'submit'),
            ('WAITING_FOR_BETA_REVIEW', 'wait'),
            ('IN_BETA_REVIEW', 'wait'),
            ('BETA_APPROVED', 'done'),
            ('IN_BETA_TESTING', 'done'),
            ('BETA_REJECTED', 'stop'),
            ('EXPIRED', 'stop'),
            (None, 'stop'),
        ]
        for state, step in cases:
            with self.subTest(state=state):
                self.assertEqual(asc.testflight_step(state)[0], step)


class IapLanguages(Quiet):
    @staticmethod
    def api(states):
        return FakeApi({
            '/v1/apps/app/inAppPurchasesV2': {'data': [{'id': 'p1'}]},
            '/v2/inAppPurchases/p1/inAppPurchaseLocalizations': {
                'data': [{'attributes': {'locale': locale, 'state': state}} for locale, state in states]},
        })

    def test_a_language_not_sent_or_refused_is_named(self):
        api = self.api([('zh-Hans', 'PREPARE_FOR_SUBMISSION'), ('en-AU', 'APPROVED'), ('fr-FR', 'REJECTED'),
                        ('es-ES', 'WAITING_FOR_REVIEW')])
        self.assertEqual(asc.unsent_iap_languages(api, 'app'), ['fr-FR (REJECTED)', 'zh-Hans (PREPARE_FOR_SUBMISSION)'])
        self.assertEqual(api.sent, [])

    def test_an_unknown_state_and_a_missing_one_are_named_and_every_language_is_printed(self):
        api = self.api([('de-DE', 'SOMETHING_NEW'), ('it', None), ('en-AU', 'APPROVED')])
        self.assertEqual(asc.unsent_iap_languages(api, 'app'), ['de-DE (SOMETHING_NEW)', 'it (no state)'])
        self.assertIn('en-AU APPROVED', self.printed.getvalue())

    def test_a_draft_beside_an_approved_copy_is_not_missing(self):
        """Apple's own answer on 2026-12-26: every approved language also listed as a draft, Chinese only as a draft."""
        api = self.api([('en-AU', 'APPROVED'), ('en-AU', 'PREPARE_FOR_SUBMISSION'), ('fr-FR', 'PREPARE_FOR_SUBMISSION'),
                        ('fr-FR', 'APPROVED'), ('zh-Hans', 'PREPARE_FOR_SUBMISSION')])
        self.assertEqual(asc.unsent_iap_languages(api, 'app'), ['zh-Hans (PREPARE_FOR_SUBMISSION)'])

    def test_no_languages_at_all_stops_the_run(self):
        with self.assertRaises(SystemExit):
            asc.unsent_iap_languages(self.api([]), 'app')
        self.assertIn('returned no languages', self.printed.getvalue())

    def promote(self, to, dry_run, states):
        api = self.api(states)
        keep = asc.Api, asc.app_id, asc.processed_build, asc.promote_production, asc.promote_testflight
        summary = os.environ.pop('GITHUB_STEP_SUMMARY', None)
        asc.Api, asc.app_id = lambda: api, lambda _: 'app'
        asc.processed_build = lambda *_: (BUILD, '0.8.164')
        asc.promote_production = asc.promote_testflight = lambda *_: ['promoted']
        try:
            asc.cmd_promote(type('Args', (), {'build': '534', 'to': to, 'dry_run': dry_run}))
        finally:
            asc.Api, asc.app_id, asc.processed_build, asc.promote_production, asc.promote_testflight = keep
            if summary is not None:
                os.environ['GITHUB_STEP_SUMMARY'] = summary

    def test_production_fails_on_a_refused_or_unknown_one_and_passes_when_all_are_with_apple(self):
        for state in ('REJECTED', 'SOMETHING_NEW'):
            with self.assertRaises(SystemExit):
                self.promote('production', False, [('zh-Hans', state)])
            self.assertIn(f'zh-Hans ({state})', self.printed.getvalue())
        self.assertNotIn('::warning::', self.printed.getvalue())
        self.promote('production', False, [('zh-Hans', 'WAITING_FOR_REVIEW')])

    def test_a_draft_is_a_warning_that_says_where_to_look(self):
        """Apple's answer for Chinese on 2026-12-26, while its page said Waiting for Review (ID-1209)."""
        self.promote('production', False, [('en-AU', 'APPROVED'), ('zh-Hans', 'PREPARE_FOR_SUBMISSION')])
        self.assertIn('::warning::', self.printed.getvalue())
        self.assertIn('drafts: zh-Hans (PREPARE_FOR_SUBMISSION)', self.printed.getvalue())
        self.assertIn('App Store Connect', self.printed.getvalue())

    def test_a_draft_does_not_hide_a_refused_one(self):
        with self.assertRaises(SystemExit):
            self.promote('production', False, [('zh-Hans', 'PREPARE_FOR_SUBMISSION'), ('fr-FR', 'REJECTED')])
        self.assertIn('does not have: fr-FR (REJECTED).', self.printed.getvalue())

    def test_a_dry_run_only_says_so_and_a_test_track_does_not_look(self):
        self.promote('production', True, [('zh-Hans', 'PREPARE_FOR_SUBMISSION')])
        self.assertIn('zh-Hans', self.printed.getvalue())
        self.promote('alpha', False, [('zh-Hans', 'PREPARE_FOR_SUBMISSION')])


class PromoteProduction(Quiet):
    def run_it(self, state, attached, dry_run):
        api = FakeApi(version_answers(state, attached))
        lines = asc.promote_production(api, 'app', BUILD, '534', '0.8.164', dry_run)
        return api, lines

    def test_a_dry_run_sends_nothing(self):
        for state in ('PREPARE_FOR_SUBMISSION', 'PENDING_DEVELOPER_RELEASE'):
            with self.subTest(state=state):
                api, lines = self.run_it(state, 'b534', dry_run=True)
                self.assertEqual(api.sent, [])
                self.assertIn('Dry run: nothing was changed.', lines)

    def test_an_unsubmitted_version_gets_the_build_and_goes_to_review(self):
        api, _ = self.run_it('PREPARE_FOR_SUBMISSION', None, dry_run=False)
        self.assertEqual(api.sent, [
            ('PATCH', '/v1/appStoreVersions/v1/relationships/build'),
            ('POST', 'reviewSubmissions'),
            ('POST', 'reviewSubmissionItems'),
            ('PATCH', 'reviewSubmissions', {'submitted': True}),
        ])

    def test_a_version_with_app_review_is_left_alone(self):
        api, lines = self.run_it('WAITING_FOR_REVIEW', 'b534', dry_run=False)
        self.assertEqual(api.sent, [])
        self.assertIn('with App Review already', lines[-1])

    def test_an_approved_manual_release_is_released(self):
        api, _ = self.run_it('PENDING_DEVELOPER_RELEASE', 'b534', dry_run=False)
        self.assertEqual(api.sent, [('POST', 'appStoreVersionReleaseRequests')])

    def test_another_build_stops_the_run(self):
        with self.assertRaises(SystemExit):
            self.run_it('PENDING_DEVELOPER_RELEASE', 'b530', dry_run=False)
        self.assertIn('::error::App Store version 0.8.164: PENDING_DEVELOPER_RELEASE, but with build b530, not this one',
                      self.printed.getvalue())


class PromoteTestflight(Quiet):
    def answers(self, state, in_group):
        return {
            '/v1/apps/app/betaGroups': {'data': [
                {'id': 'gi', 'attributes': {'name': 'Internal', 'isInternalGroup': True}},
                {'id': 'gf', 'attributes': {'name': asc.EXTERNAL_GROUP, 'isInternalGroup': False}},
            ]},
            '/v1/betaGroups/gf/builds': {'data': [{'id': 'b534'}] if in_group else []},
            '/v1/builds/b534/buildBetaDetail': {'data': {'attributes': {'externalBuildState': state}}},
        }

    def test_a_new_build_joins_the_group_and_goes_to_beta_review(self):
        api = FakeApi(self.answers('READY_FOR_BETA_SUBMISSION', in_group=False))
        asc.promote_testflight(api, 'app', BUILD, '534', dry_run=False)
        self.assertEqual(api.sent, [('POST', '/v1/betaGroups/gf/relationships/builds'), ('POST', 'betaAppReviewSubmissions')])

    def test_a_second_run_changes_nothing(self):
        api = FakeApi(self.answers('WAITING_FOR_BETA_REVIEW', in_group=True))
        asc.promote_testflight(api, 'app', BUILD, '534', dry_run=False)
        self.assertEqual(api.sent, [])

    def test_a_dry_run_sends_nothing(self):
        api = FakeApi(self.answers('READY_FOR_BETA_SUBMISSION', in_group=False))
        lines = asc.promote_testflight(api, 'app', BUILD, '534', dry_run=True)
        self.assertEqual(api.sent, [])
        self.assertIn('Dry run: nothing was changed.', lines)

    def groups(self, name):
        return {'/v1/apps/app/betaGroups': {'data': [{'id': 'gx', 'attributes': {'name': name, 'isInternalGroup': False}}]},
                '/v1/betaGroups/gx/builds': {'data': []},
                '/v1/builds/b534/buildBetaDetail': {'data': {'attributes': {'externalBuildState': 'READY_FOR_BETA_SUBMISSION'}}}}

    def test_the_external_group_is_family_and_friends(self):
        # Andrew's group in App Store Connect since 2026-11-08, when Family was deleted (ID-542).
        api = FakeApi(self.groups('Family and friends'))
        asc.promote_testflight(api, 'app', BUILD, '534', dry_run=False)
        self.assertEqual(api.sent, [('POST', '/v1/betaGroups/gx/relationships/builds'), ('POST', 'betaAppReviewSubmissions')])

    def test_the_deleted_family_group_is_not_used(self):
        with self.assertRaises(SystemExit):
            asc.promote_testflight(FakeApi(self.groups('Family')), 'app', BUILD, '534', dry_run=False)
        self.assertIn('::error::no external TestFlight group', self.printed.getvalue())



def cert(id_, kind):
    return {'id': id_, 'attributes': {'certificateType': kind, 'name': f'cert {id_}', 'expirationDate': '2027-10-25T00:00:00.000+0000',
                                      'certificateContent': base64.b64encode(id_.encode()).decode()}}


def prints(*ids):
    """The keychain's fingerprints of those certificates."""
    return {hashlib.sha1(i.encode()).hexdigest().upper() for i in ids}


class NewCertificates(Quiet):
    """ID-469: a run revokes the Development certificate it made, and nothing else. ID-941: one made somewhere
    else while the job ran is not the run's, and a list longer than one page is read to its end."""

    BEFORE = [cert('andrew', 'DEVELOPMENT'), cert('managed', 'DISTRIBUTION')]

    def test_only_new_development_certificates_are_revoked(self):
        now = self.BEFORE + [cert('run', 'DEVELOPMENT'), cert('run-ios', 'IOS_DEVELOPMENT'), cert('new-dist', 'DISTRIBUTION')]
        dev, other = asc.new_certificates({'andrew', 'managed'}, now, prints('run', 'run-ios', 'new-dist'))
        self.assertEqual([c['id'] for c in dev], ['run', 'run-ios'])
        self.assertEqual([c['id'] for c in other], ['new-dist'])

    def test_nothing_new_revokes_nothing(self):
        self.assertEqual(asc.new_certificates({'andrew', 'managed'}, self.BEFORE, prints('andrew')), ([], []))

    def test_a_certificate_with_no_content_is_never_the_run_s(self):
        bare = cert('bare', 'DEVELOPMENT')
        del bare['attributes']['certificateContent']
        self.assertEqual(asc.new_certificates(set(), [bare], prints('run'))[0], [])

    def run_revoke(self, now, own=('run',), next_page=None):
        import tempfile
        first = {'data': now}
        answers = {'/v1/certificates': first}
        if next_page is not None:
            first['links'] = {'next': 'https://api.example/v1/certificates?cursor=2'}
            answers['https://api.example/v1/certificates?cursor=2'] = {'data': next_page, 'links': {}}
        api = FakeApi(answers)
        with tempfile.NamedTemporaryFile('w', suffix='.txt', delete=False) as f:
            f.write('andrew\nmanaged\n')
        real, asc.Api = asc.Api, lambda: api
        real_keys, asc.keychain_fingerprints = asc.keychain_fingerprints, lambda: prints(*own)
        try:
            asc.cmd_revoke_new_certificates(type('Args', (), {'since': f.name}))
        finally:
            asc.Api = real
            asc.keychain_fingerprints = real_keys
            os.unlink(f.name)
        return api.sent

    def test_the_command_deletes_the_run_s_development_certificate_only(self):
        sent = self.run_revoke(self.BEFORE + [cert('run', 'DEVELOPMENT'), cert('new-dist', 'DISTRIBUTION')])
        self.assertEqual(sent, [('DELETE', '/v1/certificates/run')])
        self.assertIn('::warning::DISTRIBUTION "cert new-dist"', self.printed.getvalue())

    def test_the_command_leaves_andrews_own_and_the_shared_distribution_one(self):
        self.assertEqual(self.run_revoke(self.BEFORE), [])

    def test_one_made_on_another_mac_during_the_run_is_left_alone(self):
        sent = self.run_revoke(self.BEFORE + [cert('run', 'DEVELOPMENT'), cert('another-mac', 'DEVELOPMENT')])
        self.assertEqual(sent, [('DELETE', '/v1/certificates/run')])
        self.assertIn('::warning::DEVELOPMENT "cert another-mac"', self.printed.getvalue())

    def test_the_run_s_own_is_found_on_the_second_page(self):
        self.assertEqual(self.run_revoke(self.BEFORE, next_page=[cert('run', 'DEVELOPMENT')]), [('DELETE', '/v1/certificates/run')])

    def test_the_fingerprints_are_read_from_what_security_prints(self):
        out = ('Policy: Code Signing\n  Matching identities\n  1) ' + 'ab' * 20 + ' "Apple Development: Created via API (X)"\n'
               '     1 identities found\n\n  Valid identities only\n  1) ' + 'ab' * 20 + ' "Apple Development: Created via API (X)"\n')
        real, asc.subprocess.run = asc.subprocess.run, lambda *a, **k: type('R', (), {'stdout': out})
        try:
            self.assertEqual(asc.keychain_fingerprints(), {'AB' * 20})
        finally:
            asc.subprocess.run = real

    def test_no_security_command_means_nothing_is_the_run_s(self):
        def missing(*a, **k):
            raise FileNotFoundError('security')
        real, asc.subprocess.run = asc.subprocess.run, missing
        try:
            self.assertEqual(asc.keychain_fingerprints(), set())
        finally:
            asc.subprocess.run = real


class ReleaseWorkflowCertificates(unittest.TestCase):
    """ID-469: release.yml notes the certificates before the archive, and revokes the run's own after the
    last export, even when a step between failed."""

    def setUp(self):
        with open(os.path.join(asc.ROOT, '.github', 'workflows', 'release.yml'), encoding='utf-8') as f:
            self.yml = f.read()

    def at(self, text):
        i = self.yml.find(text)
        self.assertNotEqual(i, -1, text)
        return i

    def test_noted_before_the_archive_and_revoked_after_the_upload(self):
        note = self.at('app_store_connect.py note-certificates --to')
        revoke = self.at('app_store_connect.py revoke-new-certificates --since')
        self.assertLess(note, self.at('- name: Archive, signed with the team'))
        self.assertGreater(revoke, self.at('- name: Upload to TestFlight'))
        self.assertLess(revoke, self.at('- name: Remove the App Store Connect key'))

    def test_the_revoke_runs_whatever_happened_after_the_note(self):
        step = self.yml[self.yml.rfind('- name:', 0, self.at('revoke-new-certificates --since')):]
        self.assertIn("if: ${{ always() && steps.certificates.outcome == 'success' }}", step.split('run:')[0])


# Every attribute of Apple's AgeRatingDeclaration, from its documentation, read 2026-11-03.
APPLE_AGE_ATTRIBUTES = [
    'advertising', 'alcoholTobaccoOrDrugUseOrReferences', 'contests', 'gambling', 'gamblingSimulated',
    'gunsOrOtherWeapons', 'healthOrWellnessTopics', 'kidsAgeBand', 'lootBox', 'medicalOrTreatmentInformation',
    'messagingAndChat', 'parentalControls', 'profanityOrCrudeHumor', 'ageAssurance', 'sexualContentGraphicAndNudity',
    'sexualContentOrNudity', 'socialMedia', 'socialMediaAgeRestricted', 'horrorOrFearThemes', 'matureOrSuggestiveThemes',
    'unrestrictedWebAccess', 'userGeneratedContent', 'violenceCartoonOrFantasy',
    'violenceRealisticProlongedGraphicOrSadistic', 'violenceRealistic', 'ageRatingOverride', 'ageRatingOverrideV2',
    'koreaAgeRatingOverride', 'gracRatingClassificationNumber', 'developerAgeRatingInfoUrl',
    # Added by Apple since; both boolean in its documentation, read 2026-12-27 (ID-1208).
    'sharedLocation', 'datingAndRelationships',
]


class AgeRating(unittest.TestCase):
    """ID-510: every age rating question Apple asks is answered None or No, and one it adds is reported."""

    def test_every_question_apple_asks_is_answered(self):
        answers, unknown = asc.age_answers({k: None for k in APPLE_AGE_ATTRIBUTES})
        self.assertEqual(unknown, [])
        self.assertIs(answers['socialMedia'], False)
        self.assertIs(answers['socialMediaAgeRestricted'], False)
        self.assertIs(answers['sharedLocation'], False)
        self.assertIs(answers['datingAndRelationships'], False)
        self.assertEqual(answers['violenceRealistic'], 'NONE')

    def test_overrides_are_left_as_they_are(self):
        answers, _ = asc.age_answers({k: None for k in APPLE_AGE_ATTRIBUTES})
        self.assertFalse(asc.AGE_NOT_ASKED & set(answers))

    def test_a_question_apple_adds_is_reported(self):
        answers, unknown = asc.age_answers({'socialMedia': None, 'someNewQuestion': None})
        self.assertEqual(answers, {'socialMedia': False})
        self.assertEqual(unknown, ['someNewQuestion'])

    def test_only_the_questions_apple_returns_are_sent(self):
        answers, _ = asc.age_answers({'contests': None})
        self.assertEqual(answers, {'contests': 'NONE'})


class LiveAppApi(FakeApi):
    """App Store Connect for an app on sale (ID-549): only the live app info is there until a new version
    is made, and Apple refuses any change to the live app info's localization."""

    def __init__(self):
        super().__init__({
            '/v1/apps/app/appStoreVersions': {'data': [{'id': 'live', 'attributes': {'appVersionState': 'READY_FOR_SALE'}}]},
            '/v1/appInfos/info-live/appInfoLocalizations': {'data': [{'id': 'loc-live', 'attributes': {'locale': 'en-AU'}}]},
            '/v1/appInfos/info-next/appInfoLocalizations': {'data': [{'id': 'loc-next', 'attributes': {'locale': 'en-AU'}}]},
            '/v1/appInfos/info-live/ageRatingDeclaration': {'data': {'id': 'age-live', 'attributes': {}}},
            '/v1/appInfos/info-next/ageRatingDeclaration': {'data': {'id': 'age-next', 'attributes': {}}},
            '/v1/appStoreVersions/new-appStoreVersions/appStoreVersionLocalizations': {'data': []},
            '/v1/appStoreVersions/new-appStoreVersions/appStoreReviewDetail': {'data': None},
        })
        self.version_made = False

    def get(self, path, **params):
        if path == '/v1/apps/app/appInfos':
            live = {'id': 'info-live', 'attributes': {'state': 'READY_FOR_DISTRIBUTION'}}
            nxt = {'id': 'info-next', 'attributes': {'state': 'PREPARE_FOR_SUBMISSION'}}
            return {'data': [nxt, live] if self.version_made else [live]}
        return super().get(path, **params)

    def patch(self, kind, id_, attributes=None, relationships=None):
        if (kind, id_) == ('appInfoLocalizations', 'loc-live'):
            raise AssertionError("HTTP 409: The field 'name' can not be modified in the current state.")
        return super().patch(kind, id_, attributes, relationships)

    def post(self, kind, attributes, relationships):
        if kind == 'appStoreVersions':
            self.version_made = True
        return super().post(kind, attributes, relationships)


LISTING_PLAN = {
    'fields': {'Name': 'cfg-pia-wg', 'Subtitle': 'sub', 'Privacy policy URL': 'https://example.com/p',
               'Primary category': 'Utilities', 'Secondary category': 'Productivity', 'Copyright': '2026 A',
               'Keywords': 'k', 'Promotional text': 'p', 'Support URL': 'https://example.com/s',
               'Marketing URL': 'https://example.com/m'},
    'description': 'd', 'notes': 'n', 'screenshots': {},
    'others': {'es-ES': {'fields': {'Name': 'n-es', 'Subtitle': 's-es', 'Promotional text': 'p-es', 'Keywords': 'k-es'}, 'description': 'd-es'}},
}


class ListingOnALiveApp(Quiet):
    """ID-549: run 42921606900 stopped at the app info, because the version that unlocks it came later."""

    def test_the_next_version_is_made_before_the_app_info_is_changed(self):
        api = LiveAppApi()
        asc.publish_listing(api, 'app', LISTING_PLAN, '0.8.203')
        self.assertIn(('PATCH', 'appInfoLocalizations', {'name': 'cfg-pia-wg', 'subtitle': 'sub',
                                                         'privacyPolicyUrl': 'https://example.com/p'}), api.sent)
        self.assertIn(('PATCH', 'appInfoLocalizations', {'name': 'n-es', 'subtitle': 's-es',
                                                         'privacyPolicyUrl': 'https://example.com/p'}), api.sent)
        self.assertIn(('PATCH', 'appStoreVersionLocalizations', {
            'description': 'd-es', 'keywords': 'k-es', 'promotionalText': 'p-es',
            'supportUrl': 'https://example.com/s', 'marketingUrl': 'https://example.com/m'}), api.sent)
        kinds = [s[1] for s in api.sent]
        self.assertLess(kinds.index('appStoreVersions'), kinds.index('appInfoLocalizations'))
        self.assertIn('::warning::No APP_REVIEW_PHONE secret', self.printed.getvalue())


class ScreenshotsForEachLanguage(Quiet):
    """ID-1080: the Spanish listings carry their own screenshots, not the English ones Apple showed in their place."""

    def test_each_language_is_uploaded_under_its_own_localization(self):
        plan = {'screenshots': {'APP_IPHONE_67': ['en.png']},
                'others': {'es-ES': {'screenshots': {'APP_IPHONE_67': ['es.png']}}}}
        sent = []
        real = asc.upload_screenshots
        asc.upload_screenshots = lambda api, loc, slot, files, locale, count: (sent.append((loc, slot, files, count)), asc.Pictures(api, f'{locale}, iPhone', '', '', ()))[1]
        try:
            asc.upload_all_screenshots(None, plan, {asc.LOCALE: 'en-loc', 'es-ES': 'es-loc'})
        finally:
            asc.upload_screenshots = real
        self.assertEqual(sent, [('en-loc', 'APP_IPHONE_67', ['en.png'], ' (1 of 2)'), ('es-loc', 'APP_IPHONE_67', ['es.png'], ' (2 of 2)')])

    def test_publishing_returns_every_languages_localization(self):
        self.assertEqual(sorted(asc.publish_listing(LiveAppApi(), 'app', LISTING_PLAN, '0.8.203')), [asc.LOCALE, 'es-ES'])


class UploadBuild(Quiet):
    """ID-1345: the signed app goes to Apple from any machine, in the parts Apple asks for. Its states are those of its reference,
    read 2026-12-31; none had been seen on a real run when this was written."""

    def upload(self, states, status=200):
        test = self
        test.made, test.sent, test.now = [], [], 0

        class Apple:
            def __init__(self):
                self._http = self

            def post(self, kind, attributes, relationships):
                test.made.append((kind, attributes, {k: v['data'] for k, v in relationships.items()}))
                return {'id': f'{kind}-1', 'attributes': {'uploadOperations': [
                    {'method': 'PUT', 'url': 'u1', 'offset': 0, 'length': 4, 'requestHeaders': [{'name': 'a', 'value': 'b'}]},
                    {'method': 'PUT', 'url': 'u2', 'offset': 4, 'length': 2}]}}

            def request(self, method, url, data=None, headers=None, timeout=None):
                test.sent.append((method, url, data, headers))
                return mock.Mock(status_code=status, text='no')

            def patch(self, kind, id_, attributes=None, relationships=None):
                test.made.append((kind, id_, attributes))

            def get(self, path, **_):
                if path.endswith('/apps'):
                    return {'data': [{'id': 'app'}]}
                test.assertEqual(path, '/v1/buildUploads/buildUploads-1')
                state = states.pop(0) if len(states) > 1 else states[0]
                return {'data': {'attributes': {'state': state}}}

        with tempfile.TemporaryDirectory() as folder, mock.patch.object(asc, 'pubspec_version', lambda: ('0.8.268', '638')), mock.patch.object(
                asc, 'app_id', lambda api: 'app'):
            ipa = os.path.join(folder, 'cfg.ipa')
            with open(ipa, 'wb') as f:
                f.write(b'abcdef')
            asc.cmd_upload_build(mock.Mock(ipa=ipa), Apple(), lambda: test.now, lambda s: setattr(test, 'now', test.now + s))

    def test_the_app_is_sent_whole_and_waited_for(self):
        self.upload([{'state': 'AWAITING_UPLOAD'}, {'state': 'PROCESSING'}, {'state': 'COMPLETE'}])
        self.assertEqual(self.made, [
            ('buildUploads', {'cfBundleShortVersionString': '0.8.268', 'cfBundleVersion': '638', 'platform': 'IOS'}, {'app': {'type': 'apps', 'id': 'app'}}),
            ('buildUploadFiles', {'assetType': 'ASSET', 'fileName': 'cfg.ipa', 'fileSize': 6, 'uti': 'com.apple.ipa'},
             {'buildUpload': {'type': 'buildUploads', 'id': 'buildUploads-1'}}),
            ('buildUploadFiles', 'buildUploadFiles-1', {'uploaded': True})])
        self.assertEqual(self.sent, [('PUT', 'u1', b'abcd', {'a': 'b'}), ('PUT', 'u2', b'ef', {})])
        self.assertIn('Apple has build 638, after 40 s', self.printed.getvalue())

    def test_a_refusal_ends_it_with_apple_s_reason(self):
        with self.assertRaises(SystemExit):
            self.upload([{'state': 'FAILED', 'errors': [{'code': 'X', 'description': 'The build number is used.'}]}])
        self.assertIn('::error::Apple refused build 638: The build number is used.', self.printed.getvalue())
        with self.assertRaises(SystemExit):
            self.upload([{'state': 'COMPLETE'}], status=500)

    def test_one_apple_has_and_is_still_processing_counts_as_sent_and_one_it_never_took_does_not(self):
        self.upload([{'state': 'PROCESSING'}])
        self.assertIn('::warning::Apple has build 638 and was still processing it after 20 min 0 s', self.printed.getvalue())
        with self.assertRaises(SystemExit):
            self.upload([None])
        self.assertIn('no state', self.printed.getvalue())


class HowFarTheListingGot(Quiet):
    """ID-1339: a run says how far it is, and one that stops says what it had changed, since Apple has no undo."""

    PLAN = {'screenshots': {'APP_IPHONE_67': ['a.png'], 'APP_IPAD_PRO_3GEN_129': ['a.png']},
            'others': {'fr-FR': {'screenshots': {'APP_IPHONE_67': ['a.png']}}}}

    def run_listing(self, fail_at=None, text_fails=False):
        def upload(api, loc, slot, files, locale, count):
            if locale == fail_at:
                raise ConnectionError('gone')
            p = asc.Pictures(api, f'{locale}, {asc.DEVICES[slot]}', '', '', ())
            p.sent, p.kept = [1, 2, 3], 2
            print(count)
            return p

        def text(*_):
            if text_fails:
                raise ConnectionError('gone')
            return {asc.LOCALE: 'en', 'fr-FR': 'fr'}

        with tempfile.TemporaryDirectory() as folder, mock.patch.multiple(
                asc, gather=lambda: self.PLAN, show=lambda p: None, Api=object, app_id=lambda a: 'app', upload_screenshots=upload,
                publish_listing=text, wait_for_pictures=lambda g: None, upload_iap_screenshot=lambda *a: None):
            page = os.path.join(folder, 'page.md')
            with mock.patch.dict(os.environ, {'GITHUB_STEP_SUMMARY': page}):
                try:
                    asc.cmd_listing(mock.Mock(check=False))
                finally:
                    self.page = ''
                    if os.path.exists(page):
                        with open(page, encoding='utf-8') as f:
                            self.page = f.read()

    def test_each_set_says_how_far_the_run_is_and_the_page_has_a_row_for_each_language(self):
        self.run_listing()
        said = self.printed.getvalue()
        for text in ('(1 of 3)', '(2 of 3)', '(3 of 3)', "2 listings' text: 0 s", 'pictures: 6 kept and 3 sent, in 0 s'):
            self.assertIn(text, said)
        self.assertIn('| en-AU | iPhone 2 kept, 1 sent; iPad 2 kept, 1 sent | 0 s |', self.page)
        self.assertIn('| fr-FR | iPhone 2 kept, 1 sent | 0 s |', self.page)
        self.assertNotIn('Stopped', said)

    def test_a_run_that_stops_says_what_is_at_apple_already(self):
        for how, words in (({'fail_at': 'fr-FR'}, 'the text of 2 listings and the pictures of 2 of 3 sets'),
                           ({'text_fails': True}, 'perhaps some of the text, and no pictures')):
            with self.assertRaises(ConnectionError):
                self.run_listing(**how)
            self.assertIn(f'In App Store Connect already: {words}. Running this again', self.printed.getvalue())

    def test_times_are_in_words(self):
        self.assertEqual([asc.lasted(s) for s in (0.4, 41, 60, 185)], ['0 s', '41 s', '1 min 0 s', '3 min 5 s'])


class PictureApi:
    """Apple's side of a picture: made, uploaded, marked as sent, then read back in the states [script] gives its file, in turn
    for each time it is sent, the last for good. The states are those seen on 2026-12-27 (ID-1267)."""

    def __init__(self, script):
        self.script, self.pictures, self.calls, self.times = script, {}, [], {}
        self._http = self

    def request(self, method, url, data=None, headers=None, timeout=None):
        return type('Answer', (), {'status_code': 200})()

    def post(self, kind, attributes, relationships):
        (parent,) = relationships.values()
        name = attributes['fileName']
        self.times[name] = self.times.get(name, 0) + 1
        id_ = f'{name}#{self.times[name]}'
        self.pictures[id_] = [parent['data']['id'], list(self.script.get(id_, ['COMPLETE'])), None]
        return {'id': id_, 'attributes': {'uploadOperations': [{'method': 'PUT', 'url': 'u', 'offset': 0, 'length': 1}]}}

    def patch(self, kind, id_, attributes=None, relationships=None):
        self.pictures[id_][2] = attributes['sourceFileChecksum']
        return {}

    def call(self, method, path, body=None, params=None):
        self.calls.append((method, path, [d['id'] for d in body['data']] if body else None))
        if method == 'DELETE':
            del self.pictures[path.split('/')[-1]]
        if method == 'PATCH':
            self.pictures = {d['id']: self.pictures[d['id']] for d in body['data']}
        return {}

    def get(self, path, **params):
        if path.endswith('/appScreenshotSets'):
            return {'data': [{'id': 'set-' + path.split('/')[3], 'attributes': {'screenshotDisplayType': 'APP_IPHONE_67'}}]}
        parent = path.split('/')[3]
        found = [{'id': i, 'attributes': {'assetDeliveryState': {'state': s.pop(0) if len(s) > 1 else s[0]}, 'sourceFileChecksum': c}}
                 for i, (p, s, c) in self.pictures.items() if p == parent]
        return {'data': (found[0] if found else None) if path.startswith('/v2/') else found}


class ThePicturesAppleHasFinishedWith(Quiet):
    """ID-1267: Apple refused 0.8.264 five times over one picture that had stopped at UPLOAD_COMPLETE."""

    def wait(self, script, files=('1.png', '2.png', '3.png')):
        api, self.now = PictureApi(script), 0
        with tempfile.TemporaryDirectory() as folder:
            paths = []
            for name in files:
                paths.append(os.path.join(folder, name))
                with open(paths[-1], 'wb') as f:
                    f.write(b'x')
            group = asc.upload_screenshots(api, 'it', 'APP_IPHONE_67', paths, 'it')
            for s in group.sent:
                s[2] = 0

            def sleep(seconds):
                self.now += seconds
            asc.wait_for_pictures([group], clock=lambda: self.now, sleep=sleep)
        return api

    def test_it_ends_only_when_the_last_one_is_complete(self):
        api = self.wait({'2.png#1': ['AWAITING_UPLOAD', 'UPLOAD_COMPLETE', 'UPLOAD_COMPLETE', 'COMPLETE']})
        self.assertEqual(self.now, 60)
        self.assertEqual(api.calls, [])
        self.assertIn('finished with all 3 pictures', self.printed.getvalue())

    def test_one_that_stops_short_is_named_and_sent_again_in_its_own_place(self):
        api = self.wait({'1.png#1': ['UPLOAD_COMPLETE']})
        self.assertGreaterEqual(self.now, asc.PICTURE_STUCK)
        self.assertEqual(api.calls, [('DELETE', '/v1/appScreenshots/1.png#1', None),
                                     ('PATCH', '/v1/appScreenshotSets/set-it/relationships/appScreenshots', ['1.png#2', '2.png#1', '3.png#1'])])
        self.assertIn('::warning::it, iPhone 1.png stopped at UPLOAD_COMPLETE, so it is sent again', self.printed.getvalue())

    def test_one_apple_failed_is_sent_again_at_once(self):
        api = self.wait({'3.png#1': ['FAILED']})
        self.assertLess(self.now, 60)
        self.assertIn(('DELETE', '/v1/appScreenshots/3.png#1', None), api.calls)

    def test_one_that_never_finishes_fails_the_run_by_name(self):
        with self.assertRaises(SystemExit):
            self.wait({f'2.png#{n}': ['UPLOAD_COMPLETE'] for n in (1, 2, 3)})
        self.assertIn('::error::it, iPhone 2.png is UPLOAD_COMPLETE after being sent 3 times', self.printed.getvalue())
        self.assertLess(self.now, 45 * 60 - 15 * 60)

    def test_the_whole_wait_has_a_limit(self):
        stuck, asc.PICTURE_STUCK = asc.PICTURE_STUCK, 10 ** 6
        try:
            with self.assertRaises(SystemExit):
                self.wait({'2.png#1': ['UPLOAD_COMPLETE']})
        finally:
            asc.PICTURE_STUCK = stuck
        self.assertIn('::error::Apple has not finished with 1 of 3 pictures after 25 minutes', self.printed.getvalue())

    def test_the_purchases_own_picture_is_waited_for_too(self):
        api = PictureApi({'iap-review.png#1': ['FAILED']})
        real = api.get
        api.get = lambda path, **p: {'data': [{'id': 'iap'}]} if path.endswith('/inAppPurchasesV2') else real(path, **p)
        asc.wait_for_pictures([asc.upload_iap_screenshot(api, 'app')], sleep=lambda s: None)
        self.assertEqual(api.calls, [('DELETE', '/v1/inAppPurchaseAppStoreReviewScreenshots/iap-review.png#1', None)])


class OnlyThePicturesThatChanged(Quiet):
    """ID-1350: the pictures Apple has already are kept, and the set ends in our order."""

    def send(self, there, files, state='COMPLETE', checksums=True):
        """Sends [files], pairs of a name and its content, to a set that holds [there]: what was asked of Apple, and the set."""
        api = PictureApi({})
        for name, content in there:
            api.pictures['old-' + name] = ['set-it', [state], hashlib.md5(content).hexdigest() if checksums else None]
        with tempfile.TemporaryDirectory() as folder:
            paths = []
            for name, content in files:
                paths.append(os.path.join(folder, name))
                with open(paths[-1], 'wb') as f:
                    f.write(content)
            group = asc.upload_screenshots(api, 'it', 'APP_IPHONE_67', paths, 'it')
        self.assertEqual([s[0] for s in group.sent], list(api.pictures), 'what is waited for is the set, in its order')
        return [c[:2] for c in api.calls], list(api.pictures)

    THREE = (('1.png', b'a'), ('2.png', b'b'), ('3.png', b'c'))

    def test_a_set_that_is_the_same_is_left_alone(self):
        self.assertEqual(self.send(self.THREE, self.THREE), ([], ['old-1.png', 'old-2.png', 'old-3.png']))
        self.assertIn('it, iPhone: 3 kept, 0 sent', self.printed.getvalue())

    def test_one_that_changed_takes_the_place_of_the_old_one(self):
        calls, now = self.send(self.THREE, (('1.png', b'a'), ('2.png', b'B'), ('3.png', b'c')))
        self.assertEqual(now, ['old-1.png', '2.png#1', 'old-3.png'])
        self.assertEqual(calls, [('DELETE', '/v1/appScreenshots/old-2.png'), ('PATCH', '/v1/appScreenshotSets/set-it/relationships/appScreenshots')])
        self.assertIn('it, iPhone: 2 kept, 1 sent', self.printed.getvalue())

    def test_the_last_one_needs_no_new_order(self):
        calls, now = self.send(self.THREE, (('1.png', b'a'), ('2.png', b'b'), ('3.png', b'C')))
        self.assertEqual((calls, now), ([('DELETE', '/v1/appScreenshots/old-3.png')], ['old-1.png', 'old-2.png', '3.png#1']))

    def test_two_that_changed_places_are_only_put_in_order(self):
        calls, now = self.send(self.THREE, (('1.png', b'b'), ('2.png', b'a'), ('3.png', b'c')))
        self.assertEqual((calls, now), ([('PATCH', '/v1/appScreenshotSets/set-it/relationships/appScreenshots')], ['old-2.png', 'old-1.png', 'old-3.png']))

    def test_with_no_checksum_or_one_apple_never_finished_the_whole_set_is_sent(self):
        for how in ({'checksums': False}, {'state': 'UPLOAD_COMPLETE'}):
            calls, now = self.send(self.THREE, self.THREE, **how)
            self.assertEqual((len(calls), now), (3, ['1.png#1', '2.png#1', '3.png#1']), how)

    def test_one_kept_and_then_lost_is_sent_again_in_its_place(self):
        api = PictureApi({})
        with tempfile.TemporaryDirectory() as folder:
            paths = [os.path.join(folder, n) for n in ('1.png', '2.png')]
            for path in paths:
                with open(path, 'wb') as f:
                    f.write(path[-5:].encode())
            asc.upload_screenshots(api, 'it', 'APP_IPHONE_67', paths, 'it')
            group = asc.upload_screenshots(api, 'it', 'APP_IPHONE_67', paths, 'it')
            self.assertEqual(api.calls, [])
            del api.pictures['1.png#1']
            asc.wait_for_pictures([group], clock=lambda: 0, sleep=lambda s: None)
        self.assertEqual(list(api.pictures), ['1.png#2', '2.png#1'])

    def test_the_purchase_s_picture_is_kept_when_it_is_the_same(self):
        api = PictureApi({})
        real = api.get
        api.get = lambda path, **p: {'data': [{'id': 'iap'}]} if path.endswith('/inAppPurchasesV2') else real(path, **p)
        for said in ('sent', 'kept'):
            asc.wait_for_pictures([asc.upload_iap_screenshot(api, 'app')], sleep=lambda s: None)
            self.assertIn(f'review screenshot {said}', self.printed.getvalue())
        self.assertEqual((list(api.pictures), api.calls), (['iap-review.png#1'], []))


class WhatsNewOnAVersionMadeElsewhere(Quiet):
    """ID-549: a version the listing run or a person made has no What's New, which Apple needs for an update."""

    def run_it(self, whats_new, notes):
        answers = version_answers('PREPARE_FOR_SUBMISSION', None)
        answers['/v1/appStoreVersions/v1/appStoreVersionLocalizations'] = {
            'data': [{'id': 'vl1', 'attributes': {'locale': 'en-AU', 'whatsNew': whats_new}}]}
        answers['/v1/builds/b534/betaBuildLocalizations'] = {
            'data': [{'attributes': {'locale': 'en-AU', 'whatsNew': notes}}]}
        api = FakeApi(answers)
        asc.promote_production(api, 'app', BUILD, '534', '0.8.164', dry_run=False)
        return api

    def test_an_empty_one_is_filled_from_the_testflight_notes_before_submission(self):
        api = self.run_it(None, '• Fixed: something.')
        self.assertEqual(api.sent[0], ('PATCH', 'appStoreVersionLocalizations', {'whatsNew': '• Fixed: something.'}))
        self.assertEqual(api.sent[-1], ('PATCH', 'reviewSubmissions', {'submitted': True}))

    def test_one_copied_from_an_earlier_version_is_replaced_by_this_builds(self):
        """ID-813: Apple copies the last version's note into a new version; 0.8.234 went out with 0.8.225's."""
        api = self.run_it("• 0.8.225's note.", '• Fixed: something.')
        self.assertEqual(api.sent[0], ('PATCH', 'appStoreVersionLocalizations', {'whatsNew': '• Fixed: something.'}))
        self.assertEqual(api.sent[-1], ('PATCH', 'reviewSubmissions', {'submitted': True}))

    def test_every_language_gets_this_builds_note(self):
        api = FakeApi({
            '/v1/appStoreVersions/v1/appStoreVersionLocalizations': {'data': [
                {'id': 'en', 'attributes': {'locale': 'en-AU', 'whatsNew': '• Fixed: something.'}},
                {'id': 'es', 'attributes': {'locale': 'es-ES', 'whatsNew': 'Old.'}}]},
            '/v1/builds/b534/betaBuildLocalizations': {'data': [{'attributes': {'locale': 'en-AU', 'whatsNew': '• Fixed: something.'}}]},
        })
        line = asc.set_whats_new(api, 'v1', {'id': 'b534'}, '534', False)
        self.assertIn('carried over', line)
        self.assertEqual(api.sent, [('PATCH', 'appStoreVersionLocalizations', {'whatsNew': '• Fixed: something.'})])

    def test_a_version_the_promotion_makes_gets_the_note_in_every_language(self):
        """ID-1063: Apple copies the last version's languages into the new one, each with that version's note."""
        found = '/v1/apps/app/appStoreVersions'
        api = FakeApi({
            found: {'data': []},
            '/v1/appStoreVersions/v1/appStoreVersionLocalizations': {'data': [{'id': 'en'}, {'id': 'es'}, {'id': 'mx'}]},
            '/v1/builds/b534/betaBuildLocalizations': {'data': [{'attributes': {'locale': 'en-AU', 'whatsNew': 'Notes.'}}]},
        })
        real = asc.editable_version
        asc.editable_version = lambda *a: 'v1'
        try:
            asc.promote_production(api, 'app', BUILD, '534', '0.8.999', dry_run=False)
        except AssertionError as e:
            self.assertIn('unexpected GET', str(e))  # what follows the notes has no answers here
        finally:
            asc.editable_version = real
        written = [s for s in api.sent if s[1] == 'appStoreVersionLocalizations']
        self.assertEqual(written, [('PATCH', 'appStoreVersionLocalizations', {'whatsNew': 'Notes.'})] * 3)

    def test_each_language_gets_its_own_note_and_one_without_gets_the_english(self):
        """ID-1097."""
        api = FakeApi({
            '/v1/appStoreVersions/v1/appStoreVersionLocalizations': {'data': [
                {'id': 'en', 'attributes': {'locale': 'en-AU', 'whatsNew': 'Old.'}},
                {'id': 'es', 'attributes': {'locale': 'es-ES', 'whatsNew': 'Old.'}},
                {'id': 'mx', 'attributes': {'locale': 'es-MX', 'whatsNew': 'Nuevo.'}},
                {'id': 'de', 'attributes': {'locale': 'de-DE', 'whatsNew': 'Old.'}}]},
            '/v1/builds/b534/betaBuildLocalizations': {'data': [
                {'attributes': {'locale': 'en-AU', 'whatsNew': 'New.'}},
                {'attributes': {'locale': 'es-ES', 'whatsNew': 'Nuevo.'}},
                {'attributes': {'locale': 'es-MX', 'whatsNew': 'Nuevo.'}}]},
        })
        asc.set_whats_new(api, 'v1', {'id': 'b534'}, '534', False)
        self.assertEqual([s[2]['whatsNew'] for s in api.sent], ['New.', 'Nuevo.', 'New.'], 'es-MX already matched')

    def test_the_note_files_are_read_one_for_each_listed_language(self):
        with tempfile.TemporaryDirectory() as d:
            english = os.path.join(d, 'whatsnew-en-AU')
            with open(english, 'w', encoding='utf-8') as f:
                f.write('New.\n')
            with self.assertRaises(SystemExit):
                asc.notes_by_locale(english)  # no file for the other languages
            # Every language with a listing, so adding one needs no edit here (ID-1122).
            with open(os.path.join(asc.ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
                listed = [(code, language) for code, language in json.load(f).items() if language['storeFolder']]
            for code, language in listed:
                with open(os.path.join(d, 'whatsnew-' + language['googlePlay'][0]), 'w', encoding='utf-8') as f:
                    f.write(f'New in {code}.\n')
            found = asc.notes_by_locale(english)
        expected = {'en-AU': 'New.'}
        for code, language in listed:
            expected.update({locale: f'New in {code}.' for locale in language['appStore']})
        self.assertEqual(found, expected)

    def test_one_that_already_matches_is_not_written_again(self):
        api = self.run_it('• Fixed: something.', '• Fixed: something.')
        self.assertNotIn('appStoreVersionLocalizations', [s[1] for s in api.sent])

    def test_a_dry_run_says_it_would_replace_it_and_sends_nothing(self):
        answers = version_answers('PREPARE_FOR_SUBMISSION', None)
        answers['/v1/builds/b534/betaBuildLocalizations'] = {
            'data': [{'attributes': {'locale': 'en-AU', 'whatsNew': '• Fixed: something.'}}]}
        api = FakeApi(answers)
        lines = asc.promote_production(api, 'app', BUILD, '534', '0.8.164', dry_run=True)
        self.assertEqual(api.sent, [])
        self.assertTrue(any('would set it' in l and 'carried over' in l for l in lines), lines)

    def test_a_version_with_app_review_is_not_touched_even_when_its_note_differs(self):
        answers = version_answers('WAITING_FOR_REVIEW', 'b534')
        answers['/v1/builds/b534/betaBuildLocalizations'] = {
            'data': [{'attributes': {'locale': 'en-AU', 'whatsNew': '• Something else.'}}]}
        api = FakeApi(answers)
        asc.promote_production(api, 'app', BUILD, '534', '0.8.164', dry_run=False)
        self.assertEqual(api.sent, [])

    def test_no_notes_anywhere_stops_before_anything_is_sent(self):
        with self.assertRaises(SystemExit):
            self.run_it('', '')
        self.assertIn('::error::build 534 has no TestFlight notes', self.printed.getvalue())


if __name__ == '__main__':
    unittest.main()
