#!/usr/bin/env python3
"""How long each step of a release took, and what was retried, as an email (ID-1340).

  python scripts/release_report.py gather --build 637 --tag v0.8.267 --out FACTS     what GitHub kept of that release, as JSON
  python scripts/release_report.py write FACTS --out FOLDER [--local JSON]           report.html, report.txt and subject.txt
  python scripts/release_report.py record FACTS [--local JSON]                       its line in scripts/ci-data/release-times.csv
  python scripts/release_report.py local --times FILE [--since TIME --build 637 --stopped WHY]   what GitHub doesn't know, for --local
  python scripts/release_report.py send FOLDER                                       emails what write made, with the login in the environment

.github/workflows/release_report.yml gathers, writes and sends; scripts/drive-release.sh starts it when a release ends or stops.
Everything here is public already, as GitHub's runs are: times, names of steps, results and GitHub's own messages.

[local] is {"finished": TIME, "stopped": "why, when it did", "next": "what to do", "starts": how often the release script was
started, "scripts": {"Full tests": seconds, ...}}, every part optional. The layout is Andrew's approved one
(.claude/plans/plan_release-report.md), in tables and inline styles only, since mail programs drop the rest.
"""
import argparse
import csv
import html
import json
import os
import re
import smtplib
import ssl
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from email.message import EmailMessage
from pathlib import Path

import patient_save

ROOT = Path(__file__).resolve().parent.parent
REPO = os.environ.get('GITHUB_REPOSITORY', 'ExponentiallyDigital/cfg-pia-wg')
TIMES = ROOT / 'scripts' / 'ci-data' / 'release-times.csv'
WAITED = 120  # a pause between two attempts longer than this was spent waiting for somebody to start the next

IPHONE = 'Signed iOS build'
# What a person calls each job. One that isn't here is shown as GitHub has it, never left out.
CALLED = {
    'Build the Android release': 'Build and sign Android app', 'CodeQL (java-kotlin)': 'Code scan, Java and Kotlin',
    'CodeQL (actions)': 'Code scan, workflows', 'CodeQL (python)': 'Code scan, Python',
    'Quality & static analysis': 'Code quality', 'Publish the Android release': 'Publish Android app', IPHONE: 'iPhone build',
    'Send the iPhone app built earlier': 'Send the iPhone app built early',
    'osv-scan': 'Scan of the packages', 'zizmor workflow scan': 'Scan of the workflows', 'MobSF security scan': 'Scan of the apps',
}
# Steps that say more than their job does.
WITHIN = {
    'Flutter tests with coverage': 'Full tests', 'Wait for the quality and security checks': 'Android waited for the checks',
    'Upload to Google Play': 'Upload to Google Play', 'Upload release to Google Play Store': 'Upload to Google Play',
}
# The iPhone job's steps, by the first words of their names.
IPHONE_PARTS = [('Archive', 'Build the app'), ('Export the .ipa', 'Sign it for the App Store'), ('Have Apple check', "Apple's check of the app"),
                ('Upload to TestFlight', 'Upload to TestFlight'), ('Upload to App Store Connect', 'Upload to TestFlight'),
                ('Upload the recorded', 'Upload to TestFlight'), ('TestFlight notes', 'TestFlight notes and testers')]
# A cause that is known: what its message holds, what went wrong, and that in a few words. None of them is a fault of the app's.
CAUSES = [
    (r'was not acquired by Runner', 'GitHub had no free Mac', 'no Mac'),
    (r'ENOTFOUND|NameResolutionError|Could not resolve host|name resolution|nodename nor servname', "GitHub's machine lost its connection",
     'lost its connection'),
    (r'HTTP 429|Too Many Requests', 'A download was refused as one too many', 'a download was refused'),
]


# ── Reading GitHub ─────────────────────────────────────────────────────────────────────────

