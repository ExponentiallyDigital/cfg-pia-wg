"""redraw-pictures.py: which pictures a name means, and what is made from each (ID-1350). Nothing is drawn."""
import importlib.util
import os
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
_spec = importlib.util.spec_from_file_location('redraw_pictures', os.path.join(ROOT, 'scripts', 'redraw-pictures.py'))
redraw = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(redraw)

DRAWN = {'05.01-router-log.png', '05.02-router-log-guard.png', '06.0-app-log.png', '06.01-settings.png', 'alert-email-failed.png',
         'alert-email-success.png', 'home-screen-widgets.png'}
SHOTS = [('04.0-device-assignment.png', '01.png', ''), ('05.02-router-log-guard.png', '02.png', '')]


class RedrawPictures(unittest.TestCase):
    def test_a_number_means_one_picture_and_not_those_it_begins(self):
        self.assertEqual(redraw.picked(['06.0', '05.02'], DRAWN), {'06.0-app-log.png', '05.02-router-log-guard.png'})
        self.assertEqual(redraw.picked(['06.01-settings.png'], DRAWN), {'06.01-settings.png'})

    def test_one_email_means_all_of_them_since_one_run_draws_them(self):
        self.assertEqual(redraw.picked(['alert-email-failed'], DRAWN), {'alert-email-failed.png', 'alert-email-success.png'})

    def test_a_name_no_picture_has_stops_it(self):
        with self.assertRaises(SystemExit) as stopped:
            redraw.picked(['05.01', '05.09'], DRAWN)
        self.assertIn('no picture is called 05.09', str(stopped.exception))

    def test_nothing_named_or_an_unknown_option_draws_nothing(self):
        for asked in ([], ['--help'], ['05.01', '--al']):
            with self.assertRaises(SystemExit) as stopped:
                redraw.main(asked)
            self.assertIn('Usage:', str(stopped.exception))

    def test_a_store_picture_s_screen_brings_the_tablet_s_and_every_store_picture_made_from_it(self):
        pictures = {'05.02-router-log-guard.png', '06.0-app-log.png'}
        numbers = redraw.store_numbers(pictures, SHOTS)
        self.assertEqual(numbers, [2])
        recorded, written = redraw.places(pictures, numbers, ['', 'fr'], crops=False)
        self.assertEqual(recorded, {
            'images/05.02-router-log-guard.png', 'images/06.0-app-log.png', 'play-store/screenshots/tablet-source/02.png',
            'images/fr/05.02-router-log-guard.png', 'images/fr/06.0-app-log.png', 'play-store/fr/screenshots/tablet-source/02.png'})
        self.assertEqual(written - recorded, {f'{folder}/{file}' for folder, files in {
            'play-store/screenshots': ['phone/phone-02.png', 'tablet-7/T7-02.png', 'tablet-10/T10-02.png'],
            'play-store/fr/screenshots': ['phone/phone-02.png', 'tablet-7/T7-02.png', 'tablet-10/T10-02.png'],
            'app-store/screenshots': ['iphone/02.png', 'ipad/02.png'],
            'app-store/fr/screenshots': ['iphone/02.png', 'ipad/02.png']}.items() for file in files})

    def test_a_crop_brings_the_menu_s_and_the_english_widget_is_never_written(self):
        _, written = redraw.places({'02.02-pia-creds.png', 'home-screen-widgets.png'}, [], ['', 'fr'], crops=True)
        self.assertEqual(written, {'images/02.02-pia-creds.png', 'images/fr/02.02-pia-creds.png', 'images/99.01-hamburger-off-main.png',
                                   'images/fr/99.01-hamburger-off-main.png', 'images/fr/home-screen-widgets.png'})

    def test_the_tests_are_found_by_name_with_a_space_for_the_quotes(self):
        for numbers in ([], [2]):
            pattern = redraw.test_names({'06.0-app-log.png'}, numbers)
            self.assertIn(' ', pattern)
            self.assertTrue(re.search(pattern, '06.0-app-log.png'))
            self.assertFalse(re.search(pattern, '06.01-settings.png'))
            self.assertEqual(bool(re.search(pattern, 'tablet 02: a device picked')), bool(numbers))

    @unittest.skipUnless(importlib.util.find_spec('PIL'), 'needs Pillow, which only the picture scripts use')
    def test_every_store_picture_there_is_would_be_written(self):
        """The names this builds are those play-screenshots.py and app-store-screenshots.py give their files."""
        shots = redraw.script('play-screenshots').SHOTS
        numbers = range(1, len(shots) + 1)
        _, written = redraw.places(set(), numbers, [''], crops=False)
        there = {p for p in redraw.every_picture() if re.match(r'(play|app)-store/screenshots/[^/]+/', p)}
        self.assertEqual(written, there)
        self.assertEqual([tablet for _, tablet, _ in shots], [f'{n:02d}.png' for n in numbers])


if __name__ == '__main__':
    unittest.main()
