# Plan: one email at the end of a release, saying how long each step took and what was retried

Where it stands is in its item's own lines in BACKLOG.md or CHANGELOG.md, not here.

## What Andrew asked, 2026-12-30

"could we also have a log for the script that you run to do all of this that gives us timings as one email when everything is complete which gives a summary of the major steps that happened and how long each took plus the total for the entire process? I'd like to know how long things took in total and for the scripts themselves, plus if anything had to be retried etc."

## What there is today

- `scripts/drive-release.sh` prints each step with its time, and keeps none of it.
- GitHub keeps the start and end of every run, every attempt of it and every job, so a retry can be read afterwards.
- The weekly PIA key check already emails Andrew from GitHub. The mail login and his address are GitHub secrets, and this PC has neither.
- `scripts/ci-data/` keeps the durations of single jobs and steps, and nothing says how long a whole release took.

## The design

1. **`scripts/release_report.py BUILD`** reads the pull request's checks, the release run, the listing runs and the promotions from GitHub, every attempt of each, and writes the report. It can be run again for any release GitHub still has.
2. **`drive-release.sh` records its own start, its end and each time it was started**, in a file git ignores, and runs the report when it ends.
3. **The scripts on this PC** that come before a release (`full-test.sh`, `ios-tests.sh`, `release-preflight.sh`) add their own start, end and result to the same file, so the report has them too.
4. **A small workflow, `release_report.yml`, sends it**, with the same mail step and secrets as the PIA key check. The report's text is passed to it. That text would be public, as GitHub's runs are, so it holds times, step names and results only.
5. **A report that can't be made or sent never fails a release:** the script says so, and the release still ends as done.
6. **Kept as well as sent:** one line for each release in `scripts/ci-data/release-times.csv`, so that two releases can be compared.

What it can't have: Apple's and Google's approval times, which come hours or days later and are in `scripts/ci-data/store-review-times.csv`.

The same email goes out when the script stops on a failure, with STOPPED in its subject and the reason (approved with its mock-up, 2026-12-30).

## The sample: build 636

Read from GitHub on 2026-12-30. Times are to the second, from the commit to the script's "RELEASE DONE" line.

| Step | Took | Retried |
| --- | --- | --- |
| Commit, push and open the pull request | 2 min 33 s | |
| Pull request's checks | 20 min 8 s | No |
| Read SonarCloud, merge and tag | 2 min 50 s | |
| Release run: checks, both apps built, uploaded | 72 min 51 s | Twice: the iPhone build got no Mac |
| App Store listing | 15 min 31 s | No |
| Google Play listing | 17 min 41 s | No |
| Three promotions | 3 min 1 s | No |
| Between steps | 1 min 20 s | |
| Total | 2 h 15 min 55 s | |

The iPhone build waited about 15 minutes for a Mac on each of its first two attempts. The third attempt began 41 min 34 s after the run did, got a Mac after 5 min 8 s, and built in 26 min 8 s.

## A second sample: build 637

Read from GitHub on 2026-12-31. It is the better first email: it had both kinds of retry, a stop, and a release script that was started four times.

| Step | Took | Retried |
| --- | --- | --- |
| Commit, push and open the pull request | 1 min 13 s | |
| Pull request's checks | 17 min 53 s | No |
| Read SonarCloud, merge and tag | 2 min 9 s | |
| Release run: checks, both apps built, uploaded | 70 min 57 s | Twice: no Mac, then the Mac lost its connection |
| App Store listing | 3 min 53 s | No |
| Google Play listing | 4 min 22 s | No |
| Three promotions | 2 min 59 s | No |
| Between steps | 55 s | |
| Total | 1 h 44 min 21 s | |

What it adds to the design. Andrew agreed on 2026-12-31 to the two changes to the approved email, the pictures' line and the time spent waiting for a person (decision C of build 638's release plan):

- **The script was started four times.** Its watch ends after 30 minutes, which kills it without a word, and once it stopped by itself. So a STOPPED email goes out only when the script says STOP, and the report joins the starts of one release into one.
- **Time spent waiting for a person is a line of its own.** Between the second attempt and the third, 7 min 14 s passed before the job was started again by hand.
- **The listings say how many pictures were kept and sent** since ID-1350: "28 sent, 196 kept" in place of the mock-up's "225 pictures".
- **Job and step names come from the workflows,** and ID-1339 and ID-1338 change some. So this is built after them, and a name the report doesn't know is shown as it is, never left out.

## What Andrew asked next, 2026-12-30

