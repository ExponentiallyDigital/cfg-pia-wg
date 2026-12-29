#!/usr/bin/env python3
"""Everything a new language needs translated, as numbered pieces of text: taken apart, checked, corrected, built (ID-1258).

  python scripts/language_units.py extract FOLDER            the English, in parts of about 2,500 words: FOLDER/en/NN.txt
  python scripts/language_units.py blind FOLDER CODE         FOLDER/CODE/tr/NN.txt without its names, for a reader: .../blind/NN.txt
  python scripts/language_units.py check FOLDER CODE         every fault a machine can see in FOLDER/CODE/tr
  python scripts/language_units.py check --app CODE          the same for a language the app already has, read from its files
  python scripts/language_units.py fix FOLDER CODE FILE      applies corrections, and lists what must be read again in .../reread.txt
  python scripts/language_units.py build FOLDER CODE         writes the language's own files into the project

A piece is a string of the app, a line of a guide without its bullet or heading marks, or a line of a listing. The guides are
always built from the pieces, so a correction is made there and nowhere else. The process is in
.claude/plans/plan_language-playbook.md. A file of pieces has, for each, a line `@@ NUMBER NAME` and then its text, with a line
break inside the text written as \\n.

The store descriptions are made from a shorter English, play-store/base_en.md and app-store/base_en.md, since a translation is longer
and the full one is at the stores' limit already.

A corrections file has, for each, a line `@@ NUMBER`, the old words, a line `->`, the new words and a line `===`. The old words
must be in that piece exactly once, or nothing at all is changed.
"""
import collections
import glob
import json
import os
import re
import sys

import patient_save

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GUIDES = ('README.md', 'QUICKSTART.md')
PART_WORDS = 2500

# A language's own characters round a button's name, where it has no capitals to show it.
QUOTES = {'ar': '«»', 'zh': '“”', 'zh_Hant': '「」', 'ja': '「」', 'ko': '‘’', 'th': '“”'}
# The plural forms a language can use beside `other` (Unicode CLDR).
PLURALS = {'ar': {'zero', 'one', 'two', 'few', 'many'}, 'ru': {'one', 'few', 'many'}, 'es': {'one', 'many'}, 'fr': {'one', 'many'},
           'it': {'one', 'many'}, 'pt': {'one', 'many'}, 'ja': set(), 'ko': set(), 'th': set(), 'vi': set(), 'zh': set(), 'zh_Hant': set()}
# Written without spaces between words.
UNSPACED = {'ja', 'th', 'zh', 'zh_Hant'}
# How an UNINSTALL line that did nothing starts, which need not end at a word.
STARTS = ('app/uninstallNonePrefix', 'app/uninstallLeftPrefix')
LISTING = {'Name': 30, 'Subtitle': 30, 'Promotional text': 170, 'Keywords': 100}

Unit = collections.namedtuple('Unit', 'name text limit')


def read(*path):
    with open(os.path.join(ROOT, *path), encoding='utf-8') as f:
        return f.read().replace('\r\n', '\n')


def write(path, text):
    os.makedirs(os.path.dirname(path) or '.', exist_ok=True)
    with patient_save.opened(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)
    with open(path, encoding='utf-8', newline='') as f:
        assert f.read() == text, path


# ── A guide's lines ─────────────────────────────────────────────────────────────────────────

MARKS = re.compile(r'^(\s*(?:>\s?)*(?:#+ |[-*] |\d+\. )?(?:\[!\w+\]\s*)?)(.*)$', re.S)
ALT = re.compile(r'^(\s*<img src="\./images/[^"]+" alt=")([^"]*)(".*)$')
TAGGED = re.compile(r'^(\s*<p align="center"><em>)(.*)(</em></p>\s*)$')
SAME_LINE = '\0'
ANCHOR = re.compile(r'^<a id="([^"]+)"></a>\s*$')


def split_line(line):
    """[line] as what stays, what is translated, and what stays after it; the middle is '' when nothing is."""
    for pattern in (ALT, TAGGED):
        if m := pattern.match(line):
            return m[1], m[2], m[3]
    bare = line.strip()
    if (not bare or bare.startswith(('<', '&nbsp;')) and not re.sub(r'<[^>]*>|&nbsp;|CFG-PIA-WG', '', bare).strip()
            or re.fullmatch(r'[-|: ]+', bare) or len(re.findall(r'\]\((?:README|QUICKSTART)[\w.]*\.md\)', bare)) > 3):
        return line, '', ''
    marks, text = MARKS.match(line).groups()
    return (marks, text.rstrip(), text[len(text.rstrip()):]) if text.strip() else (line, '', '')


