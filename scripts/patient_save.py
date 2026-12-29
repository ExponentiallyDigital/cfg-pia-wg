"""Saves over a file that another program is reading: on Windows such a save is refused, so it is tried again (ID-1331).

While `git diff` reads a changed file, Windows refuses to let anything save over it, with error 22 or 13. It lasts a tenth
of a second. On 2026-12-29 it stopped scripts/redraw-pictures.py twice and scripts/work_item.py once. The Dart twin is
tool/patient_save.dart, and PowerShell's is scripts/patient-save.ps1.

    with opened(path, 'w', encoding='utf-8') as f: ...
    patiently(lambda: image.save(path))

test/unit/patient_save_test.dart fails when a script saves over one of the project's files without it.
"""
import errno
import time

WAIT_SECONDS = 5
PAUSE_SECONDS = 0.05
REFUSED = (errno.EINVAL, errno.EACCES)


def patiently(save, wait=WAIT_SECONDS):
    """What [save] returns, trying again while the file is refused. After [wait] seconds the refusal is raised as it came."""
    until = time.monotonic() + wait
    while True:
        try:
            return save()
        except OSError as e:
            if e.errno not in REFUSED or time.monotonic() >= until:
                raise
        time.sleep(PAUSE_SECONDS)


def opened(path, mode, **how):
    """open(), tried again. The refusal comes as the file is opened, before anything in it is lost."""
    return patiently(lambda: open(path, mode, **how))
