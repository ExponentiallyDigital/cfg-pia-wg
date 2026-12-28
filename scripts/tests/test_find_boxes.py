"""find_boxes.py finds a planted box and passes real Chinese text (ID-1136).

Skipped where numpy, Pillow or the Windows fonts are missing, as on the checks' Linux machine.
"""
import os
import tempfile
import unittest

try:
    from PIL import Image, ImageDraw, ImageFont

    import find_boxes
    ABLE = all(os.path.exists(p) for p in find_boxes.fonts().values()) and os.path.exists('C:/Windows/Fonts/msyh.ttc')
except ImportError:
    ABLE = False


@unittest.skipUnless(ABLE, 'needs numpy, Pillow and the Windows fonts the pictures are drawn with')
class FindBoxesTest(unittest.TestCase):
    def draw(self, text, font):
        folder = tempfile.mkdtemp()
        path = os.path.join(folder, 'picture.png')
        im = Image.new('L', (400, 100), 18)
        ImageDraw.Draw(im).text((20, 20), text, font=ImageFont.truetype(font, 40), fill=232)
        im.save(path)
        return path

    def test_a_character_the_font_has_not_is_found(self):
        for name, font in find_boxes.fonts().items():
            path = self.draw('DNS \u4e2d', font)
            self.assertTrue(find_boxes.hits(path)[1], name)
            self.assertEqual(1, find_boxes.main([path]))

    def test_chinese_drawn_properly_is_not(self):
        path = self.draw('\u7aef\u53e3\u56de\u65e5\u65e7\u52a0', 'C:/Windows/Fonts/msyh.ttc')
        self.assertEqual(0, find_boxes.main([path]))


if __name__ == '__main__':
    unittest.main()