def gh(path, text=False):
    """GitHub's answer to [path], with the login's own token on a PC, whatever tokens the shell has (ID-981)."""
    env, extra = dict(os.environ), []
    if not env.get('GITHUB_ACTIONS'):
        for name in ('GITHUB_TOKEN', 'GH_TOKEN', 'AI_AGENT', 'CLAUDECODE'):
            env.pop(name, None)
    if text:
        extra = ['--allow-escape-sequences'] if '--allow-escape-sequences' in subprocess.run(
            ['gh', 'api', '--help'], capture_output=True, encoding='utf-8', errors='replace', env=env).stdout else []
    done = subprocess.run(['gh', 'api', *extra, f'repos/{REPO}/{path}'], capture_output=True, encoding='utf-8', errors='replace', env=env)
    if done.returncode:
        raise RuntimeError(f'gh api {path}: {done.stderr.strip()[:300]}')
    return done.stdout if text else json.loads(done.stdout)


def messages(job):
    """What GitHub says of a job that didn't pass, without the lines that say nothing."""
    notes = gh(f'check-runs/{job["id"]}/annotations')
    found = [' '.join(n['message'].split())[:300] for n in notes if n.get('annotation_level') == 'failure']
    return [m for m in found if not m.startswith('Process completed with exit code')] or found


def job_facts(job):
    return {'name': job['name'].split(' / ')[-1], 'result': job['conclusion'], 'made': job['created_at'], 'began': job['started_at'],
            'ended': job['completed_at'], 'says': [] if job['conclusion'] == 'success' else messages(job),
            'steps': [[s['name'], s['started_at'], s['completed_at'], s['conclusion']] for s in job.get('steps', [])
                      if s['conclusion'] not in ('skipped', None) and s.get('started_at')]}


def run_facts(run, kind):
    """One run with every attempt of it. A later attempt lists the jobs it didn't repeat too, and those are left out of it."""
    attempts = []
    for n in range(1, run['run_attempt'] + 1):
        began = gh(f'actions/runs/{run["id"]}/attempts/{n}')['run_started_at']
        jobs = gh(f'actions/runs/{run["id"]}/attempts/{n}/jobs?per_page=100')['jobs']
        attempts.append({'began': began, 'jobs': [job_facts(j) for j in jobs if j['conclusion'] != 'skipped' and (j['completed_at'] or '') >= began]})
    return {'kind': kind, 'id': run['id'], 'title': run['display_title'], 'made': run['created_at'], 'ended': run['updated_at'],
            'result': run['conclusion'], 'attempts': attempts}


def count_pictures(log):
    """(kept, sent) from a listing run's log: a line for each language and device, as the scripts print them."""
    found = re.findall(r'Z +[A-Za-z0-9-]+,? [A-Za-z0-9_ -]+: (\d+) kept, (\d+) sent', log)
    return sum(int(k) for k, _ in found), sum(int(s) for _, s in found)


def gather(build, tag):
    release = gh(f'actions/workflows/release.yml/runs?branch={tag}&event=push&per_page=1')['workflow_runs']
    if not release:
        raise RuntimeError(f'GitHub has no release run for {tag}')
    release = release[0]
    pull = gh(f'commits/{release["head_sha"]}/pulls')[0]
    head = pull['head']['sha']
    runs = [run_facts(r, 'checks') for r in gh(f'actions/workflows/quality_and_security.yml/runs?head_sha={head}&event=pull_request')['workflow_runs'][:1]]
    runs.append(run_facts(release, 'release'))
    for workflow, kind in (('app_store_listing.yml', 'apple'), ('play_listing.yml', 'google')):
        later = [r for r in gh(f'actions/workflows/{workflow}/runs?per_page=50&branch=main')['workflow_runs']
                 if r['display_title'].endswith('publish') and r['created_at'] > release['created_at']]
        # The first since the release run, and never one that says it is another build's.
        for r in [r for r in reversed(later) if f'build {build} ' in r['display_title'] or ' - build ' not in r['display_title']][:1]:
            log = ''.join(gh(f'actions/jobs/{j["id"]}/logs', text=True) for j in gh(f'actions/runs/{r["id"]}/jobs')['jobs'])
            runs.append({**run_facts(r, kind), 'pictures': count_pictures(log)})
    promotions = [r for r in gh('actions/workflows/promote.yml/runs?per_page=50')['workflow_runs']
                  if r['display_title'].startswith(f'Promote build {build} - ') and 'dry run' not in r['display_title']]
    runs += [run_facts(r, 'promotion') for r in reversed(promotions)]
    return {'build': build, 'version': tag, 'commit': gh(f'commits/{head}')['commit']['committer']['date'], 'pull': pull['number'], 'runs': runs}


