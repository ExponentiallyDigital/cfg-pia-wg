"""release_report.py: the email of a release's times (ID-1340), from what GitHub kept of builds 636 and 637, read 2026-12-31.

The tables these are compared with are in .claude/plans/plan_release-report.md, which Andrew approved.
"""
import copy
import csv
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import release_report as rr

DATA = Path(__file__).with_name('data')


def facts(build):
    return json.loads((DATA / f'release_{build}.json').read_text(encoding='utf-8'))


def report(build, **local):
    return rr.Report(facts(build), local)


class ReleaseReport(unittest.TestCase):
    def test_build_637_is_the_table_in_the_plan_to_the_second(self):
        r = report(637, finished='2026-12-30T11:37:37Z')
        self.assertEqual([(name, rr.lasted(s), again) for name, _, s, _, again in r.steps()], [
            ('Commit, push, open pull request', '1 min 13 s', False), ('Pull request checks', '17 min 53 s', False),
            ('SonarCloud, merge and tag', '2 min 09 s', False), ('Release run', '1 h 10 min 57 s', True), ('App Store listing', '3 min 53 s', False),
            ('Google Play listing', '4 min 22 s', False), ('Promotions', '2 min 59 s', False), ('Between steps', '55 s', False)])
        self.assertEqual((rr.lasted(r.total), r.retries), ('1 h 44 min 21 s', 2))
        self.assertEqual([note for name, note, *_ in r.steps() if 'listing' in name], ['28 pictures sent, 196 kept', '90 pictures sent, 270 kept'])

    def test_the_steps_add_up_to_the_total_and_the_attempts_to_the_release_run(self):
        for build in (636, 637):
            r = report(build)
            self.assertEqual(sum(s for _, _, s, _, _ in r.steps()), r.total)
            run = r.runs['release'][0]
            self.assertAlmostEqual(sum(s for _, _, s, _ in r.attempts()), rr.seconds(run['made'], run['ended']), delta=2)
            n, parts = r.iphone()
            job = next(j for j in run['attempts'][n - 1]['jobs'] if j['name'] == rr.IPHONE)
            self.assertAlmostEqual(sum(s for _, s in parts), rr.seconds(job['began'], job['ended']), delta=2)

    def test_each_attempt_says_what_became_of_it(self):
        self.assertEqual([(a, b) for a, b, _, _ in report(637).attempts()], [
            ('1: checks and Android app', 'iPhone: no Mac'), ('2: iPhone app', 'lost its connection'), ('Waited for a person to start it again', ''),
            ('3: iPhone app', 'built and uploaded'), ('Starting the attempts', '')])
        self.assertEqual([(a, b) for a, b, _, _ in report(636).attempts()], [
            ('1: checks and Android app', 'iPhone: no Mac'), ('2: waited for a Mac', 'none came'), ('3: waited for a Mac', 'got one'),
            ('3: iPhone app', 'built and uploaded'), ('Starting the attempts', '')])

    def test_the_email_has_every_card_and_github_s_own_message(self):
        page = rr.write_html(report(637, finished='2026-12-30T11:37:37Z', starts=4, scripts={'Full tests': 520}))
        for text in ('Build 637 is released', 'finished 30 December 2026 at 10:37 pm', 'Promoted to production at 10:37 pm', 'Uploaded at 10:21 pm',
                     'Retried: iPhone build, attempt 1', 'GitHub had no free Mac', 'not acquired by Runner', 'Unable to make request: ENOTFOUND"</span>', 'Each step', 'Inside the release run',
                     'side by side, so they overlap', 'Attempt 3: iPhone app', 'Full tests 8 min 40 s, release script started 4 times'):
            self.assertIn(text, page)
        self.assertNotIn('self-hosted', page)
        self.assertNotIn('STOPPED', page)
        for picture in ('<img', '<script', 'http://'):
            self.assertNotIn(picture, page)

    def stopped(self):
        """Build 637 as it stood when the script stopped: two attempts, and nothing after the release run."""
        f = facts(637)
        run = next(r for r in f['runs'] if r['kind'] == 'release')
        run['attempts'] = run['attempts'][:2]
        run.update(result='failure', ended='2026-12-30T10:52:51Z')
        f['runs'] = [r for r in f['runs'] if r['kind'] in ('checks', 'release')]
        return rr.Report(f, {'finished': '2026-12-30T10:52:58Z', 'stopped': "the release run ended 'failure' <here>"})

    def test_a_release_that_stopped_says_why_and_what_reached_the_stores(self):
        page = rr.write_html(self.stopped())
        for text in ('Build 637 STOPPED', 'the release run ended &#x27;failure&#x27; &lt;here&gt;', rr.NEXT, 'In internal testing, not in production',
                     'Nothing sent. The build on sale is unchanged.', 'Did not pass', 'Not started', 'where it stopped', 'Release run'):
            self.assertIn(text, page)
        self.assertNotIn('is released', page)
        self.assertNotIn('Each step', page)
        self.assertEqual(self.stopped().retries, 1)
        self.assertIn("lost its connection", rr.write_text(self.stopped()))

    def test_a_name_and_a_cause_it_does_not_know_are_shown_as_they_are(self):
        f = facts(637)
        attempt = next(r for r in f['runs'] if r['kind'] == 'release')['attempts'][0]
        new = copy.deepcopy(next(j for j in attempt['jobs'] if j['name'].startswith('CodeQL (java')))
        new.update(name='A job made later', result='failure', says=['Something else went wrong'])
        attempt['jobs'].append(new)
        page = rr.write_html(rr.Report(f))
        self.assertIn('A job made later', page)
        self.assertIn('Retried: A job made later, attempt 1', page)
        self.assertIn('Something else went wrong', page)
        self.assertNotIn('Something else went wrong"</span> It was started again. Nothing was wrong', page)

    def test_the_shares_of_the_tests_are_each_shown(self):
        f = facts(637)
        jobs = next(r for r in f['runs'] if r['kind'] == 'release')['attempts'][0]['jobs']
        whole = next(j for j in jobs if j['name'] == 'Quality & static analysis')
        jobs += [{**whole, 'name': f'Flutter tests ({n} of 3)'} for n in (1, 2, 3)]
        self.assertTrue({f'Full tests, {n} of 3' for n in (1, 2, 3)} <= {name for name, _, _ in rr.Report(f).side_by_side()})

    def test_the_clock_is_melbourne_s_in_summer_and_in_winter(self):
        for utc, there in (('2026-12-30T11:37:00Z', '10:37 pm'), ('2026-07-01T02:05:00Z', '12:05 pm'),
                           ('2026-10-03T15:59:00Z', '1:59 am'), ('2026-10-03T16:00:00Z', '3:00 am'),
                           ('2027-04-03T15:59:00Z', '2:59 am'), ('2027-04-03T16:00:00Z', '2:00 am')):
            self.assertEqual(rr.clock(utc), there, utc)

    def test_a_listing_s_pictures_are_counted_as_it_printed_them_then_and_now(self):
        old = '2026-12-30T11:29:19.5Z   en-AU APP_IPHONE_67: 7 kept, 1 sent\n2026-12-30T11:34:07.4Z ##[notice]Google Play pictures: 270 kept, 90 sent\n'
        new = ('2027-01-02T01:00:00.0Z   fr-FR, iPhone: 7 kept, 1 sent (1 of 28)\n2027-01-02T01:00:01.0Z ar, 7-inch tablet: 6 kept, 2 sent (2 of 45)\n'
               '2027-01-02T01:00:02.0Z   pictures: 196 kept and 28 sent, in 3 min 2 s\n')
        self.assertEqual(rr.count_pictures(old), (7, 1))
        self.assertEqual(rr.count_pictures(new), (13, 3))

    def test_the_line_for_each_release_is_kept_once(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'times.csv'
            for build in (637, 636, 637):
                rr.record(report(build), path)
            with path.open(encoding='utf-8', newline='') as f:
                rows = list(csv.DictReader(f))
        self.assertEqual([(r['build'], r['release_run_s'], r['retries'], r['result']) for r in rows],
                         [('636', '4371', '2', 'released'), ('637', '4257', '2', 'released')])

    def test_this_pc_s_times_are_those_of_this_release(self):
        text = ('1000\t1500\tFull tests\tpassed\n90000\t90520\tFull tests\tpassed\n90600\t90700\tPreflight\tpassed\n91000\t91000\tRelease script\tstarted 637\n'
                '92000\t92000\tRelease script\tstarted 637\n1\t92100\tRelease script\tstarted 636\nnot a line\n')
        self.assertEqual(rr.local_times(text, '637', '1970-01-02T00:00:00Z'), {'starts': 2, 'scripts': {'Full tests': 520, 'Preflight': 100}})

    def test_the_mail_has_both_forms_and_goes_to_the_address_in_the_environment(self):
        sent = []

        class Server:
            def __init__(self, host, port, **_):
                sent.append((host, port))

            def __enter__(self):
                return self

            def __exit__(self, *_):
                return False

            def login(self, *who):
                sent.append(who)

            def send_message(self, m):
                sent.append(m)

        with tempfile.TemporaryDirectory() as folder, mock.patch.object(rr.smtplib, 'SMTP_SSL', Server), mock.patch.dict(
                os.environ, {'SMTP_USERNAME': 'from@example.com', 'SMTP_PASSWORD': 'x', 'MAIL_TO': 'to@example.com'}), mock.patch('builtins.print'):
            rr.main(['write', str(DATA / 'release_637.json'), '--out', folder])
            rr.main(['send', folder])
        m = sent[2]
        self.assertEqual((m['To'], m['Subject']), ('to@example.com', 'cfg-pia-wg: Build 637 is released'))
        self.assertEqual([p.get_content_type() for p in m.iter_parts()], ['text/plain', 'text/html'])
        # Gmail cuts a message off at 102 KB.
        self.assertLess(len(m.get_body(('html',)).get_content()), 100_000)


if __name__ == '__main__':
    unittest.main()
