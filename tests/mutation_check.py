#!/usr/bin/env python3
"""mutation_check.py — break one thing at a time and see whether the tests notice.

Usage: python3 tests/mutation_check.py <list file> <test file>...
       KAIZEN_TEST_JOBS=2 python3 tests/mutation_check.py ...   (default: the CPUs, at most 4)

A tool for the developer: run_all.sh and CI do not run it. All tests passing
says nothing about a rule that no test checks; this names such a rule.

<list file>   A Python list of tuples (literals only, nothing in it is executed).
              Keep it outside the repository: it is written for one change.

                [
                  ("the limit is gone", "framework/bin/x.sh", 'head -n 5', 'cat'),
                  ("a forbidden step is added", "docs/A.md", "## Next\\n", "## Next\\nPush it.\\n"),
                  ("a file nobody names is added", "docs/B.md", "", "# B\\n"),
                ]

              name, path from the repository root, old text, new text. The old
              text must be in the file exactly once. An empty old text adds a new
              file: nothing may be at that path yet.
<test file>   The tests to run against each mutation, e.g. tests/test_x.sh.

Each mutation gets its own copy of the working tree (tracked files and new ones
that are not ignored, as they are now), so the repository is never written to.
One more copy, the control, is not broken at all.

Output: one line per mutation, in the order of the list.
  detected     the same number of tests ran as in the control, and some failed.
               Look at the names: they should be the tests of the broken thing.
  MISSED       every test passed
  NOT JUDGED   the number of tests differs from the control, there is no Results
               line, the exit code does not fit it, or the time ran out: the
               mutation broke the run, which is not what a test noticed

Exit codes:
  0 = every mutation was detected
  1 = some were missed or not judged
  2 = nothing can be said: the control failed, or the list or a path is wrong
      (checked before anything runs)
"""

import ast
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TIMEOUT = 300  # seconds for one test file: a mutation can make a loop endless
RESULTS = re.compile(r'^=== Results: (\d+) passed, (\d+) failed ===$', re.M)


def die(message):
    print('error: ' + message, file=sys.stderr)
    sys.exit(2)


def read_list(path):
    try:
        items = ast.literal_eval(Path(path).read_text(encoding='utf-8').strip())
    except (OSError, UnicodeDecodeError) as e:
        die('cannot read the list: %s' % e)
    except (ValueError, SyntaxError) as e:
        die('the list is not a Python list of literals: %s' % e)
    if not isinstance(items, list) or not items:
        die('the list is empty, or not a list')
    for item in items:
        if not (isinstance(item, tuple) and len(item) == 4 and all(isinstance(x, str) for x in item)):
            die('not a tuple of four strings (name, path, old, new): %r' % (item,))
    return items


