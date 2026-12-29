"""Tests for scripts/check_pictures.py (ID-954), on the text Windows' recognition gave for the real pictures."""
import unittest

import check_pictures
from check_pictures import problems

HOME = 'images/00.0-main-menu.png'
LOG = 'images/03.02-watchdog-log.png'


class Problems(unittest.TestCase):
    def check(self, path, text):
        return problems(path, text, 248, 618)

    def test_the_right_build_passes_as_it_is_misread(self):
        self.assertEqual(self.check(HOME, 'cfg-pia-wg vo.8.248'), [])
        self.assertEqual(self.check(LOG, 'VO. 8.248 [script vo. 8. 248 build 618]'), [])

    def test_a_dot_read_as_a_hyphen_is_still_the_version_and_a_wrong_one_is_still_found(self):
        self.assertEqual(self.check(HOME, 'vo-8.248'), [])
        self.assertIn('0.8.235', self.check(HOME, 'vo-8.235')[0])

    def test_an_old_header_or_log_line_is_found(self):
        self.assertIn('0.8.235', self.check(HOME, 'vo.8.235')[0])
        self.assertIn('build 564', self.check(LOG, 'vo.8.248 [script build 564]')[0])

    def test_an_address_after_a_wrapped_line_is_not_a_build(self):
        self.assertEqual(self.check(LOG, 'vo.8.248 [script vo. 8.248 build 192.0.2.52:1337 618]'), [])
        self.assertIn('build 192', self.check(LOG, 'vo.8.248 [script build 192] Dec 26')[0])

    def test_a_header_with_no_version_is_found_unless_the_picture_has_none(self):
        self.assertEqual(len(self.check(HOME, 'MANAGE WATCHDOG')), 1)
        for folder in ('', 'fr/', 'zh_Hant/'):  # a language's copy is judged as the English one is (ID-1050)
            self.assertEqual(self.check(f'images/{folder}02.02-pia-creds.png', 'PIA username'), [])
            self.assertEqual(len(self.check(f'images/{folder}00.0-main-menu.png', 'MANAGE WATCHDOG')), 1)

    def test_the_build_before_is_allowed_only_where_about_offers_the_update(self):
        text = 'vo.8.248 build 618 vo.8.247 build 617'
        self.assertEqual(self.check('images/07.02-about-update-watchdog.png', text), [])
        self.assertEqual(len(self.check(LOG, text)), 2)

    def test_a_server_in_another_region_is_found(self):
        self.assertIn('Auckland', self.check(LOG, 'vo.8.248 Checking wgc1 pia-uk Latency to 192.0.2.51 (auckland404)')[0])
        self.assertEqual(self.check(LOG, 'vo.8.248 Checking wgc1 pia- uk Latency to 192.0.2.51 (london404)'), [])

    def test_an_email_must_name_the_build(self):
        self.assertEqual(self.check('images/alert-email-failed.png', 'deployed by cfg-pia-wg vOA248 build 618'), [])
        self.assertEqual(len(self.check('images/alert-email-failed.png', 'wgc1:pia-nz')), 1)

    def test_the_router_s_own_pages_need_no_version(self):
        self.assertEqual(self.check('images/dm-install-1.png', 'Download Master'), [])

    def test_only_a_picture_that_seems_wrong_is_read_again_and_judged_by_that(self):
        # ID-1335: the Spanish "recovered" email of 2026-12-29 was right, and its build had not been made out.
        right, email = (LOG, 'vo.8.248 build 618'), 'images/es/alert-email-recovered.png'
        asked = []

        def again(text):
            def read(paths):
                asked.append(paths)
                return [(p, text) for p in paths]
            return read

        read = [right, (email, 'wgc1:pia-nz')]
        self.assertEqual(check_pictures.what_is_wrong(read, again('v0.8.248 build 618'), 248, 618), [])
        self.assertEqual(check_pictures.what_is_wrong(read, again('v0.8.247 build 617'), 248, 618)[-1], f'{email}: names no build')
        self.assertEqual(asked, [[email], [email]])
        self.assertEqual(check_pictures.what_is_wrong([right], again(''), 248, 618), [])
        self.assertEqual(len(asked), 2, 'nothing doubted, nothing read again')


if __name__ == '__main__':
    unittest.main()