def diagram_line(line):
    """The words in quotes in a line of a diagram, each a piece of its own; a tunnel's name and a setting are not. Every part but
    the line's last ends in SAME_LINE."""
    parts, start = [], 0
    if not line.startswith('%%'):
        for m in re.finditer(r'"([^"]+)"', line):
            if re.search(r'[^\W\d_]{2}', m[1]) and not re.match(r'wgc\d', m[1]):
                parts.append((line[start:m.start(1)], m[1], SAME_LINE))
                start = m.end(1)
    if not parts:
        return [(line, '', '')]
    return parts[:-1] + [(parts[-1][0], parts[-1][1], line[start:])]


def guide_lines(text):
    """Each line of a guide as (before, translated, after), code blocks left whole but for a diagram's words."""
    out, fenced = [], ''
    for line in text.split('\n'):
        fence = line.lstrip().startswith('```')
        if fenced == '```mermaid' and not fence:
            out += diagram_line(line)
        else:
            out.append((line, '', '') if fenced or fence else split_line(line))
        if fence:
            fenced = '' if fenced else line.strip()
    return out


def slug(heading):
    """The address GitHub gives a heading."""
    bare = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', re.sub(r'<[^>]*>', '', heading))
    return re.sub(r'[^\w\- ]', '', bare.strip().lower().replace('\\', '')).replace(' ', '-')


def build_guide(name, code, texts, own_pictures):
    """The guide [name] in [code], from its translated lines, in order. Each heading keeps the English one's address."""
    out, texts = [], iter(texts)
    for before, middle, after in guide_lines(read(name)):
        words = next(texts) if middle else ''
        # In a diagram, or a picture's description, the words stand between quote marks.
        assert not (before.endswith('"') and '"' in words), f'{name}: a quote mark inside a label: {words}'
        line = before + words + after
        if re.match(r'#+ $', before) and middle:
            anchor = f'<a id="{slug(middle)}"></a>'
            if anchor not in out[-3:]:
                out += [anchor, '']
        for guide in GUIDES:
            line = line.replace(f']({guide}', f']({guide[:-3]}.{code}.md')
            # The line of languages: this one is the plain word, and English the link (add_language.py puts a new one in).
            if '**English**' in line and (own := re.search(rf'\[([^\]]+)\]\({guide[:-3]}\.{code}\.md\)', line)):
                line = line.replace('**English**', f'[English]({guide})').replace(own[0], f'**{own[1]}**')
        line = re.sub(r'\./images/([^/"]+\.png)', lambda m: f'./images/{code}/{m[1]}' if m[1] in own_pictures else m[0], line)
        out.append(line)
    assert next(texts, None) is None, name
    return '\n'.join(out).replace(SAME_LINE + '\n', '')


# ── The pieces ──────────────────────────────────────────────────────────────────────────────

def strings(code):
    return {k: v for k, v in json.loads(read('lib', 'l10n', f'app_{code}.arb')).items() if not k.startswith('@')}


def android(folder):
    return dict(re.findall(r'<string name="(\w+)">(.*?)</string>', read('android/app/src/main/res', folder, 'strings.xml'), re.S))


def fields(listing):
    return {h: re.search(rf'^## {h}[^\n]*\n\n(.+?)$', listing, re.M)[1] for h in LISTING}


def translated_android_names():
    return list(android('values-de'))


def captions(code=None):
    source = read('scripts', 'play-screenshots.py')
    import ast
    if code is None:
        return [s[2] for s in ast.literal_eval(re.search(r'(?ms)^SHOTS = (\[.*?^\])', source)[1])]
    return ast.literal_eval(re.search(r'(?ms)^CAPTIONS = (\{.*?^\]\})', source)[1])[code]


def drawn_log(code):
    """The APP LOG lines a language's picture shows."""
    block = re.search(rf"(?ms)^  '{code}': \[\n(.*?)^  \],", read('test', 'release', 'readme_screenshots_test.dart'))
    return re.findall(r"^    '(.*)',$", block[1], re.M)


