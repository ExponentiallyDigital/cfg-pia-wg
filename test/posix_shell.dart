// test/posix_shell.dart - where the script tests run their shell (ID-355).
//
// The script tests run the real router scripts against fake router commands, and almost all of
// their time is the shell starting processes. Git Bash does that slowly; WSL's Linux does it about
// ten times faster. Measured 2026-10-13, the whole suite, one run after another on one machine:
// 218 s with Git Bash, 34 s through WSL. Making the fake commands shell functions was tried first
// and was slower (CHANGELOG ID-355).
//
// So on Windows, when WSL has a working Linux, the shell runs there. The test folders stay where
// they are, on C:, which WSL sees under /mnt/c, so the tests read and write them as before; only
// paths handed to the shell are translated. Anywhere else - Linux CI, a Mac, Windows without WSL -
// nothing changes. CFG_TEST_SHELL=gitbash forces Git Bash on Windows, to compare the two or to rule
// WSL out when a test behaves differently.
//
// Under WSL the shell is the distribution's `sh` (dash on Ubuntu), the same as on Linux CI, and
// closer to the router's BusyBox ash than Git Bash's bash is.
//
// The project's own scripts, Claude Code's hooks among them, are run by [runScript] (ID-1287). They need git and jq too,
// and from PowerShell a script in Git Bash finds Windows' `sort` before the Unix one, so Git Bash gets its own tools first.
// `script_shell_test.dart` fails on a test that starts a shell any other way.
import 'dart:convert';
import 'dart:io';

/// Whether the script tests' shell runs in WSL. Decided once per test file, on first use.
final bool usesWsl = _detectWsl();

bool _detectWsl() {
  if (!Platform.isWindows || Platform.environment['CFG_TEST_SHELL'] == 'gitbash') return false;
  try {
    // A WSL that starts but lacks a tool the scripts need is no use: Git Bash then.
    final r = Process.runSync('wsl.exe', [
      '-e',
      'sh',
      '-c',
      'for t in awk sed grep sort tr od base64 sleep; do command -v "\$t" >/dev/null || exit 1; done; echo ok',
    ]);
    return r.exitCode == 0 && '${r.stdout}'.trim() == 'ok';
  } catch (_) {
    return false; // No wsl.exe at all.
  }
}

final RegExp _windowsPath = RegExp(r'^([A-Za-z]):[\\/](.*)$');

/// [path], a path on this machine, as the shell sees it: `/mnt/c/...` under WSL, otherwise with
/// forward slashes, which Git Bash and every Unix shell accept.
String shPath(String path) {
  final m = _windowsPath.firstMatch(path);
  if (usesWsl && m != null) return '/mnt/${m.group(1)!.toLowerCase()}/${m.group(2)!.replaceAll('\\', '/')}';
  return path.replaceAll('\\', '/');
}

/// Runs `shell args...`, as Process.run would, but in WSL when [usesWsl].
Future<ProcessResult> runSh(String shell, List<String> args, {Map<String, String>? environment}) {
  final (exe, a, env) = _translate(shell, args, environment, usesWsl);
  return Process.run(exe, a, environment: env);
}

/// Starts `shell args...`, as Process.start would, but in WSL when [usesWsl].
Future<Process> startSh(String shell, List<String> args, {Map<String, String>? environment}) {
  final (exe, a, env) = _translate(shell, args, environment, usesWsl);
  return Process.start(exe, a, environment: env);
}

/// Unchanged unless [wsl]. Then: `wsl.exe -e sh ...`, every Windows path among the arguments
/// and variables translated, and the variables handed across with WSLENV, which passes only the
/// ones it names. PATH can't cross that way - WSL builds its own - so the first entry of the PATH
/// given, the fake commands' folder in every harness, goes across as STUBBIN and is put back at the
/// front of the shell's PATH, where each harness's own command line expects to find it.
(String, List<String>, Map<String, String>?) _translate(String shell, List<String> args, Map<String, String>? environment, bool wsl) {
  if (!wsl) return (shell, args, environment);
  final env = <String, String>{};
  for (final e in (environment ?? const <String, String>{}).entries) {
    if (e.key == 'PATH') {
      env['STUBBIN'] = shPath(e.value.split(';').first);
    } else {
      env[e.key] = _windowsPath.hasMatch(e.value) ? shPath(e.value) : e.value;
    }
  }
  final inherited = Platform.environment['WSLENV'] ?? '';
  env['WSLENV'] = [if (inherited.isNotEmpty) inherited, for (final k in env.keys) '$k/u'].join(':');
  final translated = [
    for (var i = 0; i < args.length; i++)
      if (i == 1 && args[0] == '-c' && env.containsKey('STUBBIN'))
        'PATH="\$STUBBIN:\$PATH"; export PATH; ${args[i]}'
      else if (_windowsPath.hasMatch(args[i]))
        shPath(args[i])
      else
        args[i],
  ];
  return ('wsl.exe', ['-e', 'sh', ...translated], env);
}

