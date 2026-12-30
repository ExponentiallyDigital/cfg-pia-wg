// test/unit/release_plan_test.dart - BACKLOG.md's Current Release opens with a release plan that keeps its form (ID-1356).
//
// Andrew, 2026-12-31: the plan holds what we intend to do, so that nothing is forgotten, and each step has one status word.
// CHANGE-PROCESS.md section 1 has the rule. This can't tell whether a status is true, only that it can't be: a step that is
// done after one that is still to do. scripts/check-records-current.sh shows the steps when something has just happened.
// It opens with the decisions that building waits for, and moves to its release's block in CHANGELOG.md at the end (ID-1357).
// With them are the needs, always the same nine: what has to be on, and what Claude may touch (ID-1358).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const List<String> kStatuses = ['To do', 'WIP', 'Waiting', 'Done', 'Dropped'];

/// The steps that every release has, in their order. Others may stand between them.
const List<String> kStandard = ['decide', 'build', 'test', 'review', 'commit', 'release', 'check'];

/// What every release says it needs, or that it doesn't, in this order.
const List<String> kNeeds = ['PC', 'MacBook', 'test devices', 'router', 'tunnels', 'GitHub', 'stores', 'Andrew', 'Claude allowance'];

final RegExp _step = RegExp(r'^(\d+)\. (.*)$');
final RegExp _named = RegExp(r'^(Claude|Andrew): (\w+)');
final RegExp _decision = RegExp(r'^   - (?:[A-Z]\.|Need, ([^:]+):) .* Answer: (.+)$');
final RegExp _finished = RegExp(r'^Finished \d{4}-\d{2}-\d{2}: .');
final RegExp _block = RegExp(r'^\d{4}-\d{2}-\d{2} v\d+\.\d+\.\d+ build (\d+) - ');

/// The lines of [backlog]'s Current Release, without its heading.
List<String> currentRelease(String backlog) =>
    backlog.replaceAll('\r', '').split('\n').skipWhile((l) => !l.startsWith('## 1. Current Release')).skip(1).takeWhile((l) => !l.startsWith('#')).toList();

/// Each release block of [changelog] that has a release plan, by its build, with its lines.
Map<String, List<String>> plansMoved(String changelog) {
  final blocks = <String, List<String>>{};
  String? build;
  var fenced = false;
  for (final l in changelog.replaceAll('\r', '').split('\n')) {
    build = _block.firstMatch(l)?.group(1) ?? build;
    if (l.startsWith('```')) fenced = !fenced;
    if (build != null && !fenced && !l.startsWith('```') && !_block.hasMatch(l)) blocks.putIfAbsent(build, () => []).add(l);
  }
  return blocks..removeWhere((_, lines) => !lines.any((l) => l.startsWith('Release plan ')));
}

/// What is wrong with the release plan that opens [section]. With [build] it is in that build's block in CHANGELOG.md.
List<String> problems(List<String> section, {String? build}) {
  final items = section.indexWhere((l) => l.startsWith('- ID-'));
  final plan = (items < 0 ? section : section.sublist(0, items)).where((l) => l.trim().isNotEmpty).toList();
  if (plan.isEmpty) return [if (items >= 0) 'there are items and no release plan'];
  final steps = [for (final (i, l) in plan.indexed) if (_step.hasMatch(l)) i];
  final found = <String>[if (!RegExp(r'^Release plan for build \d+\. ').hasMatch(plan.first)) 'it does not open with its build and what it is for'];
  if (build != null) {
    if (!plan.first.startsWith('Release plan for build $build. ')) found.add('it is in the block of build $build');
    if (!_finished.hasMatch(plan.last)) found.add('it has no Finished line');
    plan.removeLast();
  }
  final verbs = <String>[];
  String? open;
  var undecided = false;
  for (final (n, i) in steps.indexed) {
    final text = _step.firstMatch(plan[i])!;
    final under = plan.sublist(i + 1, n + 1 < steps.length ? steps[n + 1] : plan.length);
    final name = 'step ${n + 1}';
    if (text.group(1) != '${n + 1}') found.add('$name is numbered ${text.group(1)}');
    final named = _named.firstMatch(text.group(2)!);
    if (named == null) found.add('$name does not start with whose turn it is');
    verbs.add(named?.group(2) ?? '');
    final asked = [if (verbs.last == 'decide') for (final l in under) ?_decision.firstMatch(l)];
    final answers = [for (final m in asked) m.group(2)!];
    final needs = [for (final m in asked) ?m.group(1)];
    if (verbs.last == 'decide' && needs.join(', ') != kNeeds.join(', ')) found.add('$name does not have the needs ${kNeeds.join(', ')}, in that order');
    final rest = under.length == answers.length + 1 ? under.last : '';
    final status = rest.startsWith('   - ') ? rest.substring(5) : '';
    if (!kStatuses.contains(status)) {
      found.add('$name needs one status under it: ${kStatuses.join(', ')}');
    } else if (status == 'Done' && open != null) {
      found.add('$name is Done, and $open is not');
    } else if (status != 'Done' && status != 'Dropped') {
      open ??= name;
    }
    if (verbs.last == 'decide') undecided = answers.contains('open') || (status != 'Done' && status != 'Dropped');
    if (verbs.last == 'decide' && status == 'Done' && answers.contains('open')) found.add('$name is Done, and an answer is open');
    if (verbs.last == 'build' && undecided && status != 'To do' && status != 'Dropped') found.add('it is being built, and a decision or a need is open');
  }
  if (build == null && open == null) found.add('it is finished, so it moves to CHANGELOG.md');
  if (build != null && open != null) found.add('it was moved to CHANGELOG.md, and $open is not finished');
  if (verbs.where(kStandard.contains).join(' ') != kStandard.join(' ')) found.add('its steps are not ${kStandard.join(', ')}, in that order');
  return found;
}