def english_units():
    units = [Unit(f'app/{k}', v, None) for k, v in strings('en').items()]
    names = translated_android_names()
    units += [Unit(f'android/{n}', android('values')[n], None) for n in names]
    keys = re.findall(r'^"(.*?)" = ', read('ios/CfgPiaWgWidget/de.lproj/Localizable.strings'), re.M)
    units += [Unit(f'ios/{i}', k, None) for i, k in enumerate(keys)]
    units.append(Unit('ios/network', re.search(r'NSLocalNetworkUsageDescription</key>\s*<string>(.*?)</string>', read('ios/Runner/Info.plist'))[1], None))
    units.append(Unit('play/short', read('play-store/description_short.md').strip(), 80))
    units += [Unit(f'apple/{h}', v, LISTING[h]) for h, v in fields(read('app-store/listing.md')).items()]
    units += [Unit(f'caption/{i}', c, None) for i, c in enumerate(captions())]
    for store in ('play-store', 'app-store'):
        units += [Unit(f'{store}/{i}', m, None) for i, m in enumerate(p[1] for p in guide_lines(read(store, 'base_en.md')) if p[1])]
    for guide in GUIDES:
        units += [Unit(f'{guide}/{i}', m, None) for i, m in enumerate(p[1] for p in guide_lines(read(guide)) if p[1])]
    return units


def app_units(code):
    """The same pieces in a language the app already has, from its files, by name. A guide that isn't line for line stops it."""
    out = {f'app/{k}': v for k, v in strings(code).items()}
    folder = {'zh_Hant': 'values-b+zh+Hant'}.get(code, f'values-{code}')
    out.update({f'android/{n}': t for n, t in android(folder).items()})
    lproj = {'zh': 'zh-Hans', 'zh_Hant': 'zh-Hant'}.get(code, code)
    out.update({f'ios/{i}': t for i, t in enumerate(re.findall(r'^".*?" = "(.*?)";$', read(f'ios/CfgPiaWgWidget/{lproj}.lproj/Localizable.strings'), re.M))})
    out['ios/network'] = re.search(r'= "(.*)";', read(f'ios/Runner/{lproj}.lproj/InfoPlist.strings'))[1]
    out['play/short'] = read('play-store', code, 'description_short.md').strip()
    out.update({f'apple/{h}': v for h, v in fields(read('app-store', code, 'listing.md')).items()})
    out.update({f'caption/{i}': c for i, c in enumerate(captions(code))})
    for name, path in [(s, f'{s}/{code}/description.md') for s in ('play-store', 'app-store')] + [(g, f'{g[:-3]}.{code}.md') for g in GUIDES]:
        out.update({f'{name}/{i}': m for i, m in enumerate(p[1] for p in guide_lines(read(path)) if p[1])})
    return out


# ── Files of pieces ─────────────────────────────────────────────────────────────────────────

def dump(rows):
    """[rows] of (number, name, text) as a file."""
    return ''.join(f'@@ {n}{" " + name if name else ""}\n' + text.replace('\\', '\\\\').replace('\n', '\\n') + '\n' for n, name, text in rows)


def unescape(text):
    return re.sub(r'\\(n|\\)', lambda m: '\n' if m[1] == 'n' else '\\', text)


def load(path):
    """A file of pieces as {number: text}. A number given twice stops it."""
    with open(path, encoding='utf-8-sig') as f:
        blocks = re.split(r'(?m)^@@ (\d+)[^\n]*\n', f.read().replace('\r\n', '\n'))
    out = {}
    for number, text in zip(blocks[1::2], blocks[2::2]):
        if int(number) in out:
            raise SystemExit(f'STOP: {path} has piece {number} twice')
        out[int(number)] = unescape(text[:-1] if text.endswith('\n') else text)
    return out


def load_folder(folder):
    out = {}
    for path in sorted(glob.glob(os.path.join(folder, '*.txt'))):
        for number, text in load(path).items():
            if number in out:
                raise SystemExit(f'STOP: piece {number} is in two files of {folder}')
            out[number] = text
    return out