# ── Times ──────────────────────────────────────────────────────────────────────────────────

def moment(text):
    return datetime.fromisoformat(text.replace('Z', '+00:00'))


def seconds(a, b):
    return max(0, round((moment(b) - moment(a)).total_seconds()))


def lasted(s):
    s = round(s)
    if s < 60:
        return f'{s} s'
    if s < 3600:
        return f'{s // 60} min {s % 60:02d} s'
    return f'{s // 3600} h {s % 3600 // 60} min {s % 60:02d} s'


def melbourne(text):
    """[text], a UTC time, as the clock in Melbourne shows it. Worked out here, since Python on Windows has no table of zones:
    summer time is from the first Sunday of October to the first Sunday of April, and changes at 16:00 UTC the day before."""
    at = moment(text)

    def first_sunday(month):
        day = datetime(at.year, month, 1, tzinfo=timezone.utc)
        return day + timedelta(days=(6 - day.weekday()) % 7, hours=-8)

    return at + timedelta(hours=11 if at >= first_sunday(10) or at < first_sunday(4) else 10)


def clock(text):
    t = melbourne(text)
    return f'{t.hour % 12 or 12}:{t.minute:02d} {"am" if t.hour < 12 else "pm"}'


def cause(says):
    """(what went wrong, a few words for it, GitHub's message). The first two are None when the cause isn't a known one."""
    for message in says:
        for pattern, wrong, short in CAUSES:
            if re.search(pattern, message):
                return wrong, short, brief(message)
    return None, None, brief((says or ['GitHub gave no message'])[0])


def brief(message, most=130):
    """[message], cut after a whole word when it is long: GitHub adds advice and links to some."""
    message = message.split(' If you are using self-hosted')[0]
    return message if len(message) <= most else message[:most].rsplit(' ', 1)[0] + ' ...'


