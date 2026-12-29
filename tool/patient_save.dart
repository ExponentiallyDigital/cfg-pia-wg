// tool/patient_save.dart - saves over a file that another program is reading (ID-1331).
//
// While `git diff` reads a changed file, Windows refuses to let anything save over it, for a tenth of a second or so. On
// 2026-12-29 that stopped scripts/redraw-pictures.py twice. So a refused save is tried again. scripts/patient_save.py is the
// Python twin, and test/unit/patient_save_test.dart fails when a tool saves over one of the project's files without this.
import 'dart:io';

/// Windows' own numbers for a file in use: access denied, a sharing violation, and one that is being read as `git diff` does.
const Set<int> kFileInUse = {5, 32, 1224};

/// Runs [save], and again every 0.05 seconds while the file is in use. After [wait] the refusal is thrown as it came.
void patiently(void Function() save, {Duration wait = const Duration(seconds: 5)}) {
  final since = Stopwatch()..start();
  while (true) {
    try {
      return save();
    } on FileSystemException catch (e) {
      if (!kFileInUse.contains(e.osError?.errorCode) || since.elapsed >= wait) rethrow;
    }
    sleep(const Duration(milliseconds: 50));
  }
}

/// Writes [text] to [file], as `writeAsStringSync` does, [patiently].
void savePatiently(File file, String text) => patiently(() => file.writeAsStringSync(text));
