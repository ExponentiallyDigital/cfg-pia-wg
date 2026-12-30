"""play_promote.py and play_has_build.py: which releases move, and whether Play holds a build (ID-1181).

The google libraries they use are stood in for, so this runs where they aren't installed.
"""
import os
import sys
import types
import unittest
from unittest import mock

for name in ('google', 'google.auth', 'google.auth.transport', 'google.auth.transport.requests', 'google.oauth2',
             'google.oauth2.service_account'):
    sys.modules.setdefault(name, types.ModuleType(name))
sys.modules['google.auth.transport.requests'].AuthorizedSession = object
sys.modules['google.oauth2'].service_account = sys.modules['google.oauth2.service_account']

import play_has_build  # noqa: E402
import play_promote  # noqa: E402

RELEASES = [{'name': 'old', 'versionCodes': ['631']}, {'name': 'new', 'versionCodes': ['632']}]


class PlayTest(unittest.TestCase):
    def test_only_the_build_named_is_promoted(self):
        self.assertEqual([r['name'] for r in play_promote.moving(RELEASES, '632')], ['new'])

    def test_a_build_is_called_as_the_app_store_s_side_calls_it(self):
        self.assertEqual(play_promote.called({'name': '636 (v0.8.266)', 'versionCodes': ['636']}), 'build 636 (0.8.266)')
        self.assertEqual(play_promote.called({'versionCodes': ['636']}), 'build 636')

    def test_production_is_promoted_only_from_beta(self):
        for source in ('internal', 'alpha'):
            self.assertIn('only from beta', play_promote.refusal(source, 'production'))
            with mock.patch.dict(os.environ, {'PACKAGE_NAME': 'x', 'FROM_TRACK': source, 'TO_TRACK': 'production'}):
                with self.assertRaises(SystemExit) as stopped:  # before the key is read, so before anything is sent
                    play_promote.main()
            self.assertIn('only from beta', str(stopped.exception))
        self.assertEqual(play_promote.refusal('beta', 'production'), '')
        self.assertEqual(play_promote.refusal('internal', 'alpha'), '')

    def test_with_no_build_named_everything_moves_and_an_unknown_one_is_left_to_be_refused(self):
        self.assertEqual(play_promote.moving(RELEASES, ''), RELEASES)
        self.assertEqual(play_promote.moving(RELEASES, '999'), RELEASES)

    def test_a_build_play_holds_is_found_and_another_is_not(self):
        self.assertTrue(play_has_build.carries(RELEASES, '632'))
        self.assertFalse(play_has_build.carries(RELEASES, '633'))
        self.assertFalse(play_has_build.carries([], '632'))


class Reply:
    status_code = 200

    def __init__(self, body):
        self.text, self.body = 'x', body

    def json(self):
        return self.body


class Session:
    """Google Play as main() talks to it: an edit, the source track, and what is put and committed."""

    put = None

    def __init__(self, _creds):
        pass

    def request(self, method, url, json=None, timeout=None):
        if method == 'PUT':
            Session.put = json
        if url.endswith('/edits'):
            return Reply({'id': 'e1'})
        return Reply({'releases': [dict(r) for r in RELEASES]} if method == 'GET' else {})


class MainTest(unittest.TestCase):
    def test_a_promotion_puts_only_the_build_named_on_the_target_track(self):
        play_promote.AuthorizedSession = Session
        play_promote.service_account = types.SimpleNamespace(
            Credentials=types.SimpleNamespace(from_service_account_info=lambda *a, **k: None))
        env = {'PACKAGE_NAME': 'p', 'FROM_TRACK': 'internal', 'TO_TRACK': 'beta', 'PLAY_JSON': '{}', 'BUILD': '632',
               'DRY_RUN': 'false'}
        with mock.patch.dict(os.environ, env):
            play_promote.main()
        self.assertEqual([r['name'] for r in Session.put['releases']], ['new'])


if __name__ == '__main__':
    unittest.main()