class Report:
    """What the email says, worked out from [facts] and [local]."""

    def __init__(self, facts, local=None):
        self.facts, self.local = facts, local or {}
        self.runs = {k: [r for r in facts['runs'] if r['kind'] == k] for k in ('checks', 'release', 'apple', 'google', 'promotion')}
        self.stopped = self.local.get('stopped')
        self.finished = self.local.get('finished') or max((r['ended'] for r in facts['runs']), default=facts['commit'])
        self.total = seconds(facts['commit'], self.finished)
        self.retries = sum(len(r['attempts']) - 1 for r in facts['runs'])

    def steps(self):
        """(name, note, seconds, the run to open, whether it was retried), one after the other: they add up to the total."""
        out, at, between = [], self.facts['commit'], 0
        for run in self.runs['checks']:
            out += [('Commit, push, open pull request', '', seconds(at, run['made']), None, False),
                    ('Pull request checks', 'all passed' if run['result'] == 'success' else run['result'], seconds(run['made'], run['ended']), run,
                     len(run['attempts']) > 1)]
            at = run['ended']
        for run in self.runs['release']:
            n = len(run['attempts'])
            out += [('SonarCloud, merge and tag', '', seconds(at, run['made']), None, False),
                    ('Release run', f'{n} attempts' if n > 1 else '', seconds(run['made'], run['ended']), run, n > 1)]
            at = run['ended']
        for kind, name in (('apple', 'App Store listing'), ('google', 'Google Play listing')):
            for run in self.runs[kind]:
                kept, sent = run.get('pictures', (0, 0))
                between += seconds(at, run['made'])
                out.append((name, f'{sent} pictures sent, {kept} kept' if kept or sent else '', seconds(run['made'], run['ended']), run, len(run['attempts']) > 1))
                at = run['ended']
        moved = self.runs['promotion']
        if moved:
            between += seconds(at, moved[0]['made'])
            to = 'production' if 'PRODUCTION' in moved[-1]['title'] else moved[-1]['title'].split(' to ')[-1]
            out.append(('Promotions', f'to {to}', seconds(moved[0]['made'], moved[-1]['ended']), moved[-1], any(len(p['attempts']) > 1 for p in moved)))
            at = moved[-1]['ended']
        return [*out, ('Between steps', '', between + seconds(at, self.finished), None, False)]

    def failures(self):
        """(run, attempt, job) for each job that didn't pass."""
        return [(run, n, job) for run in self.facts['runs'] for n, attempt in enumerate(run['attempts'], 1) for job in attempt['jobs']
                if job['result'] != 'success']

    def attempts(self):
        """(name, note, seconds, colour) for the parts of the release run, one after the other: they add up to it."""
        out, starting = [], 0
        for run in self.runs['release'][:1]:
            last = run['made']
            for n, attempt in enumerate(run['attempts'], 1):
                gap = seconds(last, attempt['began'])
                if n > 1 and gap > WAITED:
                    out.append(('Waited for a person to start it again', '', gap, 'wait'))
                else:
                    starting += gap
                rows, last, more = self._attempt(n, attempt)
                out, starting = out + rows, starting + more
            starting += seconds(last, run['ended'])
        return [*out, ('Starting the attempts', '', starting, 'rest')]

    @staticmethod
    def _attempt(n, attempt):
        """(its rows, when it ended, the seconds in none of them) for attempt [n]."""
        phone = next((j for j in attempt['jobs'] if j['name'] == IPHONE), None)
        others = [CALLED.get(j['name'], j['name']) for j in attempt['jobs'] if j['name'] != IPHONE]
        short = None if not phone or phone['result'] == 'success' else cause(phone['says'])[1] or 'failed'
        if others or not phone:
            ended = max((j['ended'] for j in attempt['jobs']), default=attempt['began'])
            note = f'iPhone: {short}' if short else 'iPhone app too' if phone else ''
            return [(f'{n}: {"checks and Android app" if n == 1 else ", ".join(others)}', note, seconds(attempt['began'], ended), 'go')], ended, 0
        if short == 'no Mac':
            return [(f'{n}: waited for a Mac', 'none came', seconds(attempt['began'], phone['ended']), 'wait')], phone['ended'], 0
        wait, rows = seconds(attempt['began'], phone['began']), []
        if wait > 30:
            rows, wait = [(f'{n}: waited for a Mac', 'got one', wait, 'wait')], 0
        rows.append((f'{n}: iPhone app', short or 'built and uploaded', seconds(phone['began'], phone['ended']), 'wait' if short else 'go'))
        return rows, phone['ended'], wait

    def side_by_side(self):
        """(name, seconds, colour) for the first attempt's jobs of half a minute or more, longest first, with the steps that say more."""
        rows = []
        for job in [j for run in self.runs['release'][:1] for j in run['attempts'][0]['jobs'] if j['name'] != IPHONE]:
            share = re.search(r'\((\d of \d)\)$', job['name'])
            inside = [(WITHIN[name] + (f', {share[1]}' if share else ''), seconds(a, b), 'rest' if 'waited' in WITHIN[name] else 'go')
                      for name, a, b, _ in job['steps'] if name in WITHIN]
            rows += inside or [(CALLED.get(job['name'], job['name']), seconds(job['began'], job['ended']), 'go')]
        return sorted([r for r in rows if r[1] >= 30], key=lambda r: -r[1])

    def iphone(self):
        """(the attempt, (name, seconds) for each part of the iPhone job that passed), one after the other."""
        for n, job in [(n, j) for run in self.runs['release'][:1] for n, a in enumerate(run['attempts'], 1) for j in a['jobs']
                       if j['name'] == IPHONE and j['result'] == 'success']:
            parts, other = {}, 'Set up the Mac'
            for name, began, ended, _ in job['steps']:
                part = next((called for start, called in IPHONE_PARTS if name.startswith(start)), None)
                if part:
                    other = 'Everything else'
                parts[part or other] = parts.get(part or other, 0) + seconds(began, ended)
            rest = parts.pop('Everything else', 0)
            # With what lies between GitHub's own steps, which belongs to none of them.
            parts['Everything else'] = max(rest, seconds(job['began'], job['ended']) - sum(parts.values()))
            return n, list(parts.items())
        return None, []

    def sent_at(self, *names):
        """When the release run's step of one of [names] passed, or None."""
        for run in self.runs['release'][:1]:
            for _, _, ended, _ in [s for a in run['attempts'] for j in a['jobs'] for s in j['steps'] if s[3] == 'success' and s[0].startswith(names)]:
                return ended
        return None

    def stores(self):
        """(store, where the build is in it)."""
        moved = [p for p in self.runs['promotion'] if p['result'] == 'success']
        live = next((p['ended'] for p in moved if 'PRODUCTION' in p['title']), None)
        google, apple = self.sent_at('Upload to Google Play', 'Upload release to Google'), self.sent_at('Upload to TestFlight', 'Upload to App Store', 'Upload the recorded')
        track = moved[-1]['title'].split(' to ')[-1] if moved else 'internal testing'
        return [
            ('Google Play', f'Promoted to production at {clock(live)}' if live else f'In {track}, not in production' if google else 'Nothing sent'),
            ('App Store', f'Sent to App Review at {clock(live)}' if live else 'Nothing sent. The build on sale is unchanged.'),
            ('TestFlight', f'Uploaded at {clock(apple)}' if apple else 'Nothing sent'),
        ]

    def where_it_stopped(self):
        names = {'promotion': 'Promotions', 'google': 'Google Play listing', 'apple': 'App Store listing', 'release': 'Release run'}
        return next((name for kind, name in names.items() if self.runs[kind]), 'Before the release run')

    def subject(self):
        return f'Build {self.facts["build"]} STOPPED' if self.stopped else f'Build {self.facts["build"]} is released'