def frozen(folder):
    """The English this batch was taken from: a change to it since stops everything."""
    with open(os.path.join(folder, 'units.json'), encoding='utf-8') as f:
        units = [Unit(*u) for u in json.load(f)]
    now = {u.name: u.text for u in english_units()}
    # The testing figures change with every build, and are put in each README by hand at the end.
    for u in units:
        if 'line-coverage' in u.text and re.sub(r'\d', '', u.text) == re.sub(r'\d', '', now.get(u.name, '')):
            now[u.name] = u.text
    if changed := [u.name for u in units if now.get(u.name) != u.text] + [n for n in now if n not in {u.name for u in units}]:
        raise SystemExit(f'STOP: the English has changed since it was taken: {", ".join(changed[:8])}')
    return units


def description(store, tr):
    """The [store] description with the lines of [tr] in it, or nothing when it has none."""
    texts = [t for n, t in tr.items() if n.startswith(store + '/')]
    lines = iter(texts)
    return '\n'.join(b + (next(lines) if m else '') + a for b, m, a in guide_lines(read(store, 'base_en.md'))) if texts else ''


# ── The checks ──────────────────────────────────────────────────────────────────────────────

# Explanations of an English idiom, which a translation without the idiom has no place for.
IDIOMS = re.compile(r'merriam-webster\.com|wikipedia\.org/wiki/Rosetta_Stone')
CAPITALS = re.compile(r'\*\*([^*\n]+)\*\*|`([^`\n]+)`')


def holders(text):
    # Not the words of a plural's branch: `one{server}`, `=0{none}`.
    return sorted(set(re.findall(r'\{([A-Za-z]\w*)(?=[},])', re.sub(r'\b(?:zero|one|two|few|many|other|=\d+)\s*\{\w+\}', '', text))))


def plural_faults(text, code):
    faults = []
    # Russian's `one` is 1, 21, 31: the figure has to be the count.
    if code == 'ru' and re.search(r'(?<!\w)one\{(?:[^{}]|\{\w+\})*(?<!\w)1 ', text):
        faults.append('its form for 1 says "1" for 21 too')
    for m in re.finditer(r'\{\w+, plural,', text):
        depth, i, forms = 1, m.end(), []
        while depth and i < len(text):
            if text[i] == '{':
                if depth == 1:
                    forms.append(re.search(r'([\w=]+)\s*$', text[m.end():i])[1])
                depth += 1
            elif text[i] == '}':
                depth -= 1
            i += 1
        if depth:
            return ['a brace is not closed']
        allowed = PLURALS.get(code, {'one'}) | {'other'}
        needed = {'other'} | ({'one', 'few', 'many'} if code == 'ru' else set())
        if wrong := [f for f in forms if not f.startswith('=') and f not in allowed]:
            faults.append(f'plural forms the language does not have: {wrong}')
        if {'=1', 'one'} <= set(forms):
            faults.append('has both =1 and one, and Flutter keeps only one')
        if missing := needed - set(forms):
            faults.append(f'plural forms missing: {sorted(missing)}')
    return faults


def numbers(text):
    text = re.sub(r'\{[^{}]*\}|=\d+\{', ' ', re.sub(r'\]\([^)]*\)|https?://\S+', ' ', text))
    return collections.Counter(re.sub(r'[.,\u00a0\u202f ](?=\d{3}(?!\d))', '', n) for n in re.findall(r'\d+(?:[.,\u00a0\u202f ]\d{3}(?!\d))*', text))


def section(text):
    """A heading's own number, `5.3.1`: another one means a line stands where its neighbour should."""
    m = re.match(r'\[?(\d+(?:\.\d+)*)\. ', text)
    return m[1] if m else ''


