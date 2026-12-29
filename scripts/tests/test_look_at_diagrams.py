"""scripts/look_at_diagrams.py: what it takes from a file, the page it draws and the answer it reads. Chrome is stood in for."""
import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import look_at_diagrams as look

TWO = 'Text\n\n```mermaid\nflowchart LR\n  A --> B\n```\n\n```sh\nls\n```\n\n```mermaid\nflowchart TB\n  C --> D\n```\n'


def answer(said):
    return '<pre id="out">RESULT' + json.dumps({'said': said, 'size': [700, 500]}).replace('"', '&quot;') + 'END</pre>'


class LookAtDiagrams(unittest.TestCase):
    def run_on(self, text, said):
        """main() on one file holding [text], with a Chrome that says [said] and writes the picture it is asked for."""
        def chrome(_folder, _page, *options):
            for option in options:
                if option.startswith('--screenshot='):
                    Path(option.split('=', 1)[1]).write_bytes(b'png')
            return answer(said) if said is not None else ''
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(look, 'chrome', chrome), \
                mock.patch.object(look, 'CHROME', __file__), mock.patch.object(look.glob, 'glob', lambda _: [__file__]):
            file = Path(folder) / 'guide.md'
            file.write_text(text, encoding='utf-8')
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = look.main([str(file), '--out', str(Path(folder) / 'out')])
            return code, out.getvalue()

    def test_takes_only_the_mermaid_blocks_in_order(self):
        for text in (TWO, TWO.replace('\n', '\r\n')):
            self.assertEqual(look.diagrams_in(text), ['flowchart LR\n  A --> B\n', 'flowchart TB\n  C --> D\n'])

    def test_the_page_has_the_diagram_the_colour_and_nothing_left_to_fill_in(self):
        page = look.page_for(['A["</script>"] @@THEME@@'], 'light', 'file:///m.js')
        self.assertIn('#ffffff', page)
        self.assertIn('src="file:///m.js"', page)
        self.assertIn('<\\/script>', page)
        self.assertEqual(page.count('@@'), 2, "only the diagram's own text")
        self.assertIn('#0d1117', look.page_for(['A'], 'dark', 'm'))

    def test_a_drawn_file_gives_two_pictures_and_their_sizes(self):
        code, out = self.run_on(TWO, [{'w': 447, 'h': 216}, {'w': 681, 'h': 361}])
        self.assertEqual(code, 0)
        self.assertEqual(out.count('447 x 216, 681 x 361'), 2)
        self.assertIn('guide.md.dark.png', out)
        self.assertIn('guide.md.light.png', out)

    def test_a_diagram_that_cannot_be_drawn_fails_and_says_why(self):
        code, out = self.run_on(TWO, [{'w': 1, 'h': 1}, {'error': 'Parse error on line 2'}])
        self.assertEqual(code, 1)
        self.assertIn('NOT DRAWN: Parse error on line 2', out)

    def test_a_page_that_never_finished_fails(self):
        code, out = self.run_on(TWO, None)
        self.assertEqual(code, 1)
        self.assertIn('the page did not finish', out)

    def test_a_file_with_no_diagram_fails(self):
        code, out = self.run_on('Text only\n', [])
        self.assertEqual(code, 1)
        self.assertIn('no diagram in it', out)

    def test_says_what_is_missing(self):
        out = io.StringIO()
        with mock.patch.object(look.glob, 'glob', lambda _: []), contextlib.redirect_stdout(out):
            self.assertEqual(look.main(['x.md']), 1)
        self.assertIn('STOP', out.getvalue())


if __name__ == '__main__':
    unittest.main()