# ── The email ──────────────────────────────────────────────────────────────────────────────

FONT = "font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"
BACK, CARD, LINE, TEXT, SOFT = '#12141A', '#1E2128', '#2E3240', '#E8EAF0', '#8892A4'
GO, WAIT, STOP, REST = '#00D4AA', '#EF9F27', '#FF5C5C', '#4A5268'
COLOURS = {'go': GO, 'wait': WAIT, 'rest': REST}
TABLE = '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"'
CELL = f'{FONT}font-size:13px;line-height:17px;'
e = html.escape


def card(inside, edge=LINE, top=None):
    border = f'border:1px solid {edge};' + (f'border-top:4px solid {top};' if top else '')
    return (f'<tr><td style="padding:0 0 8px;">{TABLE}>\n<tr><td bgcolor="{CARD}" style="background:{CARD};{border}border-radius:8px;'
            f'padding:{"10px 12px" if top else "9px 12px"};{FONT}">{inside}</td></tr></table></td></tr>\n')


def heading(text, note='', colour=TEXT):
    small = f'<span style="font-size:12px;font-weight:400;color:{SOFT};">&nbsp; {e(note)}</span>' if note else ''
    return f'<div style="font-size:14px;line-height:18px;font-weight:700;color:{colour};padding-bottom:3px;">{e(text)}{small}</div>'


def words(markup):
    return f'<div style="font-size:13px;line-height:18px;color:{TEXT};">{markup}</div>'