- "Split out more detail in the email because "Release run" took 72 minutes which is a long time, I want to know at a summary level what was done during those 72 minutes."
- GitHub's own failure messages "are not very useful as they are too high level".
- "The key outcome I want is observability: to know what's happened."
- A mock email, ideally richly formatted HTML.

Two mock-ups were made, one of a release that finished and one of a release that stopped, and both are below under "Approved mock-ups". They use tables and inline styles only, since mail programs drop the rest.

Where the release run's 72 min 51 s went, one after the other:

| Part | Took |
| --- | --- |
| Attempt 1: checks, and the Android app | 26 min 3 s |
| Attempt 2: waiting for a Mac | 15 min 6 s |
| Attempt 3: waiting for a Mac | 5 min 8 s |
| Attempt 3: the iPhone app | 26 min 8 s |
| Starting the attempts | 26 s |

The report's rules:

- Dark, in the app's own colours (ARCHITECTURE.md 13.1), since Andrew uses a dark colour scheme wherever he can (2026-12-30). Each section is its own card, the summary stays at the top, and there is little space between lines, so that it fits a phone without lots of scrolling.
- How a mail program shows it is known only from a real email: some change an email's colours. The first one sent is looked at on Andrew's phone and PC.
- Steps that run one after the other add up to their total. Steps that run side by side are under a heading that says they overlap.
- A failure or a retry gives the message GitHub or the store gave, what it means where the cause is a known one, and what was done. An unknown cause is given as its error lines, never guessed.
- A stop says what reached each store and what to do next.

## What was built, 2026-12-31

- `scripts/release_report.py` gathers a release's runs from GitHub, writes the email, records the totals in `scripts/ci-data/release-times.csv`, and sends it. `.github/workflows/release_report.yml` runs it on GitHub, where the mail login is.
- `scripts/drive-release.sh` starts that workflow once, when the release is done or when it says STOP. The scripts on this PC note their times in `.claude/script-times.tsv`, which git ignores (`scripts/times-lib.sh`).
- **Build 637's report agrees with the table above to the second.** A copy of what GitHub kept of builds 636 and 637 is in `scripts/tests/data/`, and `scripts/tests/test_release_report.py` holds the report to both.
- **Not yet seen:** a real email. GitHub starts a workflow by hand only once it is on `main`, so build 637's is sent after build 638's merge.

## Upload and approval times from the stores

A separate piece of work, ID-1341, in [plan_store-approval-times.md](plan_store-approval-times.md). The email doesn't depend on it.

## Approved mock-ups

Approved by Andrew on 2026-12-30: "Email mock ups approved, store them in the plan file." They are the whole emails, word for word. To see one, save its block as an `.html` file and open it in a browser. What is built is compared with these.

### A release that finished, from build 636's real times

