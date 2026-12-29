"""Draws the Mermaid diagrams of Markdown files as pictures, for Claude to look at before Andrew is shown them.

    python scripts/look_at_diagrams.py QUICKSTART.md QUICKSTART.ar.md [--out build/diagrams] [--last]

One picture a file on GitHub's dark page and one on its light page. Each diagram is drawn at its own size and again at a
phone's width. It prints each picture's path and each diagram's size, and exits 1 when a diagram can't be drawn.

Why: the quick start's DNS diagram took 17 drafts, judged by measured gaps and never looked at, and the faults in the two
rejected ones drawn afterwards showed at a glance (2026-12-29). The picture is what Mermaid on this PC draws: GitHub's
version may differ, so a diagram is looked at there too once it is pushed.
"""
import argparse
import glob
import html
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe'
MERMAID = '~/.vscode/extensions/shd101wyy.markdown-preview-enhanced-*/crossnote/dependencies/mermaid/mermaid.min.js'
PHONE = 340
PAGES = {'dark': ('#0d1117', 'dark'), 'light': ('#ffffff', 'default')}

PAGE = '''<!doctype html><meta charset="utf-8"><script src="@@MERMAID@@"></script>
<body style="margin:12px;background:@@COLOUR@@;font:13px sans-serif;color:#888"><div id="all"></div><pre id="out" style="display:none"></pre><script>
mermaid.initialize({startOnLoad: false, theme: '@@THEME@@'});
const DIAGRAMS = @@DIAGRAMS@@, said = [];
(async () => {
  for (let i = 0; i < DIAGRAMS.length; i++) {
    const row = document.createElement('div');
    row.style = 'display:flex;gap:30px;align-items:flex-start;margin-bottom:24px';
    document.getElementById('all').append('diagram ' + (i + 1), row);
    try {
      for (const phone of [false, true]) {
        const {svg} = await mermaid.render('d' + i + (phone ? 'p' : ''), DIAGRAMS[i]);
        const box = document.createElement('div');
        box.innerHTML = svg;
        row.append(box);
        const s = box.querySelector('svg'), v = s.viewBox.baseVal, scale = phone ? Math.min(1, @@PHONE@@ / v.width) : 1;
        s.style.maxWidth = 'none';
        s.setAttribute('width', v.width * scale);
        s.setAttribute('height', v.height * scale);
        if (!phone) said.push({w: Math.round(v.width), h: Math.round(v.height)});
      }
    } catch (e) { said.push({error: String(e).slice(0, 300)}); }
  }
  const size = [document.documentElement.scrollWidth, document.documentElement.scrollHeight];
  document.getElementById('out').textContent = 'RESULT' + JSON.stringify({said, size}) + 'END';
})();
</script>'''


def diagrams_in(text):
    """The source of each Mermaid block in [text], in order."""
    return re.findall(r'^```mermaid\n(.*?)^```', text.replace('\r\n', '\n'), re.S | re.M)


def page_for(diagrams, page, mermaid):
    """The web page that draws [diagrams] on GitHub's [page], 'dark' or 'light'."""
    colour, theme = PAGES[page]
    # '</' is broken up so that a label can't end the script it is inside.
    source = json.dumps(diagrams).replace('</', '<\\/')
    values = {'MERMAID': mermaid, 'COLOUR': colour, 'THEME': theme, 'PHONE': str(PHONE), 'DIAGRAMS': source}
    return re.sub('@@([A-Z]+)@@', lambda m: values[m.group(1)], PAGE)


def result_in(dom):
    """What the page said about itself: each diagram's size or fault, and the page's size."""
    found = re.search(r'RESULT(\{.*?\})END</pre>', dom, re.S)
    return json.loads(html.unescape(found.group(1))) if found else None


def chrome(folder, page, *options):
    done = subprocess.run([CHROME, '--headless=new', '--disable-gpu', '--allow-file-access-from-files', '--virtual-time-budget=20000',
                           f'--user-data-dir={folder}/chrome', *options, page.as_uri()],
                          capture_output=True, text=True, encoding='utf-8', timeout=60, check=False)
    return done.stdout


def draw(diagrams, page, picture, mermaid):
    """Draws [diagrams] into [picture] and returns what the page said."""
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
        source = Path(folder) / 'page.html'
        source.write_text(page_for(diagrams, page, mermaid), encoding='utf-8')
        result = result_in(chrome(folder, source, '--window-size=1500,900', '--dump-dom'))
        if result:
            wide, high = result['size']
            chrome(folder, source, f'--window-size={max(wide, 600) + 20},{high + 20}', f'--screenshot={picture}')
        return result


def look(file, out, last, mermaid):
    """Draws one file on both pages. True when every diagram was drawn."""
    diagrams = diagrams_in(Path(file).read_text(encoding='utf-8'))
    if not diagrams:
        print(f'{file}: no diagram in it')
        return False
    good = True
    for page in PAGES:
        picture = (out / f'{Path(file).name}.{page}.png').resolve()
        picture.unlink(missing_ok=True)
        result = draw(diagrams[-1:] if last else diagrams, page, picture, mermaid)
        faults = ['the page did not finish'] if not result else [d['error'] for d in result['said'] if 'error' in d]
        if faults or not picture.exists():
            good = False
            print(f'{file} ({page}): NOT DRAWN: {"; ".join(faults) or "no picture was made"}')
        else:
            print(f'{picture.as_posix()}: ' + ', '.join(f'{d["w"]} x {d["h"]}' for d in result['said']))
    return good


def main(arguments):
    parser = argparse.ArgumentParser(description='Draw the diagrams of Markdown files as pictures.')
    parser.add_argument('files', nargs='+')
    parser.add_argument('--out', default='build/diagrams')
    parser.add_argument('--last', action='store_true', help="only each file's last diagram")
    options = parser.parse_args(arguments)
    found = sorted(glob.glob(os.path.expanduser(MERMAID)))
    if not found or not Path(CHROME).exists():
        print("STOP: this needs Chrome and VS Code's Markdown Preview Enhanced extension, which holds Mermaid")
        return 1
    out = Path(options.out)
    out.mkdir(parents=True, exist_ok=True)
    drawn = [look(file, out, options.last, Path(found[-1]).as_uri()) for file in options.files]
    return 0 if all(drawn) else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