def snapshot(dest):
    """Copy the working tree, so that an edit made during the run changes nothing."""
    r = subprocess.run(['git', '-C', str(ROOT), 'ls-files', '-z', '-co', '--exclude-standard'],
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode != 0:
        die('git ls-files failed: ' + os.fsdecode(r.stderr).strip())
    for name in filter(None, os.fsdecode(r.stdout).split('\0')):
        source, target = ROOT / name, dest / name
        if source.is_dir() and not source.is_symlink() or not os.path.lexists(str(source)):
            continue  # another repository inside this one; a file deleted but not committed
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(str(source), str(target), follow_symlinks=False)


def inside(base, name):
    """The file <name> of a copy, or None. A link could lead back to the real file."""
    path = (base / name).resolve()
    return path if path.is_file() and base.resolve() in path.parents else None


def mutated(base, item):
    name, path, old, new = item
    if not old:  # a new file; its folder, too, must not lead out of the copy
        target = base / path
        if not new or os.path.lexists(str(target)):
            die('%s: an empty old text adds a file, and %s' % (
                name, 'there is already something at ' + path if new else 'the new text is empty'))
        if base.resolve() not in target.resolve().parents:
            die('%s: outside the repository: %s' % (name, path))
        return target, new
    target = inside(base, path)
    if target is None:
        die('%s: no such file in the copy: %s' % (name, path))
    text = target.read_bytes().decode('utf-8')
    count = text.count(old)
    if count != 1:
        die('%s: the old text is %d times in %s, not once: %r' % (name, count, path, old))
    if old == new:
        die('%s: the old and the new text are the same' % name)
    return target, text.replace(old, new)


def run_test(copy, test):
    """(passed, failed, names of the failed tests), or a string: why there is no count."""
    env = {k: v for k, v in os.environ.items() if not k.startswith('KAIZEN_')}
    with tempfile.TemporaryFile() as out:
        p = subprocess.Popen(['bash', str(copy / test)], cwd=str(copy), env=env, stdin=subprocess.DEVNULL,
                             stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            code = p.wait(timeout=TIMEOUT)
        except subprocess.TimeoutExpired:
            os.killpg(p.pid, signal.SIGKILL)
            p.wait()
            return 'no end after %d seconds' % TIMEOUT
        out.seek(0)
        text = out.read().decode('utf-8', 'replace')
    found = RESULTS.findall(text)
    if len(found) != 1:
        return '%d Results lines, exit code %d' % (len(found), code)
    passed, failed = map(int, found[0])
    if (code != 0) != (failed > 0):
        return 'exit code %d with %d failed' % (code, failed)
    names = re.findall(r'^  - (.*)$', text.partition('\nFailed tests:')[2], re.M)
    return passed, failed, names


def main(argv):
    if len(argv) == 1 and argv[0] in ('-h', '--help'):
        print(__doc__.strip())
        return 0
    if len(argv) < 2:
        die('usage: python3 tests/mutation_check.py <list file> <test file>...')
    jobs = os.environ.get('KAIZEN_TEST_JOBS') or str(min(4, os.cpu_count() or 1))
    if not re.match(r'[1-9][0-9]*$', jobs):
        die('KAIZEN_TEST_JOBS must be a positive number: ' + jobs)
    items, tests = read_list(argv[0]), argv[1:]

    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp) / 'base'
        base.mkdir()
        snapshot(base)
        for test in tests:
            if inside(base, test) is None:
                die('no such test file (give it from the repository root): ' + test)
        for item in items:
            mutated(base, item)

        def run(n):
            copy = Path(tmp) / str(n)
            shutil.copytree(str(base), str(copy), symlinks=True)
            try:
                if n > 0:
                    target, text = mutated(copy, items[n - 1])
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(text.encode('utf-8'))
                return [run_test(copy, test) for test in tests]
            finally:
                shutil.rmtree(str(copy), ignore_errors=True)

        with ThreadPoolExecutor(int(jobs)) as pool:
            futures = [pool.submit(run, n) for n in range(len(items) + 1)]
            try:
                control = futures[0].result()
                for test, r in zip(tests, control):
                    if isinstance(r, str) or r[1] > 0 or r[0] == 0:
                        die('the control (nothing broken) does not pass %s: %s' % (
                            test, r if isinstance(r, str) else '%d passed, %d failed: %s' % (r[0], r[1], ', '.join(r[2]))))
                print('control: %d passed, 0 failed' % sum(r[0] for r in control))

                detected = 0
                for item, future in zip(items, futures[1:]):
                    why, failed, total, names = '', 0, 0, []
                    for test, before, r in zip(tests, control, future.result()):
                        if isinstance(r, str):
                            why = why or '%s: %s' % (test, r)
                        elif r[0] + r[1] != before[0]:
                            why = why or '%s: %d tests ran, %d in the control' % (test, r[0] + r[1], before[0])
                        else:
                            failed, total, names = failed + r[1], total + r[0] + r[1], names + r[2]
                    if why:
                        print('NOT JUDGED   %s — %s' % (item[0], why))
                    elif failed:
                        detected += 1
                        print('detected     %s — %d of %d failed: %s' % (item[0], failed, total, ' / '.join(names[:3])))
                    else:
                        print('MISSED       %s — %s' % (item[0], item[1]))
                    sys.stdout.flush()
            finally:  # also when the control failed, or on Ctrl-C: start no more of them
                for f in futures:
                    f.cancel()
    print('=== Mutations: %d of %d detected ===' % (detected, len(items)))
    return 0 if detected == len(items) else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
