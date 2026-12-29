"""Tests for patient_save.py: a save that is refused while git reads the file is tried again (ID-1331)."""
import errno
import mmap
import os
import tempfile
import threading
import unittest

import patient_save as p


class Refused:
    """A save that is refused [times] times, then works."""

    def __init__(self, times, number=errno.EINVAL):
        self.left, self.number, self.calls = times, number, 0

    def __call__(self):
        self.calls += 1
        if self.left:
            self.left -= 1
            raise OSError(self.number, 'refused')
        return 'saved'


class PatientSave(unittest.TestCase):
    def test_a_refused_save_is_tried_again_and_its_answer_comes_back(self):
        for number in (errno.EINVAL, errno.EACCES):
            save = Refused(3, number)
            self.assertEqual(p.patiently(save), 'saved')
            self.assertEqual(save.calls, 4)

    def test_it_gives_up_after_its_time_with_the_refusal_itself(self):
        with self.assertRaisesRegex(OSError, 'refused'):
            p.patiently(Refused(1000), wait=0.2)

    def test_another_fault_is_raised_at_once(self):
        save = Refused(1, errno.ENOENT)
        with self.assertRaises(OSError):
            p.patiently(save)
        self.assertEqual(save.calls, 1)

    @unittest.skipUnless(os.name == 'nt', 'only Windows refuses it')
    def test_a_file_held_as_git_diff_holds_it_is_saved_once_it_is_let_go(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, 'list.json')
            with open(path, 'w', encoding='utf-8') as f:
                f.write('old')
            reading = open(path, 'rb')
            held = mmap.mmap(reading.fileno(), 0, access=mmap.ACCESS_READ)
            reading.close()
            with self.assertRaises(OSError) as refused:
                open(path, 'w', encoding='utf-8')
            self.assertEqual(refused.exception.errno, errno.EINVAL, 'the error seen on 2026-12-29')
            let_go = threading.Timer(0.3, held.close)
            let_go.start()
            with p.opened(path, 'w', encoding='utf-8') as f:
                f.write('new')
            let_go.join()
            with open(path, encoding='utf-8') as f:
                self.assertEqual(f.read(), 'new')


if __name__ == '__main__':
    unittest.main()