def faults(unit, text, code, names):
    """What is wrong with [text] as the translation of [unit]. [names] is every string of the app in the language."""
    en, found = unit.text, []
    if not text.strip():
        return ['empty']
    if holders(en) != holders(text):
        found.append(f'placeholders {holders(text)}, not {holders(en)}')
    if text.count('{') != text.count('}'):
        found.append('braces do not balance')
    found += plural_faults(text, code)
    if en.count('\n') != text.count('\n') and not unit.name.startswith('caption/'):
        found.append(f'{text.count(chr(10))} line breaks, not {en.count(chr(10))}')
    if code not in UNSPACED and unit.name not in STARTS and (en[:1] == ' ', en[-1:] == ' ') != (text[:1] == ' ', text[-1:] == ' '):
        found.append('a space at its start or end differs')
    if section(en) != section(text):
        found.append(f'is numbered {section(text) or "nothing"}, not {section(en) or "nothing"}')
    if unit.limit and len(text) > unit.limit:
        found.append(f'{len(text)} characters, over {unit.limit}')
    links = [sorted(link for link in re.findall(r'\]\(([^)]+)\)|href="([^"]+)"', re.sub(r'(README|QUICKSTART)\.' + code + r'\.md', r'\1.md', t))
                    if not IDIOMS.search(link[0])) for t in (en, text)]
    if links[0] != links[1]:
        found.append(f'links to {[a or b for a, b in links[1]]}, not {[a or b for a, b in links[0]]}')
    if text.count('**') % 2 or text.count('`') % 2:
        found.append('bold or code marks do not pair')
    whole = '\n'.join(names).upper()
    if not unit.name.startswith('app/') and code not in QUOTES:
        for name in (n.strip(' :.,') for m in CAPITALS.finditer(text) for n in (m[1] or m[2]).split(' > ')):
            if name == name.upper() and re.search(r'[^\W\d_]{3}', name) and name not in whole and name not in en:
                found.append(f'names {name}, which no string of the app has')
    if marks := QUOTES.get(code):
        for name in re.findall(f'{marks[0]}([^{marks[1]}]*){marks[1]}', text):
            if unit.name.startswith('app/') and name.upper() not in whole and '{' not in name and re.search(r'[^\x00-\x7f]', name):
                found.append(f'quotes {name}, which no string of the app has')
    return found


def bold(unit, text, code):
    """Whether the same parts of a guide stand out: one line that holds its neighbour's text usually differs in this."""
    found = []
    # A name can stand inside the language's own quote marks.
    start = text.lstrip(QUOTES.get(code, ' ')[0])
    if unit.text.startswith('**') and not start.startswith('**'):
        found.append('the English starts in bold and this does not')
    if unit.text.count('**') != text.count('**') and not unit.name.startswith('app/'):
        found.append(f'{text.count("**") // 2} bold parts, not {unit.text.count("**") // 2}')
    return found


def doubts(unit, text, code, names):
    """What may be wrong, for a reader to settle."""
    found = []
    if (marks := QUOTES.get(code)) and not unit.name.startswith('app/'):
        whole = '\n'.join(names).upper()
        # A guide quotes more than the names of buttons.
        found += [f'quotes {name}, which no string of the app has' for name in re.findall(f'{marks[0]}([^{marks[1]}]*){marks[1]}', text)
                  if name.upper() not in whole and re.search(r'[^\x00-\x7f]', name)]
    found += bold(unit, text, code)
    if numbers(unit.text) != numbers(text):
        found.append(f'numbers {sorted(numbers(text).elements())}, not {sorted(numbers(unit.text).elements())}')
    if text == unit.text and len(re.findall(r'[A-Za-z]{3,}', re.sub(r'`[^`]*`|\{[^}]*\}|https?://\S+', '', text))) > 3:
        found.append('the same as the English')
    return found


def uninstall_faults(units, tr):
    """The app reads whether an UNINSTALL line did nothing from how it starts (ID-1124)."""
    en = {u.name[4:]: u.text for u in units if u.name.startswith('app/')}
    prefixes = [n[4:] for n in STARTS]

    def nothing(words, key):
        return any(words[key].startswith(words[p]) for p in prefixes)

    theirs = {u.name[4:]: tr[u.name] for u in units if u.name.startswith('app/') and u.name in tr}
    if any(p not in theirs for p in prefixes):
        return []
    return [(f'app/{k}', 'does not start as its UNINSTALL prefix says') for k in en
            if re.match(r'un[A-Z]|setNoWidgetKeys$', k) and k in theirs and nothing(en, k) != nothing(theirs, k)]


def english_labels(units, tr):
    """A button or screen left under its English name: [(name, fault)]."""
    labels = {u.text: tr[u.name] for u in units if u.name.startswith('app/') and u.name in tr and u.text.isupper() and len(u.text) > 3}
    kept = {t for t in labels.values()}
    names = sorted((e for e, t in labels.items() if t != e and e not in kept), key=len, reverse=True)
    found = re.compile(r'(?<![\w-])(' + '|'.join(map(re.escape, names)) + r')(?![\w-])') if names else None
    out = []
    for u in units if found else []:
        text = re.sub(r'`[^`]*`|\]\([^)]*\)|"[^"]*"', ' ', tr.get(u.name, ''))
        for name in sorted(set(found.findall(text))):
            if name in u.text:
                out.append((u.name, f'says {name}, which is {labels[name]} in the app'))
    return out