```html
<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><meta name="color-scheme" content="dark"><meta name="supported-color-schemes" content="dark"><style>:root{color-scheme:dark;}</style><title>Build 636 is released</title></head><body bgcolor="#12141A" style="margin:0;background:#12141A;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#12141A" style="background:#12141A;">
<tr><td align="center" style="padding:8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:640px;">
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-top:4px solid #00D4AA;border-radius:8px;padding:10px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:19px;line-height:24px;font-weight:700;color:#00D4AA;">Build 636 is released</div><div style="font-size:13px;line-height:17px;color:#8892A4;">v0.8.266, finished 30 December 2026 at 3:00 am</div><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="33%" valign="top" style="padding:8px 8px 0 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:18px;line-height:22px;font-weight:700;color:#E8EAF0;">2 h 16 min</div><div style="font-size:12px;line-height:15px;color:#8892A4;">commit to production</div></td><td width="33%" valign="top" style="padding:8px 8px 0 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:18px;line-height:22px;font-weight:700;color:#E8EAF0;">2</div><div style="font-size:12px;line-height:15px;color:#8892A4;">retries</div></td><td width="33%" valign="top" style="padding:8px 8px 0 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:18px;line-height:22px;font-weight:700;color:#E8EAF0;">41 min 34 s</div><div style="font-size:12px;line-height:15px;color:#8892A4;">before the attempt that worked</div></td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#E8EAF0;padding-bottom:3px;">Where it is now</div><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">Google Play</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Promoted to production at 2:59 am</td></tr>
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">App Store</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Sent to App Review at 3:00 am</td></tr>
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">TestFlight</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Available at 2:21 am, 5 min after upload</td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #EF9F27;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#EF9F27;padding-bottom:3px;">Retried twice: the iPhone build</div><div style="font-size:13px;line-height:18px;color:#E8EAF0;">GitHub had no free Mac: <span style="color:#8892A4;">"The job was not acquired by Runner of type hosted even after multiple attempts."</span> It was started again each time, and the third attempt passed. Nothing was wrong with the app.</div></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#E8EAF0;padding-bottom:3px;">Each step</div><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Commit, push, open pull request</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">2 min 33 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="4%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Pull request checks <span style="font-size:12px;color:#8892A4;">all passed</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">20 min 08 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="28%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">SonarCloud, merge and tag <span style="font-size:12px;color:#8892A4;">0 new issues</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">2 min 50 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="4%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;"><a href="https://github.com/ExponentiallyDigital/cfg-pia-wg/actions/runs/52538075778" style="color:#E8EAF0;text-decoration:underline;">Release run</a> <span style="font-size:12px;color:#8892A4;">3 attempts</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">1 h 12 min 51 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="100%" bgcolor="#EF9F27" style="background:#EF9F27;font-size:0;line-height:3px;height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;"><a href="https://github.com/ExponentiallyDigital/cfg-pia-wg/actions/runs/52551592006" style="color:#E8EAF0;text-decoration:underline;">App Store listing</a> <span style="font-size:12px;color:#8892A4;">225 pictures</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">15 min 31 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="21%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;"><a href="https://github.com/ExponentiallyDigital/cfg-pia-wg/actions/runs/52554604862" style="color:#E8EAF0;text-decoration:underline;">Google Play listing</a> <span style="font-size:12px;color:#8892A4;">15 languages</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">17 min 41 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="24%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;"><a href="https://github.com/ExponentiallyDigital/cfg-pia-wg/actions/runs/52558328678" style="color:#E8EAF0;text-decoration:underline;">Promotions</a> <span style="font-size:12px;color:#8892A4;">to production</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">3 min 01 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="4%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Between steps</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">1 min 20 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="2%" bgcolor="#4A5268" style="background:#4A5268;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#E8EAF0;padding-bottom:3px;">Inside the release run<span style="font-size:12px;font-weight:400;color:#8892A4;">&nbsp; 1 h 12 min 51 s, by attempt</span></div><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">1: checks and Android app <span style="font-size:12px;color:#8892A4;">no Mac for iPhone</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">26 min 03 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="100%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">2: waited for a Mac <span style="font-size:12px;color:#8892A4;">none came</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">15 min 06 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="58%" bgcolor="#EF9F27" style="background:#EF9F27;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">3: waited for a Mac <span style="font-size:12px;color:#8892A4;">got one</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">5 min 08 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="20%" bgcolor="#EF9F27" style="background:#EF9F27;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">3: iPhone app <span style="font-size:12px;color:#8892A4;">built and uploaded</span></td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">26 min 08 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="100%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Starting the attempts</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">26 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="2%" bgcolor="#4A5268" style="background:#4A5268;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#E8EAF0;padding-bottom:3px;">Attempt 1: checks and Android<span style="font-size:12px;font-weight:400;color:#8892A4;">&nbsp; side by side, so they overlap</span></div><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Full tests</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">19 min 10 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="100%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Code scan, Java and Kotlin</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">8 min 59 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="47%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Build and sign Android app</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">7 min 36 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="40%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Android waited for the checks</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">16 min 24 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="86%" bgcolor="#4A5268" style="background:#4A5268;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Upload to Google Play</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">47 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="4%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#E8EAF0;padding-bottom:3px;">Attempt 3: iPhone app<span style="font-size:12px;font-weight:400;color:#8892A4;">&nbsp; one after the other</span></div><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Set up the Mac</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">4 min 21 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="59%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Build the app</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">7 min 20 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="100%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Sign it for the App Store</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">2 min 39 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="36%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Apple's check of the app</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">1 min 27 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="20%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Upload to TestFlight</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">3 min 37 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="49%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">TestFlight notes and testers</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">6 min 09 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="84%" bgcolor="#00D4AA" style="background:#00D4AA;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr>
<tr><td style="padding:4px 0 2px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Everything else</td><td align="right" valign="top" style="padding:4px 0 2px 10px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;white-space:nowrap;">35 s</td></tr>
<tr><td colspan="2"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="8%" bgcolor="#4A5268" style="background:#4A5268;font-size:0;line-height:3px;height:3px;">&nbsp;</td><td style="font-size:0;line-height:3px;">&nbsp;</td></tr></table></td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#E8EAF0;padding-bottom:3px;">Scripts on the PC</div><div style="font-size:13px;line-height:18px;color:#E8EAF0;">Full tests, iPhone tests, pre-release check, release script: not timed for build 636</div></td></tr></table></td></tr>
<tr><td style="padding:0 12px 4px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:12px;color:#8892A4;">Melbourne time. Tap an underlined step to open it on GitHub.</td></tr></table></td></tr></table></body></html>
```

