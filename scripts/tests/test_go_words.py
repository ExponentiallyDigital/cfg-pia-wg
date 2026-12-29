"""go_words.py: an item is started only on words of Andrew's that say go, and an approval alone isn't one (ID-1307)."""
import json
import tempfile
import unittest
from pathlib import Path

import go_words

ASKED = ('claude', 'The plan is ready. Shall I start building now?')


def said(text, before=ASKED):
    return [before, ('andrew', text)]


class GoWordsTest(unittest.TestCase):
    def test_words_that_say_go_pass(self):
        for text, quote in (
            ('Go: build all work items in BACKLOG section 1. Stop before committing.', 'Go: build all work items in BACKLOG section 1.'),
            ('Yes, build the fix for ID-7 now', 'build the fix for ID-7'),
            ('1. Approved.\n2. Yes.\nGo: implement all work items.', 'Go: implement all work items.'),
            ('Go: build those fixes but do not commit.', 'Go: build those fixes but do not commit.'),
            ('go', 'go'),
            ('Yes, make those three changes.', 'yes, MAKE  those three changes'),
            ('Don’t change the icon. Go on all four.', 'Go on all four.'),
            ('Yes, build it but don’t commit', 'build it'),
        ):
            self.assertIsNone(go_words.why_not(quote, said(text)), text)

    def test_an_approval_is_not_a_go(self):
        # The first is what was taken as the go on 2026-12-29, as the answer to this very question.
        for text in ('Translated wording is also pre-approved', 'All wording approved, include both changes in ID-7',
                     'Option 1, explain it in more detail', 'Yes, option 1.'):
            self.assertIn('do not say go', go_words.why_not(text, said(text)), text)

    def test_a_go_that_is_held_back_or_asked_about_is_not_one(self):
        for text, quote in (
            ('No. I did not say go.', 'go'),
            ('Make no changes until I say go.', 'go'),
            ('Agreed, but don’t build it now.', 'build it now'),
            ("Agreed, but don't build it now.", 'build it'),
            ('How would you build that?', 'build that'),
            ('Wait before you start.', 'start'),
        ):
            self.assertIn('do not say go', go_words.why_not(quote, said(text)), text)

    def test_a_plain_yes_counts_only_after_a_question_that_asked_for_the_go_alone(self):
        self.assertIsNone(go_words.why_not('Yes.', said('Yes.')))
        for asked in ('Is this wording right?', 'Do you approve the wording, and shall I start building?', 'It is ready.'):
            self.assertIn('do not say go', go_words.why_not('Yes.', said('Yes.', ('claude', asked))), asked)

    def test_words_he_did_not_send_are_refused(self):
        messages = [('claude', 'You said: go, build it.'), ('andrew', 'Thanks.')]
        self.assertIn('not in a message', go_words.why_not('go, build it', messages))
        self.assertIn('no words', go_words.why_not('  ', messages))

    def test_only_his_messages_are_read_from_a_transcript(self):
        def user(content, **more):
            return {'type': 'user', 'message': {'content': content}, **more}

        entries = [
            user('typed go one'),
            user([{'type': 'text', 'text': 'typed go two'}], origin={'kind': 'human'}),
            user([{'type': 'tool_result', 'content': 'file says go'}]),
            user('summary says go', isCompactSummary=True),
            user('hook says go', isMeta=True),
            user('job says go', origin={'kind': 'task-notification'}),
            {'type': 'attachment', 'attachment': {'type': 'queued_command', 'origin': {'kind': 'human'}, 'prompt': [{'type': 'text', 'text': 'queued go'}]}},
            {'type': 'attachment', 'attachment': {'type': 'queued_command', 'origin': {'kind': 'task-notification'}, 'prompt': 'queued job go'}},
            {'type': 'assistant', 'message': {'content': [{'type': 'text', 'text': 'Claude says go'}, {'type': 'tool_use'}]}},
        ]
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            path = home / '.claude' / 'projects' / 'p' / '1234abcd-0000.jsonl'
            path.parent.mkdir(parents=True)
            path.write_text('\n'.join(json.dumps(e, separators=(',', ':')) for e in entries) + '\nnot json "type":"user"\n', encoding='utf-8')
            found = go_words.transcript({'CLAUDE_CODE_SESSION_ID': '1234abcd-0000'}, home)
            self.assertEqual(found, path)
            self.assertEqual(go_words.conversation(found), [
                ('andrew', 'typed go one'), ('andrew', 'typed go two'), ('andrew', 'queued go'), ('claude', 'Claude says go')])
            self.assertIsNone(go_words.transcript({}, home))
            self.assertIsNone(go_words.transcript({'CLAUDE_CODE_SESSION_ID': '../../x'}, home))


if __name__ == '__main__':
    unittest.main()