def app_names(units, tr):
    """{an English string of the app: {what the app says for it}}, for the names a guide gives in bold or quotes."""
    known = collections.defaultdict(set)
    for u in units:
        if u.name.startswith('app/') and u.name in tr and '{' not in u.text and len(u.text) > 3 and u.text != u.text.lower():
            known[u.text.upper().rstrip('.:')].add(tr[u.name].rstrip('.:。： '))
    return known


def missing_labels(units, tr, known=None):
    """A button or screen the English names in bold or quotes, and the translation doesn't by the app's name: [(name, doubt)]."""
    known = app_names(units, tr) if known is None else known
    out = []
    for u in units:
        if u.name.startswith('app/') or u.name not in tr:
            continue
        for name in dict.fromkeys(a or b for a, b in re.findall(r'\*\*([^*\n]+)\*\*|"([^"\n]+)"', u.text)):
            theirs = known.get(name.upper().rstrip('.:'))
            if theirs and not any(t.upper() in tr[u.name].upper() for t in theirs):
                out.append((u.name, f'does not say {" or ".join(sorted(theirs))}, the app\'s name for {name}'))
    return out


def worded(text):
    """[text]'s length without its links' addresses and its code, which no language changes."""
    return len(re.sub(r'\]\([^)]*\)|<https?:[^>]*>|`[^`]*`', '', text))


