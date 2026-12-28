"""Tests for arabic_text.py: Arabic in a picture is drawn joined and from the right, never by Pillow (ID-1050)."""
import importlib.util
import json
import os
import shutil
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CHROME = any(os.path.exists(p) for p in ('C:/Program Files/Google/Chrome/Application/chrome.exe',
                                         '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')) or shutil.which('google-chrome')
try:
    import PIL  # noqa: F401
    HAS_PILLOW = True
except ImportError:
    HAS_PILLOW = False


def load(name):
    sys.path.insert(0, os.path.join(ROOT, 'scripts'))
    spec = importlib.util.spec_from_file_location(name.replace('-', '_'), os.path.join(ROOT, 'scripts', f'{name}.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@unittest.skipUnless(HAS_PILLOW, 'needs Pillow, which only the picture scripts use')
class ArabicText(unittest.TestCase):
    def test_every_arabic_caption_and_no_other_is_seen_as_arabic(self):
        arabic, play = load('arabic_text'), load('play-screenshots')
        for code, captions in play.CAPTIONS.items():
            for caption in captions:
                self.assertEqual(arabic.has_arabic(caption), code == 'ar', caption)

    def test_the_widget_words_in_arabic_are_seen_as_arabic(self):
        arabic, widget = load('arabic_text'), load('widget-pictures')
        with open(os.path.join(ROOT, 'lib', 'l10n', 'languages.json'), encoding='utf-8') as f:
            self.assertIn('ar', json.load(f))
        for *_, new, _, _ in widget.lines(widget.words('ar')):
            self.assertTrue(arabic.has_arabic(new), new)

    @unittest.skipUnless(CHROME, 'needs Chrome')
    def test_the_letters_are_joined(self):
        arabic = load('arabic_text')

        def gaps(text):
            """How many times the ink breaks off from left to right."""
            line = arabic.drawn(text, 700)
            inked = [line.crop((x, 0, x + 1, line.height)).getbbox() is not None for x in range(line.width)]
            return sum(1 for a, b in zip(inked, inked[1:]) if a and not b)

        self.assertEqual(gaps('محمية'), 0)
        self.assertGreater(gaps('\u200c'.join('محمية')), 0)  # with a mark between the letters that keeps them apart


if __name__ == '__main__':
    unittest.main()