/// Whether the project's own scripts run in WSL: it has a working Linux, with what those scripts call as well.
final bool scriptsUseWsl = usesWsl && _allPresent('wsl.exe', ['-e', 'sh'], const ['git', 'jq', 'python3', 'stat', 'md5sum', 'mktemp', 'ps']);

bool _allPresent(String exe, List<String> before, List<String> tools) {
  try {
    final find = 'for t in ${tools.join(' ')}; do command -v "\$t" >/dev/null || exit 1; done';
    return Process.runSync(exe, [...before, '-c', find]).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// Git Bash's own tools ahead of Windows', whose `sort` and `find` are other programs with the same names.
const String _unixToolsFirst = r'PATH="/usr/bin:/bin:$PATH"; export PATH; exec sh "$@"';

/// The program, its arguments and variables for `sh args...` in [folder], and the folder to start it in. In WSL the shell
/// goes to the folder itself: started in it, `wsl.exe` kept hold of it for a moment after the script ended, and a test that
/// then deleted it failed now and then (seen 2026-12-28).
(String, List<String>, Map<String, String>?, String?) _scriptCall(List<String> args, String? folder, Map<String, String>? environment) {
  if (scriptsUseWsl) {
    final there = folder == null ? args : ['-c', r'cd "$1" && shift && exec sh "$@"', 'sh', folder, ...args];
    final (exe, a, env) = _translate('sh', there, environment, true);
    return (exe, a, env, null);
  }
  return ('sh', Platform.isWindows ? ['-c', _unixToolsFirst, 'sh', ...args] : args, environment, folder);
}

/// [path] as a script run by [runScript] sees it. A whole argument is translated anyway; this is for a path inside one,
/// or inside a file the script reads.
String scriptPath(String path) => scriptsUseWsl ? shPath(path) : path.replaceAll('\\', '/');

/// Whether [runScript] has [tools], for a test's `skip`.
bool scriptToolsPresent(List<String> tools) => scriptsUseWsl || _allPresent('sh', const [], tools);

/// Runs `sh args...` for a test of one of the project's own scripts: in WSL where there is one, as [runSh] does.
ProcessResult runScript(List<String> args, {String? workingDirectory, Map<String, String>? environment}) {
  final (exe, a, env, folder) = _scriptCall(args, workingDirectory, environment);
  return Process.runSync(exe, a, workingDirectory: folder, environment: env, stdoutEncoding: utf8, stderrEncoding: utf8);
}

/// [runScript] in Git Bash on Windows whatever WSL has, for the few tests of what only Git Bash does: Claude Code runs the
/// hooks there. [path] is what goes on the PATH first; Git Bash's own tools, unless a test wants Windows' instead.
ProcessResult runInGitBash(List<String> args, {String? workingDirectory, String path = '/usr/bin:/bin'}) =>
    Process.runSync('sh', ['-c', 'PATH="$path:\$PATH"; export PATH; exec /usr/bin/sh "\$@"', 'sh', ...args],
        workingDirectory: workingDirectory, stdoutEncoding: utf8, stderrEncoding: utf8);

/// [runScript] for a test that does something while the script runs.
Future<ProcessResult> runScriptAsync(List<String> args, {String? workingDirectory, Map<String, String>? environment}) {
  final (exe, a, env, folder) = _scriptCall(args, workingDirectory, environment);
  return Process.run(exe, a, workingDirectory: folder, environment: env, stdoutEncoding: utf8, stderrEncoding: utf8);
}