def bars(rows):
    """[rows] of (name, note, seconds, colour, run to open), each with a bar as long as its share of the longest."""
    longest, out = max([r[2] for r in rows] + [1]), f'{TABLE}>\n'
    for name, note, took, colour, run in rows:
        shown = (f'<a href="https://github.com/{REPO}/actions/runs/{run["id"]}" style="color:{TEXT};text-decoration:underline;">{e(name)}</a>'
                 if run else e(name)) + (f' <span style="font-size:12px;color:{SOFT};">{e(note)}</span>' if note else '')
        wide = max(2, round(100 * took / longest))
        rest = '' if wide >= 100 else '<td style="font-size:0;line-height:3px;">&nbsp;</td>'
        out += (f'<tr><td style="padding:4px 0 2px;{CELL}color:{TEXT};">{shown}</td><td align="right" valign="top" style="padding:4px 0 2px 10px;{CELL}'
                f'color:{TEXT};white-space:nowrap;">{lasted(took)}</td></tr>\n<tr><td colspan="2">{TABLE}>\n<tr><td width="{wide}%" '
                f'bgcolor="{COLOURS[colour]}" style="background:{COLOURS[colour]};font-size:0;line-height:3px;height:3px;">&nbsp;</td>{rest}</tr>'
                '</table></td></tr>\n')
    return out + '</table>'


def pairs(rows):
    return f'{TABLE}>\n' + ''.join(
        f'<tr><td valign="top" style="padding:2px 12px 2px 0;{CELL}color:{SOFT};white-space:nowrap;">{e(a)}</td>'
        f'<td width="100%" valign="top" style="padding:2px 0;{CELL}color:{TEXT};">{e(b)}</td></tr>\n' for a, b in rows) + '</table>'


def head_card(r):
    colour, day = STOP if r.stopped else GO, melbourne(r.finished)
    again = next((s for s in r.runs['release'] if len(s['attempts']) > 1), None)
    third = ((r.where_it_stopped(), 'where it stopped') if r.stopped else
             (lasted(seconds(again['made'], again['attempts'][-1]['began'])), 'before the attempt that worked') if again else ('1', 'attempt was enough'))
    facts = [(lasted(r.total), 'commit to the stop' if r.stopped else 'commit to production'),
             (str(r.retries), 'retry' if r.retries == 1 else 'retries'), third]
    cells = ''.join(f'<td width="33%" valign="top" style="padding:8px 8px 0 0;{FONT}"><div style="font-size:18px;line-height:22px;font-weight:700;'
                    f'color:{TEXT};">{e(big)}</div><div style="font-size:12px;line-height:15px;color:{SOFT};">{e(small)}</div></td>' for big, small in facts)
    when = f'{r.facts["version"]}, {"stopped" if r.stopped else "finished"} {day.day} {day:%B %Y} at {clock(r.finished)}'
    return card(f'<div style="font-size:19px;line-height:24px;font-weight:700;color:{colour};">{e(r.subject())}</div><div style="font-size:13px;'
                f'line-height:17px;color:{SOFT};">{e(when)}</div>{TABLE}>\n<tr>{cells}</tr></table>', top=colour)


def retry_card(run, n, job):
    wrong, _, message = cause(job['says'])
    passed = ', and that attempt passed' if n + 1 == len(run['attempts']) and run['result'] == 'success' else ''
    return card(heading(f'Retried: {CALLED.get(job["name"], job["name"])}, attempt {n}', colour=WAIT) + words(
        f'{e(wrong) + ": " if wrong else ""}<span style="color:{SOFT};">"{e(message)}"</span> It was started again{passed}.'
        + (' Nothing was wrong with the app.' if wrong else '')), WAIT)


def done_rows(r):
    """What was done, for a release that stopped."""
    out = []
    for kind, name in (('checks', 'Pull request checks'), ('release', 'Release run'), ('apple', 'App Store listing'), ('google', 'Google Play listing')):
        run = next(iter(r.runs[kind]), None)
        out.append((name, f'{"Passed" if run["result"] == "success" else "Did not pass"}, {lasted(seconds(run["made"], run["ended"]))}' if run else 'Not started'))
    return [*out, ('Promotions', ', '.join(p['title'].split(' - ')[-1] for p in r.runs['promotion']) or 'Not started')]


NEXT = 'Ask Claude to read the failed run, and to start the release script again once the cause is known. It carries on from where it stopped.'