void main() {
  test('the release plan in BACKLOG.md keeps its form', () {
    final section = currentRelease(File('BACKLOG.md').readAsStringSync());
    expect(section, isNotEmpty, reason: 'the section was not found');
    expect(problems(section), isEmpty, reason: 'CHANGE-PROCESS.md section 1');
  });

  test('each release plan in CHANGELOG.md is finished and in its own block', () {
    plansMoved(File('CHANGELOG.md').readAsStringSync()).forEach((build, lines) => expect(problems(lines, build: build), isEmpty, reason: 'build $build'));
  });

  group('the check itself', () {
    List<String> plan(List<String> statuses, {String first = 'Release plan for build 5. It mends a picture.', String answer = 'yes', String need = 'agreed'}) => [
          first,
          '',
          for (final (i, s) in statuses.indexed) ...[
            '${i + 1}. ${i == 0 || i == 3 ? 'Andrew' : 'Claude'}: ${kStandard[i]} it.',
            if (i == 0) ...['   - A. Is it so? Recommended: yes. Answer: $answer', for (final n in kNeeds) '   - Need, $n: not needed. Answer: $need'],
            '   - $s',
          ],
          '',
          '- ID-1 BLD: one',
        ];

    test('a plan part-way through is right, and so is a section with nothing in it', () {
      expect(problems(plan(['Done', 'Done', 'Dropped', 'Waiting', 'To do', 'To do', 'To do'])), isEmpty);
      expect(problems(plan(['Waiting', 'To do', 'To do', 'To do', 'To do', 'To do', 'To do'], answer: 'open')), isEmpty);
      expect(problems(['', '']), isEmpty);
    });

    test('each fault is found', () {
      expect(problems(['', '- ID-1 BLD: one']), ['there are items and no release plan']);
      const later = ['To do', 'To do', 'To do', 'To do'];
      expect(problems(plan(['Done', 'To do', 'Done', ...later])), ['step 3 is Done, and step 2 is not']);
      expect(problems(plan(['Done', 'Nearly', 'To do', ...later])).single, startsWith('step 2 needs one status'));
      expect(problems(plan(['Done', 'WIP', ...later])).single, contains('its steps are not decide, build, test'));
      expect(problems(plan(['Done', 'WIP', 'To do', ...later], first: 'The plan.')).single, contains('does not open with its build'));
      final whole = plan(['Done', 'WIP', 'To do', ...later]);
      final build = whole.indexWhere((l) => l.startsWith('2. '));
      expect(problems([...whole]..[build] = '2. Someone: build it.').first, 'step 2 does not start with whose turn it is');
      expect(problems([...whole]..insert(build + 2, '   - To do')).single, startsWith('step 2 needs one status'));
      expect(problems(plan(['Waiting', 'WIP', 'To do', ...later], answer: 'open')).single, 'it is being built, and a decision or a need is open');
      expect(problems(plan(['Waiting', 'WIP', 'To do', ...later], need: 'open')).single, 'it is being built, and a decision or a need is open');
      expect(problems(plan(['Done', 'To do', 'To do', ...later], need: 'open')).single, 'step 1 is Done, and an answer is open');
      expect(problems([...whole]..removeWhere((l) => l.contains('Need, router'))).single, startsWith('step 1 does not have the needs PC, MacBook'));
      expect(problems(plan(['Done', 'To do', 'To do', ...later], answer: 'open')).single, 'step 1 is Done, and an answer is open');
      expect(problems(plan(List.filled(7, 'Done'))).single, 'it is finished, so it moves to CHANGELOG.md');
    });

    test('a plan in CHANGELOG.md has to be finished, say so, and be in the block of its build', () {
      String changelog(String build, List<String> statuses, String end) => '2027-01-02 v0.0.$build build $build - a title\n\n```play\n• x\n```\n\n'
          '${plan(statuses).takeWhile((l) => !l.startsWith('- ID-')).join('\n')}$end\n- ID-1 BLD: one\n\n2027-01-01 v0.0.4 build 4 - older\n\n- ID-2 BLD: two\n';
      List<String> found(String text) => [for (final MapEntry(:key, :value) in plansMoved(text).entries) ...problems(value, build: key)];
      final done = List.filled(7, 'Done');
      const end = '\nFinished 2027-01-02: as planned.\n';
      expect(plansMoved(changelog('5', done, end)).keys, ['5']);
      expect(found(changelog('5', done, end)), isEmpty);
      expect(found(changelog('6', done, end)), ['it is in the block of build 6']);
      expect(found(changelog('5', [...done]..last = 'WIP', end)), ['it was moved to CHANGELOG.md, and step 7 is not finished']);
      expect(found(changelog('5', done, '\n')), contains('it has no Finished line'));
    });
  });
}
