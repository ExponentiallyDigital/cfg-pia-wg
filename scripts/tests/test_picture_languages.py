"""Tests for scripts/picture_languages.py (ID-1239): a picture in the wrong language is found, and a log's English is not."""
import json
import os
import unittest

import picture_languages as p

OWN = p.own_words({
    'en': 'Assign this device to the tunnel and restart the router',
    'de': 'Dieses Gerät dem Tunnel zuweisen und den Router neu starten',
    'zh': '将此设备分配给隧道并重启路由器',
    'zh_Hant': '將此裝置分配給通道並重新啟動路由器',
})
MENU = 'images/de/00.0-main-menu.png'
LOG = 'images/de/03.02-watchdog-log.png'


class PictureLanguages(unittest.TestCase):
    def test_a_picture_in_its_own_language_passes(self):
        self.assertIsNone(p.verdict(MENU, 'Dieses Gerät zuweisen', 'de', OWN))
        self.assertIsNone(p.verdict('images/zh/a.png', '将 此 设 备 分 配', 'zh', OWN))

    def test_an_english_picture_in_a_languages_folder_is_found(self):
        self.assertIn('reads as en', p.verdict(MENU, 'Assign this device and restart', 'de', OWN))

    def test_the_other_chinese_script_is_found(self):
        self.assertIn('reads as zh_Hant', p.verdict('images/zh/a.png', '將 此 裝 置 分 配 給 通 道', 'zh', OWN))

    def test_a_picture_that_gives_no_words_is_found_unless_it_has_none(self):
        self.assertIn('too few words', p.verdict(MENU, '', 'de', OWN))
        self.assertIsNone(p.verdict('images/de/02.01-region-selection.png', 'aus_perth', 'de', OWN))

    def test_a_logs_english_lines_are_allowed_but_not_a_log_with_nothing_else(self):
        self.assertIsNone(p.verdict(LOG, 'restart this device Assign GERÄT', 'de', OWN))
        self.assertIsNotNone(p.verdict(LOG, 'restart this device Assign', 'de', OWN))

    def test_two_close_languages_are_told_apart_and_names_say_nothing(self):
        own = p.own_words({'en': 'router log start', 'es': 'registro del vigilante comienzo cuenta', 'pt': 'registro do guarda conta digital',
                           'it': 'registro inizio tablet'})
        log = 'play-store/es/screenshots/tablet-source/07.png'
        # What the Spanish picture gave on 2026-12-28: one word misread, the maker's name and a device's.
        self.assertIsNone(p.verdict(log, 'registro comienzo conta Digital tablet', 'es', own))
        self.assertIn('reads as pt', p.verdict(log, 'registro guarda conta', 'es', own))

    def test_every_language_of_the_app_has_a_model(self):
        with open(os.path.join(p.ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
            self.assertEqual(set(json.load(f)) - set(p.MODELS), set())


if __name__ == '__main__':
    unittest.main()