def usual_length(units, tr):
    """How long a guide's line is in the language for each letter of the English, or None when there are too few to tell."""
    pairs = sorted(worded(tr[u.name]) / worded(u.text) for u in units if u.name in tr and not u.name.startswith('app/') and worded(u.text) > 60)
    return pairs[len(pairs) // 2] if len(pairs) >= 50 else None


def out_of_step(units, tr, usual=None):
    """Lines far longer or shorter than the language's usual, as when one holds its neighbour's text: [(name, doubt)]."""
    usual = usual or usual_length(units, tr)
    lines = [(u.name, worded(tr[u.name]) / worded(u.text) / usual) for u in units
             if usual and u.name in tr and not u.name.startswith('app/') and worded(u.text) > 60]
    return [(n, f'{r:.1f} times the usual length') for n, r in lines if not 0.55 < r < 1.8]


def check(units, tr, code):
    """([(name, fault)], [(name, doubt)]) for the translation [tr], by name."""
    units, wrong = list(units), []
    for text in ('play-store', 'app-store', *GUIDES):
        # One line more or less and every line after it is compared with the wrong one, so it is said once.
        want, got = ([n for n in names if n.startswith(text + '/')] for names in ([u.name for u in units], tr))
        if got and len(want) != len(got):
            wrong.append((text, f'{len(got)} lines, and the English has {len(want)}'))
            units = [u for u in units if u.name not in want]
            tr = {n: t for n, t in tr.items() if n not in got}
    for store in ('play-store', 'app-store'):
        if (size := len(description(store, tr))) > 4000:
            wrong.append((store, f'{size} characters, over 4000'))
    wrong += [(u.name, 'missing') for u in units if u.name not in tr]
    known = {u.name for u in units}
    wrong += [(n, 'not a piece of the English') for n in tr if n not in known]
    names = [t for n, t in tr.items() if n.startswith('app/')]
    maybe, same = [], collections.defaultdict(lambda: collections.defaultdict(list))
    for u in units:
        if u.name in tr:
            wrong += [(u.name, f) for f in faults(u, tr[u.name], code, names)]
            maybe += [(u.name, d) for d in doubts(u, tr[u.name], code, names)]
            if u.name.startswith('app/') and re.search(r'[^\W\d_]{3}', u.text):
                same[u.text][tr[u.name]].append(u.name[4:])
    for en, ways in same.items():
        if len(ways) > 1:
            maybe.append((f'app/{next(iter(ways.values()))[0]}', f'"{en}" is translated {len(ways)} ways: ' + '; '.join(f'{t} ({", ".join(k[:3])})' for t, k in ways.items())))
    return wrong + uninstall_faults(units, tr), maybe + english_labels(units, tr) + missing_labels(units, tr) + out_of_step(units, tr)


# ── The commands ────────────────────────────────────────────────────────────────────────────

def cmd_extract(folder):
    units = english_units()
    if os.path.exists(os.path.join(folder, 'units.json')):
        raise SystemExit(f'STOP: {folder} already has its English')
    write(os.path.join(folder, 'units.json'), json.dumps(units, ensure_ascii=False, indent=0))
    part, words, n = [], 0, 1
    for i, u in enumerate(units, 1):
        kind = u.name.split('/')[0]
        size = len(u.text.split())
        if part and (words + size > PART_WORDS or (kind in GUIDES or kind == 'android') and kind != units[i - 2].name.split('/')[0]):
            write(os.path.join(folder, 'en', f'{n:02}.txt'), dump(part))
            part, words, n = [], 0, n + 1
        part.append((i, u.name + (f' (at most {u.limit} characters)' if u.limit else ''), u.text))
        words += size
    write(os.path.join(folder, 'en', f'{n:02}.txt'), dump(part))
    back = load_folder(os.path.join(folder, 'en'))
    assert back == {i: u.text for i, u in enumerate(units, 1)}
    print(f'{len(back)} pieces, {sum(len(t.split()) for t in back.values())} words, in {n} parts read back')


def cmd_blind(folder, code):
    for path in sorted(glob.glob(os.path.join(folder, code, 'tr', '*.txt'))):
        write(os.path.join(folder, code, 'blind', os.path.basename(path)), dump((n, '', t) for n, t in load(path).items()))
    print(f'{len(load_folder(os.path.join(folder, code, "blind")))} pieces for the blind reader')


def by_name(folder, code, units):
    tr = load_folder(os.path.join(folder, code, 'tr'))
    return {units[n - 1].name if 0 < n <= len(units) else f'number {n}': t for n, t in tr.items()}


def cmd_check(folder, code):
    units = english_units() if folder == '--app' else frozen(folder)
    tr = app_units(code) if folder == '--app' else by_name(folder, code, units)
    number = {u.name: i for i, u in enumerate(units, 1)}
    wrong, maybe = check(units, tr, code)
    if folder != '--app':
        wrong += name_faults(settings(folder, code), tr)
    for title, rows in (('FAULT', wrong), ('LOOK AT', maybe)):
        for name, what in rows:
            print(f'{title} {number.get(name, "")} {name}: {what}')
    print(f'{code}: {len(tr)} of {len(units)} pieces, {len(wrong)} faults, {len(maybe)} to look at')
    return 1 if wrong else 0


def corrections(text):
    out = []
    for block in re.split(r'(?m)^===\s*$', text.replace('\r\n', '\n')):
        if not block.strip():
            continue
        m = re.fullmatch(r'\s*@@ (\d+)[^\n]*\n(.*?)\n->\n(.*?)\n?', block, re.S)
        if not m:
            raise SystemExit(f'STOP: not a correction: {block.strip()[:80]}')
        out.append((int(m[1]), unescape(m[2]), unescape(m[3])))
    return out


def cmd_fix(folder, code, path):
    with open(path, encoding='utf-8-sig') as f:
        wanted = corrections(f.read())
    files = {p: load(p) for p in sorted(glob.glob(os.path.join(folder, code, 'tr', '*.txt')))}
    home = {n: p for p, texts in files.items() for n in texts}
    refused = []
    for number, old, new in wanted:
        text = files[home[number]][number] if number in home else ''
        if not old or text.count(old) != 1:
            refused.append(f'{number}: the old words are there {text.count(old) if old else 0} times: {old[:60]}')
        else:
            files[home[number]][number] = text.replace(old, new)
    if refused:
        print('\n'.join(refused))
        print('STOP: nothing was changed')
        return 1
    units = frozen(folder)
    changed = sorted({n for n, _, _ in wanted})
    for p in {home[n] for n in changed}:
        write(p, dump((n, units[n - 1].name, t) for n, t in files[p].items()))
    now = load_folder(os.path.join(folder, code, 'tr'))
    write(os.path.join(folder, code, 'reread.txt'), dump((n, '', now[n]) for n in changed))
    print(f'{len(wanted)} corrections in {len(changed)} pieces read back; read those again: {folder}/{code}/reread.txt')
    return 0


def settings(folder, code):
    """CODE/language.json, or nothing for a language with none."""
    path = os.path.join(folder, code, 'language.json')
    if not os.path.exists(path):
        return {}
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def name_faults(info, tr):
    """The store name Andrew approved is sent as it is (ID-1049: a translator's own had gone in for all four languages)."""
    if 'storeName' in info and tr.get('apple/Name') != info['storeName']:
        return [('apple/Name', f'is {tr.get("apple/Name")}, and the approved name is {info["storeName"]}')]
    return []


def language_files(units, tr, code, info=None):
    """The files that are the language's own, by path. [info] is its language.json."""
    def texts(prefix):
        return [tr[u.name] for u in units if u.name.startswith(prefix + '/')]

    arb = {'@@locale': code, **{u.name[4:]: tr[u.name] for u in units if u.name.startswith('app/')}}
    own = set(os.listdir(os.path.join(ROOT, 'images', 'de')))
    out = {f'lib/l10n/app_{code}.arb': json.dumps(arb, ensure_ascii=False, indent=2) + '\n'}
    for guide in GUIDES:
        out[f'{guide[:-3]}.{code}.md'] = build_guide(guide, code, texts(guide), own)
    for store in ('play-store', 'app-store'):
        out[f'{store}/{code}/description.md'] = description(store, {u.name: tr[u.name] for u in units})
    out[f'play-store/{code}/description_short.md'] = tr['play/short'] + '\n'
    listing = read('app-store/de/listing.md')
    for h, v in fields(listing).items():
        assert listing.count(f'\n\n{v}\n') == 1, h
        listing = listing.replace(f'\n\n{v}\n', f'\n\n{tr["apple/" + h]}\n')
    # The German files are the pattern, so what they say of themselves is put in the new language's terms.
    if info:
        listing = listing.replace('in German:', f'in {info["name"]}:').replace('Used for de-DE (ID-1050).', f'Used for {" and ".join(info["appStore"])}.')
    out[f'app-store/{code}/listing.md'] = listing
    names = translated_android_names()
    xml = read('android/app/src/main/res/values-de/strings.xml')
    for n in names:
        text = tr[f'android/{n}'].replace("\\'", "'").replace("'", "\\'")
        xml = re.sub(rf'(<string name="{n}">).*?(</string>)', lambda m: m[1] + text + m[2], xml)
    out[f'android/app/src/main/res/values-{code}/strings.xml'] = xml
    ios = read('ios/CfgPiaWgWidget/de.lproj/Localizable.strings')
    for i, k in enumerate(re.findall(r'^"(.*?)" = ', ios, re.M)):
        ios = re.sub(rf'(?m)^("{re.escape(k)}" = ").*(";)$', lambda m: m[1] + tr[f'ios/{i}'].replace('"', '\\"') + m[2], ios)
    out[f'ios/CfgPiaWgWidget/{code}.lproj/Localizable.strings'] = ios.replace('German', info['name']) if info else ios
    plist = read('ios/Runner/de.lproj/InfoPlist.strings')
    out[f'ios/Runner/{code}.lproj/InfoPlist.strings'] = re.sub(r'(= ").*(";)', lambda m: m[1] + tr['ios/network'].replace('"', '\\"') + m[2], plist)
    return out


def cmd_build(folder, code):
    units = frozen(folder)
    tr = by_name(folder, code, units)
    info = settings(folder, code)
    if wrong := check(units, tr, code)[0] + name_faults(info, tr):
        raise SystemExit(f'STOP: {len(wrong)} faults, such as {wrong[0]}: run check')
    made = language_files(units, tr, code, info)
    for path, text in made.items():
        write(os.path.join(ROOT, path), text)
    print('\n'.join(made))
    print(f'{len(made)} files read back. Still by hand: the shared files plan_languages.md names')
    return 0


def main(args):
    commands = {'extract': (cmd_extract, 1), 'blind': (cmd_blind, 2), 'check': (cmd_check, 2), 'fix': (cmd_fix, 3), 'build': (cmd_build, 2)}
    if not args or args[0] not in commands or len(args) - 1 != commands[args[0]][1]:
        print(__doc__)
        return 2
    return commands[args[0]][0](*args[1:]) or 0


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8')
    sys.exit(main(sys.argv[1:]))
