"""Whether Andrew has said go: work_item.py asks before it moves an item to CHANGELOG.md, the first step of building it (ID-1307).

On 2026-12-29 "Translated wording is also pre-approved", sent as the answer to "Shall I start building now?", was taken as
the go. The same mistake was made on 2026-10-01 with a choice of option. The rule was only in Claude's memory.

His words come from the session's own transcript, so they can't be ones Claude wrote. A message is his by the same test as
sent_words_on in scripts/correction-words.sh: not a tool result, a memory summary, a hook's output or a job's notification.
A message he sends while Claude is working is stored apart, as a queued command, and is read too.

It reads wording, so it is a net. It can't tell which items a go was for: that is still Claude's to read.
"""
import json
import os
import re
from pathlib import Path

GO = re.compile(r'\b(go|build|implement|make|start|do)\b', re.IGNORECASE)
# What turns a go round: "I did not say go", "make no changes until I say go", "don't build it now".
AGAINST = re.compile(r"\b(not|no|never|until|unless|wait|stop|before)\b|n['\u2019]t\b", re.IGNORECASE)
# Holding back the commit alone leaves the go standing: "build those fixes but do not commit".
COMMIT_ONLY = re.compile(r"\b(?:but |and )?(?:(?:do not|don['\u2019]t|no|without) commit(?:ting)?|(?:stop )?before (?:you |a |the )?commit(?:ting)?)\b",
                         re.IGNORECASE)
YES = re.compile(r'^\W*(yes|yep|yeah|ok|okay|sure|agreed|approved)( please)?\W*$', re.IGNORECASE)
# What a question also asks for when it isn't only about starting.
OTHER = re.compile(r'\b(wording|translat\w*|approv\w*|scope|option|plan|name)\b', re.IGNORECASE)


def _text(content):
    if isinstance(content, str):
        return content
    return ' '.join(b.get('text') or '' for b in content or [] if isinstance(b, dict) and b.get('type') == 'text')


def _is_tool_result(content):
    return isinstance(content, list) and any(isinstance(b, dict) and b.get('type') == 'tool_result' for b in content)


def conversation(path):
    """The messages of the transcript at [path], oldest first, as (who, text): 'andrew' or 'claude'."""
    out = []
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f:
            # Most of a transcript is tool output, so only a line that can be a message is parsed.
            if '"type":"user"' not in line and '"type":"assistant"' not in line and '"queued_command"' not in line:
                continue
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            kind = entry.get('type')
            message = entry.get('message') or {}
            if kind == 'assistant':
                who, text = 'claude', _text(message.get('content'))
            elif kind == 'user':
                if entry.get('isMeta') or entry.get('isCompactSummary') or _is_tool_result(message.get('content')):
                    continue
                if (entry.get('origin') or {}).get('kind', 'human') != 'human':
                    continue
                who, text = 'andrew', _text(message.get('content'))
            elif kind == 'attachment' and (entry.get('attachment') or {}).get('type') == 'queued_command':
                queued = entry['attachment']
                if (queued.get('origin') or {}).get('kind') != 'human':
                    continue
                who, text = 'andrew', _text(queued.get('prompt'))
            else:
                continue
            if text.strip():
                out.append((who, text))
    return out


def transcript(env=os.environ, home=None):
    """This session's transcript, or None when there isn't one to read."""
    session = env.get('CLAUDE_CODE_SESSION_ID', '')
    if not re.fullmatch(r'[0-9a-fA-F-]{8,}', session):
        return None
    return next((Path(home or Path.home()) / '.claude' / 'projects').glob(f'*/{session}.jsonl'), None)


def _flat(text):
    return ' '.join(text.replace('\u2019', "'").split())


def _sentences(text):
    """[text]'s sentences, a line break ending one too, each with the space in it made even."""
    parts = re.split(r'(?<=[.!?])\s+|\n+', text)
    return [_flat(p) for p in parts if p.strip()]


def _asked_only_to_start(text):
    """Whether the last question in Claude's [text] asks for the go and nothing else."""
    asked = [s for s in _sentences(text) if s.endswith('?')]
    if not asked:
        return False
    last = asked[-1]
    return bool(GO.search(last)) and not OTHER.search(last)


def _is_go(sentence):
    return bool(GO.search(sentence)) and not sentence.endswith('?') and not AGAINST.search(COMMIT_ONLY.sub('', sentence))


def why_not(words, messages):
    """None when [words] are Andrew's go in [messages], or why they aren't."""
    quote = _flat(words).lower()
    if not quote:
        return 'no words were given'
    found = False
    for i, (who, text) in enumerate(messages):
        if who != 'andrew' or quote not in _flat(text).lower():
            continue
        found = True
        if YES.match(_flat(text)):
            before = next((t for w, t in reversed(messages[:i]) if w == 'claude'), '')
            if YES.match(quote) and _asked_only_to_start(before):
                return None
            continue
        # The sentences the quote is in, so a "not" said about something else in the message doesn't count.
        whole = [s for s in _sentences(text) if s.lower() in quote or quote in s.lower()]
        if GO.search(quote) and any(_is_go(s) for s in whole):
            return None
    if not found:
        return 'they are not in a message Andrew sent in this session'
    return ('they do not say go: an approval of wording, translations, scope or an option is not a go, '
            'and a yes counts only when the question before it asked for the go and nothing else')
