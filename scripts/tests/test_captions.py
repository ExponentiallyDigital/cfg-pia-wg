"""The store pictures' captions fit their pictures (ID-1352): seven of them, in four languages, ran off the edges in the stores."""
import importlib.util
import os
import tempfile
import unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
if importlib.util.find_spec('PIL'):
    _spec = importlib.util.spec_from_file_location('play_screenshots', os.path.join(ROOT, 'scripts', 'play-screenshots.py'))
    play = importlib.util.module_from_spec(_spec)
    _spec.loader.exec_module(play)


@unittest.skipUnless(importlib.util.find_spec('PIL'), 'needs Pillow, which only the picture scripts use')
class Captions(unittest.TestCase):
    def test_japanese_breaks_after_its_comma_and_keeps_every_character(self):
        # Ten to a line.
        self.assertEqual(play.wrap('すべてのチェック、動作を確認', len, 10), ['すべてのチェック、', '動作を確認'])

    def test_words_still_break_at_spaces_evenly(self):
        self.assertEqual(play.wrap('Every router option set from here', len, 18), ['Every router', 'option set', 'from here'])
        self.assertEqual(play.wrap('one two', len, 18), ['one two'])

    def test_a_caption_that_cannot_fit_is_given_back_whole_for_the_builder_to_refuse(self):
        self.assertEqual(play.wrap('すべてのチェックを記録', len, 5), ['すべてのチェックを記録'])

    @unittest.skipUnless(os.path.exists('C:/Windows/Fonts/YuGothB.ttc') and os.path.exists('C:/Windows/Fonts/msyhbd.ttc'), 'needs the fonts')
    def test_every_caption_is_whole_inside_its_picture(self):
        """Each is built as it is for the store, on a plain screen: no letter is drawn in the outer 15 points of either side."""
        build_on = play.Image.new('RGB', (1440, 3120), (0, 0, 0))
        seen = 0
        with tempfile.TemporaryDirectory() as folder:
            screen, out = os.path.join(folder, 'screen.png'), os.path.join(folder, 'out.png')
            build_on.save(screen)
            with mock.patch.object(play, 'background', lambda w, h: play.Image.new('RGB', (w, h), play.BG_TOP)):
                for language, _, _, captions in play.LANGUAGES:
                    for caption in captions if language != 'ar' else []:  # Arabic is drawn by Chrome, slowly, and its lines are short
                        play.build(screen, caption, play.font_path(), out, 1080, 1920)
                        with play.Image.open(out) as im:
                            for box in ((0, 0, 15, 600), (1065, 0, 1080, 600)):
                                bright = max(high for _, high in im.crop(box).getextrema())
                                self.assertLess(bright, 60, f'{language}: {caption}')
                        seen += 1
        self.assertEqual(seen, 11 * 8)

    def test_one_that_cannot_fit_stops_the_build(self):
        with tempfile.TemporaryDirectory() as folder:
            screen = os.path.join(folder, 'screen.png')
            play.Image.new('RGB', (1440, 3120)).save(screen)
            with self.assertRaises(SystemExit) as stopped:
                play.build(screen, 'W' * 60, play.font_path(), os.path.join(folder, 'out.png'), 1080, 1920)
            self.assertIn('too wide', str(stopped.exception))


if __name__ == '__main__':
    unittest.main()