def write_html(r):
    body = head_card(r)
    if r.stopped:
        body += card(heading('Why it stopped', colour=STOP) + words(e(r.stopped)), STOP)
        body += card(heading('What to do next') + words(e(r.local.get('next') or NEXT)))
    body += card(heading('What reached the stores' if r.stopped else 'Where it is now') + pairs(r.stores()))
    if r.stopped:
        body += card(heading('What was done') + pairs(done_rows(r)))
    # The last attempt's failure is why a release stopped, and has a card of its own.
    body += ''.join(retry_card(run, n, job) for run, n, job in r.failures() if n < len(run['attempts']))
    if not r.stopped:
        body += card(heading('Each step') + bars([(name, note, s, 'wait' if again else 'rest' if name == 'Between steps' else 'go', run)
                                                  for name, note, s, run, again in r.steps()]))
    for run in r.runs['release'][:1]:
        body += card(heading('Inside the release run', f'{lasted(seconds(run["made"], run["ended"]))}, by attempt') + bars([(*row, None) for row in r.attempts()]))
        body += card(heading('Attempt 1: checks and Android', 'side by side, so they overlap') + bars([(name, '', s, c, None) for name, s, c in r.side_by_side()]))
    n, parts = r.iphone()
    if parts:
        body += card(heading(f'Attempt {n}: iPhone app', 'one after the other') + bars(
            [(name, '', s, 'rest' if name == 'Everything else' else 'go', None) for name, s in parts]))
    body += card(heading('Scripts on the PC') + words(e(pc_scripts(r))))
    return (f'<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><meta name="color-scheme" content="dark">'
            f'<meta name="supported-color-schemes" content="dark"><style>:root{{color-scheme:dark;}}</style><title>{e(r.subject())}</title></head>'
            f'<body bgcolor="{BACK}" style="margin:0;background:{BACK};">{TABLE} bgcolor="{BACK}" style="background:{BACK};">\n'
            f'<tr><td align="center" style="padding:8px;">{TABLE} style="max-width:640px;">\n{body}'
            f'<tr><td style="padding:0 12px 4px;{FONT}font-size:12px;color:{SOFT};">Melbourne time. Tap an underlined step to open it on GitHub.</td></tr>'
            '</table></td></tr></table></body></html>\n')


def pc_scripts(r):
    out = [f'{name} {lasted(s)}' for name, s in (r.local.get('scripts') or {}).items()]
    if r.local.get('starts'):
        out.append(f'release script started {r.local["starts"]} time{"" if r.local["starts"] == 1 else "s"}')
    return ', '.join(out) or 'Not timed for this build'


def write_text(r):
    """The same in plain text, for a mail program that shows no HTML and for the run's own log."""
    out = [r.subject(), f'{r.facts["version"]}, {lasted(r.total)}, {r.retries} {"retry" if r.retries == 1 else "retries"}', '']
    out += [f'Why it stopped: {r.stopped}', f'What to do next: {r.local.get("next") or NEXT}', ''] if r.stopped else []
    out += [*(f'{a}: {b}' for a, b in r.stores()), '']
    for _, n, job in r.failures():
        wrong, _, message = cause(job['says'])
        out.append(f'Attempt {n}, {CALLED.get(job["name"], job["name"])}: {wrong + ": " if wrong else ""}"{message}"')
    return '\n'.join([*out, '', *(f'{name}{f" ({note})" if note else ""}: {lasted(s)}' for name, note, s, _, _ in r.steps()), f'Total: {lasted(r.total)}',
                      '', f'Scripts on the PC: {pc_scripts(r)}']) + '\n'


# ── One line for each release, and this PC's own times ─────────────────────────────────────

COLUMNS = ['build', 'version', 'commit_utc', 'finished_utc', 'total_s', 'checks_s', 'release_run_s', 'app_store_listing_s', 'google_play_listing_s',
           'promotions_s', 'retries', 'result']


