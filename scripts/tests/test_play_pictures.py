"""play_pictures.py: which pictures of a Google Play set are kept and which are sent (ID-1350).

The requests library is stood in for, so this runs where it isn't installed.
"""
import contextlib
import hashlib
import io
import os
import sys
import tempfile
import types
import unittest
from unittest import mock

try:
    import requests
except ImportError:
    requests = types.ModuleType('requests')
    requests.RequestException, requests.Session = OSError, object
    sys.modules['requests'] = requests

import play_pictures  # noqa: E402


class Play:
    """Google's side of the edit: it lists, takes one away and adds one at the end. [refuse] is answered first, in turn."""

    def __init__(self, sets=None, hashed=True, refuse=()):
        self.sets = {k: [(f'old-{b.decode()}', b) for b in v] for k, v in (sets or {}).items()}
        self.hashed, self.refuse, self.calls, self.made = hashed, list(refuse), [], 0

    def request(self, method, url, data=None, headers=None, timeout=None):
        def answer(code, body):
            return types.SimpleNamespace(status_code=code, text=str(body or ''), json=lambda: body)

        assert headers['Authorization'] == 'Bearer t'
        if self.refuse:
            return answer(self.refuse.pop(0), 'refused')
        parts = url.split('?')[0].split('/listings/')[1].split('/')
        place = self.sets.setdefault('/'.join(parts[:2]), [])
        if method == 'GET':
            return answer(200, {'images': [{'id': i, 'sha256': hashlib.sha256(b if self.hashed else b + b'!').hexdigest()} for i, b in place]})
        self.calls.append((method, parts[2] if method == 'DELETE' else data))
        if method == 'DELETE':
            place[:] = [p for p in place if p[0] != parts[2]]
            return answer(204, None)
        assert '/upload/' in url and url.endswith('?uploadType=media') and headers['Content-Type'] == 'image/png'
        self.made += 1
        place.append((f'new-{self.made}', data))
        return answer(200, {'image': {}})


class PlayPictures(unittest.TestCase):
    PLACE = 'fr-FR/phoneScreenshots'

    def send(self, play, bodies):
        with tempfile.TemporaryDirectory() as folder:
            files = []
            for n, body in enumerate(bodies):
                files.append(os.path.join(folder, f'{n}.png'))
                with open(files[-1], 'wb') as f:
                    f.write(body)
            result = play_pictures.Edit('app', 'e', 't', session=play, sleep=lambda s: None).send('fr-FR', 'phoneScreenshots', files)
        self.assertEqual([b for _, b in play.sets[self.PLACE]], bodies, 'the set is ours, in our order')
        return result

    def test_a_set_that_is_the_same_is_left_alone(self):
        play = Play({self.PLACE: [b'a', b'b', b'c']})
        self.assertEqual(self.send(play, [b'a', b'b', b'c']), (3, 0))
        self.assertEqual(play.calls, [])

    def test_from_the_changed_one_on_the_rest_is_sent_again_and_the_order_stays(self):
        play = Play({self.PLACE: [b'a', b'b', b'c', b'd']})
        self.assertEqual(self.send(play, [b'a', b'b', b'C', b'd']), (2, 2))
        self.assertEqual(play.calls, [('DELETE', 'old-c'), ('DELETE', 'old-d'), ('POST', b'C'), ('POST', b'd')])

    def test_one_added_and_one_taken_away(self):
        self.assertEqual(self.send(Play({self.PLACE: [b'a']}), [b'a', b'b']), (1, 1))
        self.assertEqual(self.send(Play({self.PLACE: [b'a', b'b']}), [b'a']), (1, 0))

    def test_with_no_pictures_or_no_hash_that_agrees_the_whole_set_is_sent(self):
        self.assertEqual(self.send(Play(), [b'a', b'b']), (0, 2))
        self.assertEqual(self.send(Play({self.PLACE: [b'a', b'b']}, hashed=False), [b'a', b'b']), (0, 2))

    def test_a_passing_failure_is_tried_again_and_a_refusal_ends_it(self):
        self.assertEqual(self.send(Play(refuse=[503, 429]), [b'a']), (0, 1))
        for refuse in ([403], [503] * play_pictures.TRIES):
            with self.assertRaises(SystemExit) as stopped:
                self.send(Play(refuse=refuse), [b'a'])
            self.assertIn(f'HTTP {refuse[0]}', str(stopped.exception))

    def test_a_set_that_does_not_hold_what_was_sent_ends_it(self):
        play = Play()
        real = play.request

        def loses(method, url, **more):
            return real('GET' if method == 'POST' else method, url, **more)
        play.request = loses
        with self.assertRaises(SystemExit) as stopped:
            self.send(play, [b'a'])
        self.assertIn('holds 0 pictures after sending, where 1 were meant', str(stopped.exception))

    def test_every_listing_and_device_is_gone_through_and_counted(self):
        with tempfile.TemporaryDirectory() as folder:
            for device in [folder for folder, _ in play_pictures.TYPES.values()]:
                os.makedirs(f'{folder}/fr/screenshots/{device}')
                with open(f'{folder}/fr/screenshots/{device}/1.png', 'wb') as f:
                    f.write(b'a')
            listed = f'{folder}/folders.txt'
            with open(listed, 'w', encoding='utf-8') as f:
                f.write(f'fr-FR {folder}/fr\nfr-CA {folder}/fr\n')
            play, said = Play({self.PLACE: [b'a']}), io.StringIO()
            env = {'PACKAGE_NAME': 'app', 'ACCESS_TOKEN': 't', 'GITHUB_STEP_SUMMARY': f'{folder}/page.md'}
            with mock.patch.dict(os.environ, env), mock.patch.object(requests, 'Session', lambda: play), contextlib.redirect_stdout(said):
                play_pictures.main('e', listed)
            with open(f'{folder}/page.md', encoding='utf-8') as f:
                page = f.read()
        self.assertIn('| fr-FR | phone 1 kept, 0 sent; 7-inch tablet 0 kept, 1 sent; 10-inch tablet 0 kept, 1 sent | 0 s |', page)
        self.assertEqual(len(play.sets), 6)
        self.assertIn('fr-FR, phone: 1 kept, 0 sent (1 of 6)', said.getvalue())
        self.assertIn('Google Play pictures: 1 kept, 5 sent, in 0 s', said.getvalue())


if __name__ == '__main__':
    unittest.main()