### A release that stopped, an example that did not happen

```html
<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><meta name="color-scheme" content="dark"><meta name="supported-color-schemes" content="dark"><style>:root{color-scheme:dark;}</style><title>Build 636 STOPPED</title></head><body bgcolor="#12141A" style="margin:0;background:#12141A;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#12141A" style="background:#12141A;">
<tr><td align="center" style="padding:8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:640px;">
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-top:4px solid #FF5C5C;border-radius:8px;padding:10px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:19px;line-height:24px;font-weight:700;color:#FF5C5C;">Build 636 STOPPED</div><div style="font-size:13px;line-height:17px;color:#8892A4;">EXAMPLE, this did not happen: v0.8.266, stopped at 2:07 am</div><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td width="33%" valign="top" style="padding:8px 8px 0 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:18px;line-height:22px;font-weight:700;color:#E8EAF0;">1 h 22 min</div><div style="font-size:12px;line-height:15px;color:#8892A4;">commit to the stop</div></td><td width="33%" valign="top" style="padding:8px 8px 0 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:18px;line-height:22px;font-weight:700;color:#E8EAF0;">2</div><div style="font-size:12px;line-height:15px;color:#8892A4;">retries</div></td><td width="33%" valign="top" style="padding:8px 8px 0 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:18px;line-height:22px;font-weight:700;color:#E8EAF0;">Release run</div><div style="font-size:12px;line-height:15px;color:#8892A4;">where it stopped</div></td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #FF5C5C;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#FF5C5C;padding-bottom:3px;">Why it stopped</div><div style="font-size:13px;line-height:18px;color:#E8EAF0;">The iPhone build got no Mac on three attempts: <span style="color:#8892A4;">"The job was not acquired by Runner of type hosted even after multiple attempts."</span> This is GitHub being short of Macs, not a fault in the app.</div></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#E8EAF0;padding-bottom:3px;">What to do next</div><div style="font-size:13px;line-height:18px;color:#E8EAF0;">Ask Claude to start the release script again. It carries on from the iPhone build, and nothing has to be undone.</div></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#E8EAF0;padding-bottom:3px;">What reached the stores</div><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">Google Play</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Uploaded to internal testing, not promoted</td></tr>
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">App Store</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Nothing sent. The build on sale is unchanged.</td></tr>
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">TestFlight</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Nothing sent</td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 0 8px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td bgcolor="#1E2128" style="background:#1E2128;border:1px solid #2E3240;border-radius:8px;padding:9px 12px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;"><div style="font-size:14px;line-height:18px;font-weight:700;color:#E8EAF0;padding-bottom:3px;">What was done</div><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">Pull request checks</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Passed, 20 min 08 s</td></tr>
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;"><a href="https://github.com/ExponentiallyDigital/cfg-pia-wg/actions/runs/52538075778" style="color:#E8EAF0;text-decoration:underline;">Release checks</a></td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Passed, 23 min 12 s</td></tr>
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">Android app</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Built and uploaded</td></tr>
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">iPhone app</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;"><strong style="color:#FF5C5C;">Not built</strong>, 3 attempts</td></tr>
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">Store listings</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Not started</td></tr>
<tr><td valign="top" style="padding:2px 12px 2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#8892A4;white-space:nowrap;">Promotions</td><td width="100%" valign="top" style="padding:2px 0;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:13px;line-height:17px;color:#E8EAF0;">Not started</td></tr></table></td></tr></table></td></tr>
<tr><td style="padding:0 12px 4px;font-family:'Segoe UI',Roboto,Helvetica,Arial,sans-serif;font-size:12px;color:#8892A4;">Melbourne time. Tap an underlined step to open it on GitHub.</td></tr></table></td></tr></table></body></html>
```

## The checks

- Tests run the report against recorded answers from GitHub for builds 636 and 637, their failed attempts included, and compare it with the two tables above.
- A test that the steps and the time between them add up to the total.
- A test that a release still ends as done when the report or the email fails.
- One email is seen to arrive, for build 637, before the item closes. It is made from what GitHub kept, so it needs no new release.