def record(r, path=TIMES):
    took = {name: s for name, _, s, _, _ in r.steps()}
    row = dict(zip(COLUMNS, map(str, [
        r.facts['build'], r.facts['version'].lstrip('v'), r.facts['commit'], r.finished, r.total,
        *(took.get(n, '') for n in ('Pull request checks', 'Release run', 'App Store listing', 'Google Play listing', 'Promotions')),
        r.retries, 'stopped' if r.stopped else 'released']), strict=True))
    rows = []
    if path.exists():
        with path.open(encoding='utf-8', newline='') as f:
            rows = [x for x in csv.DictReader(f) if x['build'] != row['build']]
    with patient_save.opened(path, 'w', encoding='utf-8', newline='') as f:
        w = csv.DictWriter(f, fieldnames=COLUMNS, lineterminator='\n')
        w.writeheader()
        w.writerows(sorted([*rows, row], key=lambda x: int(x['build'])))
    return row


def local_times(text, build, since=None):
    """{"starts": n, "scripts": {...}} from the lines scripts/times-lib.sh keeps: when it began, when it ended, its name, its result.
    A start of the release script counts when it was for [build], and a script's time is that of its last run that passed."""
    after, last, starts = moment(since).timestamp() if since else 0, {}, 0
    for parts in [line.split('\t') for line in text.splitlines()]:
        if len(parts) != 4 or not (parts[0].isdigit() and parts[1].isdigit()) or int(parts[1]) < after:
            continue
        if parts[2] == 'Release script':
            starts += parts[3] == f'started {build}'
        elif parts[3] == 'passed':
            last[parts[2]] = int(parts[1]) - int(parts[0])
    return {'starts': starts, 'scripts': last}


def send(folder):
    """Emails the report, the HTML with the plain text beside it, as the PIA key check sends its own."""
    m = EmailMessage()
    m['From'], m['To'] = os.environ['SMTP_USERNAME'], os.environ['MAIL_TO']
    m['Subject'] = 'cfg-pia-wg: ' + (folder / 'subject.txt').read_text(encoding='utf-8')
    m.set_content((folder / 'report.txt').read_text(encoding='utf-8'))
    m.add_alternative((folder / 'report.html').read_text(encoding='utf-8'), subtype='html')
    with smtplib.SMTP_SSL('smtp.gmail.com', 465, context=ssl.create_default_context(), timeout=60) as s:
        s.login(os.environ['SMTP_USERNAME'], os.environ['SMTP_PASSWORD'])
        s.send_message(m)
    print('Sent.')


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest='what', required=True)
    g = sub.add_parser('gather')
    g.add_argument('--build', required=True)
    g.add_argument('--tag', required=True)
    g.add_argument('--out', type=Path, required=True)
    for name in ('write', 'record'):
        p = sub.add_parser(name)
        p.add_argument('facts', type=Path)
        p.add_argument('--local', default='')
        p.add_argument('--out', type=Path, required=name == 'write')
    p = sub.add_parser('local')
    p.add_argument('--times', type=Path, required=True)
    for name in ('--since', '--build', '--stopped'):
        p.add_argument(name)
    sub.add_parser('send').add_argument('folder', type=Path)
    args = parser.parse_args(argv)
    if args.what == 'gather':
        facts = gather(args.build, args.tag)
        args.out.write_text(json.dumps(facts, indent=1) + '\n', encoding='utf-8', newline='\n')
        print(f'GitHub has {len(facts["runs"])} runs of build {args.build}')
    elif args.what == 'local':
        found = local_times(args.times.read_text(encoding='utf-8') if args.times.exists() else '', args.build, args.since)
        found['finished'] = datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
        print(json.dumps({**found, **({'stopped': args.stopped[:900]} if args.stopped else {})}))
    elif args.what == 'send':
        send(args.folder)
    else:
        report = Report(json.loads(args.facts.read_text(encoding='utf-8')), json.loads(args.local or '{}'))
        if args.what == 'record':
            print(record(report, args.out or TIMES))
            return
        args.out.mkdir(parents=True, exist_ok=True)
        for name, text in (('report.html', write_html(report)), ('report.txt', write_text(report)), ('subject.txt', report.subject())):
            (args.out / name).write_text(text, encoding='utf-8')
        print(write_text(report))


if __name__ == '__main__':
    sys.exit(main())
