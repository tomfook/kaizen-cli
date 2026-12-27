#!/usr/bin/env python3
"""kaizen-rotate-ledger.py — move the old entries of the audit ledger into an archive file, verbatim.

meta/AUDIT_HISTORY.md only grows: every audit appends an entry and nothing is
ever removed. Splitting it by topic would contradict what a ledger is, so the
remedy for a ledger that became too large is to freeze its old side: the
oldest entries move, unchanged, into a file under archive/, and the active
file keeps the recent ones and a line that says where the others went.

Usage:
  kaizen-rotate-ledger.py --file <ledger>
      Plan only; nothing is written. Says whether the ledger is over the
      trigger (--trigger-bytes, default 102400: the line at which
      kaizen-check-knowledge.sh prints "ledger >100KB"), lists the entries
      with their size and the running total from the newest one, and, when
      the trigger is met, suggests a --to.

  kaizen-rotate-ledger.py --file <ledger> --to YYYY-MM-DD
                          [--trigger-bytes N] [--date YYYY-MM-DD] [--apply]
      Cut every entry dated --to or earlier. Without --apply nothing is
      written (dry run): every check runs in memory and the plan is printed.
      Refused when the ledger is not over the trigger; a deliberate exception
      names its own --trigger-bytes (0 switches the guard off), so that the
      command line records it.
      --date  today's date: written into the archive, and the day before
              which an entry counts as "the last audit". Default: today.

What the ledger has to look like (what the distributed template gives):
  - entries are `### YYYY-MM-DD …` headings outside code fences, one after
    the other, under one H2 (`## Log` / `## ログ`);
  - nothing but entries stands between the first and the last of them;
  - a footer (a `---` rule and the **Last updated** / **最終更新** line) and
    later H2 sections may follow; they stay in the active file.
Headings, code fences and the footer line are read by the functions of
kaizen-check-refs.py (next to this script), so that a quoted entry is text
here exactly where it is text for the other checks.
The order of the entries is not assumed. The entries to cut must be one run
at either end of the list — the top of a ledger kept oldest-first, the bottom
of one kept newest-first. Entries of one date are never separated.

What is written:
  archive   <dir of the ledger>/archive/<stem>_<first date>-<last date>.md:
            a title, one paragraph that says the file is frozen, the H2 of the
            ledger, and the entries, byte for byte, in the order they had.
            Never overwritten.
  ledger    the entries that stay, unchanged, and one line per archive under
            an H2 (`## Archives` / `## アーカイブ`) right above the H2 of the
            entries. The section is created by the first rotation.
meta/archive/ — the archive/ beside the ledger — is left alone by the
mechanical check, the reference check and the commit gate: its files are not
judged for size, age, or what they cite.

The checks (always, before anything is written; with --apply once more on
what was read back from the disk). If one fails, nothing is written:
  round trip  the active file without the added line(s), with the archived
              entries put back at their end of the list, is the original,
              byte for byte.
  count       entries before = entries kept + entries archived.
  contiguous  the cut is one run at one end; at least one entry stays.
  origin      the entry that kaizen-check-knowledge.sh takes as "the last
              audit" (the latest entry before today that is not the
              cross-project review and not a one-file audit) stays in the
              active file, so "changes since the last audit" keeps its origin.
  archive     the archive file does not exist yet, and no archive holds one
              of the entries already.

Output: a [kaizen-rotate-ledger] block; status= is its second line.
Exit: 0 = planned, or written and verified
      1 = refused: a check failed (nothing was written)
      2 = incomplete: something was written and the check on the files read
          back did not pass, or writing failed half way; also when the script
          stopped on an unexpected error
      3 = bad arguments or input (nothing was written)
python3 standard library only.
"""
import argparse
import datetime
import importlib.util
import os
import re
import shutil
import sys

sys.dont_write_bytecode = True
for _stream in ('stdout', 'stderr'):
    if hasattr(getattr(sys, _stream), 'reconfigure'):
        getattr(sys, _stream).reconfigure(encoding='utf-8', newline='\n')

NAME = 'kaizen-rotate-ledger'
# The line at which kaizen-check-knowledge.sh prints "ledger >100KB" (RED_BYTES).
DEFAULT_TRIGGER = 102400
TMP_SUFFIX = '.kaizen-rotate.tmp'
CHECK_REFS = os.path.join(os.path.dirname(os.path.realpath(__file__)), 'kaizen-check-refs.py')
# An entry: an H3 whose title starts with a date — the same heading
# kaizen-check-knowledge.sh reads for its origin.
ENTRY_DATE = re.compile(r'(\d{4}-\d{2}-\d{2})(?=\s|$)')
ARCHIVE_TITLES = ('Archives', 'アーカイブ')
TEXT = {
    'en': {
        'section': 'Archives',
        'title': '%s (archive: %s to %s)',
        'frozen': 'Entries moved out of [%s](../%s) on %s, verbatim (%s). This file is frozen: '
                  'nothing is appended or corrected here. A correction is written as a new entry in the '
                  'active file. The conventions and the meaning of the tags are at the top of the active file.',
        'bullet': '- [archive/%s](./archive/%s) — %s to %s (%s)',
    },
    'ja': {
        'section': 'アーカイブ',
        'title': '%s（archive: %s〜%s）',
        'frozen': '[%s](../%s) から %s に切り出したエントリ（逐語・%s）。このファイルは凍結している: '
                  '追記も訂正もしない。訂正は、アクティブ側の新しいエントリとして書く。'
                  '運用ルールとタグの意味は、アクティブ側の冒頭にある。',
        'bullet': '- [archive/%s](./archive/%s) — %s〜%s（%s）',
    },
}


def n_entries(n, lang='en'):
    if lang == 'ja':
        return '%d エントリ' % n
    return '%d %s' % (n, 'entry' if n == 1 else 'entries')


class Refuse(Exception):
    """A check failed; nothing has been written (exit 1)."""


class BadInput(Exception):
    """Arguments or input do not fit (exit 3)."""


class Incomplete(Exception):
    """Something was written and the result is not verified (exit 2)."""


class Entry:
    def __init__(self, date, heading):
        self.date, self.heading, self.lines = date, heading, []

    @property
    def text(self):
        return ''.join(self.lines)

    @property
    def nbytes(self):
        return len(self.text.encode('utf-8'))


def load_check_refs():
    """Fences, headings and the footer line are read by kaizen-check-refs.py;
    this script borrows them instead of a second reader."""
    spec = importlib.util.spec_from_file_location('kaizen_check_refs', CHECK_REFS)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


CR = None


def headings(text):
    """(line index, level, title, line) of every heading outside code fences.
    The index fits split_lines(text)."""
    for n, line, fenced in CR.iter_lines(text):
        h = None if fenced else CR.HEADING.match(line)
        if h:
            yield n - 1, len(h.group(1)), h.group(2), line


def entry_date(level, title):
    """The date when a heading is that of an entry, else None."""
    m = ENTRY_DATE.match(title) if level == 3 else None
    return m.group(1) if m else None


def fence_left_open(text):
    state = None
    for line in text.split('\n'):
        state, _ = CR.fence_update(line.rstrip('\r'), state)
    return state is not None


def split_lines(text):
    """Lines with their line ends, cut at \\n only (str.splitlines also cuts
    at form feeds and the like, which are text here)."""
    return re.findall(r'[^\n]*\n|[^\n]+', text)


def footer_index(lines):
    """Index of the first line of the footer (the footer line when it is the
    last non-blank line, with a `---` rule right above it), else len(lines)."""
    j = len(lines)
    while j > 0 and lines[j - 1].strip() == '':
        j -= 1
    if j == 0 or not CR.FOOTER.match(lines[j - 1].strip()):
        return len(lines)
    j -= 1
    k = j
    while k > 0 and lines[k - 1].strip() == '':
        k -= 1
    return k - 1 if k > 0 and lines[k - 1].strip() == '---' else j


def parse(text):
    """text -> (header, entries in file order, trailer), with
    header + entries + trailer == text."""
    lines = split_lines(text)
    stop = footer_index(lines)
    header, trailer, entries = [], [], []
    state = 'header'
    found = {i: (level, title) for i, level, title, _ in headings(text)}
    for i, raw in enumerate(lines):
        line = raw.rstrip('\r\n')
        level, title = found.get(i, (0, ''))
        date = entry_date(level, title)
        if state == 'header':
            if date and i < stop:
                state = 'entries'
            else:
                header.append(raw)
                continue
        if state == 'entries':
            if i >= stop or level in (1, 2):
                state = 'trailer'
            elif date:
                try:
                    datetime.date.fromisoformat(date)
                except ValueError:
                    raise Refuse('entry heading with a date that does not exist: %s' % line)
                entries.append(Entry(date, line))
                entries[-1].lines.append(raw)
                continue
            elif level == 3:
                raise Refuse('a `### ` heading that is not a dated entry stands among the entries: %s' % line)
            else:
                entries[-1].lines.append(raw)
                continue
        if date:
            raise Refuse('entries stand in two places (another section comes between them): %s' % line)
        trailer.append(raw)
    if fence_left_open(text):
        raise Refuse('a code fence is not closed (headings cannot be told from text)')
    if not entries:
        raise Refuse('no `### YYYY-MM-DD` entry outside code fences')
    head, tail = ''.join(header), ''.join(trailer)
    if head + ''.join(e.text for e in entries) + tail != text:
        raise Refuse('the ledger could not be taken apart without loss (internal error)')
    return head, entries, tail


def count_entries(text):
    return sum(1 for _, level, title, _ in headings(text) if entry_date(level, title))


def origin_of(entries, today):
    """The date kaizen-check-knowledge.sh takes as the last audit: the latest
    entry before today whose heading does not name projects/ (the cross-project
    review) and does not end in .md (a one-file audit). None when there is none."""
    best = None
    for e in entries:
        if 'projects/' in e.heading or re.search(r'\.md[ \t`]*$', e.heading):
            continue
        if e.date < today and (best is None or e.date > best):
            best = e.date
    return best


def log_heading(header):
    """(index, text) of the H2 the entries stand under: the last H2 of the header."""
    found = None
    for i, level, title, _ in headings(header):
        if level == 2:
            found = (i, title)
    return split_lines(header), found


def add_archive_line(header, bullet, lang, eol):
    """(new header, text that was inserted, 'created' | 'added to')."""
    lines, log = log_heading(header)
    if log is None:
        raise Refuse('no `## ` heading above the entries (the ledger keeps its entries under one H2, '
                     'as the template does)')
    section = end = None
    for i, level, title, _ in headings(header):
        if i < log[0] and level == 2 and title in ARCHIVE_TITLES:
            section, end = i, None
        elif section is not None and end is None:
            end = i   # the log heading at the latest
    if section is not None:
        last = None
        for at in range(section + 1, end):
            if lines[at].lstrip().startswith('- '):
                last = at
        if last is not None:
            pos, inserted = last + 1, bullet + eol
        else:
            pos, inserted = section + 1, eol + bullet + eol
        how = 'added to'
    else:
        pos = log[0]
        k = pos
        while k > 0 and lines[k - 1].strip() == '':
            k -= 1
        ruled = k > 0 and lines[k - 1].strip() == '---'
        inserted = '## %s%s%s%s%s%s' % (TEXT[lang]['section'], eol, eol, bullet, eol, eol)
        if ruled:
            inserted += '---' + eol + eol
        how = 'created'
    return ''.join(lines[:pos]) + inserted + ''.join(lines[pos:]), inserted, how


class Plan:
    def __init__(self, original, to, today, path_real):
        self.original = original
        self.header, self.entries, self.trailer = parse(original)
        self.eol = '\r\n' if '\r\n' in original else '\n'
        _, log = log_heading(self.header)
        self.lang = 'ja' if log is not None and log[1] == 'ログ' else 'en'
        self.log_title = log[1] if log is not None else 'Log'
        entries = self.entries
        self.cut = [e for e in entries if e.date <= to]
        self.kept = [e for e in entries if e.date > to]
        if not self.cut:
            raise Refuse('no entry dated %s or earlier (the oldest is %s)' % (to, min(e.date for e in entries)))
        if not self.kept:
            raise Refuse('no entry would stay in the ledger (the newest is %s)' % max(e.date for e in entries))
        if entries[:len(self.cut)] == self.cut:
            self.cut_first = True
        elif entries[len(self.kept):] == self.cut:
            self.cut_first = False
        else:
            # Which entries break the run: those on the wrong side of the first kept one.
            first_kept = next(i for i, e in enumerate(entries) if e.date > to)
            last_kept = max(i for i, e in enumerate(entries) if e.date > to)
            odd = [e.heading for i, e in enumerate(entries) if e.date <= to and first_kept < i < last_kept]
            raise Refuse('the entries dated %s or earlier are not one run at the top or the bottom of the '
                         'ledger (dates are out of order). Between newer entries: %s'
                         % (to, '; '.join(odd[:3]) or '(the old entries stand at both ends)'))
        before, after = origin_of(entries, today), origin_of(self.kept, today)
        if before != after:
            raise Refuse('the entry of the last audit (%s) would leave the active file, and "changes since '
                         'the last audit" would lose its origin: choose a --to before %s' % (before, before))
        self.origin = before
        self.first, self.last = min(e.date for e in self.cut), max(e.date for e in self.cut)
        stem = os.path.splitext(os.path.basename(path_real))[0]
        self.archive_name = '%s_%s-%s.md' % (stem, self.first, self.last)
        self.archive_path = os.path.join(os.path.dirname(path_real), 'archive', self.archive_name)
        t, eol = TEXT[self.lang], self.eol
        title = next((line for _, level, _, line in headings(self.header) if level == 1), '# ' + stem)
        base = os.path.basename(path_real)
        self.archive_head = eol.join([
            t['title'] % (title, self.first, self.last), '',
            t['frozen'] % (base, base, today, n_entries(len(self.cut), self.lang)), '',
            '---', '',
            '## ' + self.log_title, '', ''])
        self.archive_text = self.archive_head + ''.join(e.text for e in self.cut)
        self.bullet = t['bullet'] % (self.archive_name, self.archive_name, self.first, self.last,
                                     n_entries(len(self.cut), self.lang))
        self.header_new, self.inserted, self.list_how = add_archive_line(self.header, self.bullet, self.lang, eol)
        self.active_text = self.header_new + ''.join(e.text for e in self.kept) + self.trailer


def verify(plan, active_text, archive_text, where):
    """Rebuild the original from the two files; count the entries."""
    try:
        header, kept, trailer = parse(active_text)
    except Refuse as e:
        raise Refuse('%s: the active file cannot be read back as a ledger: %s' % (where, e))
    if header.count(plan.inserted) != 1:
        raise Refuse('%s: the line added to the active file is not there exactly once' % where)
    if not archive_text.startswith(plan.archive_head):
        raise Refuse('%s: the archive does not start with its header' % where)
    cut_body = archive_text[len(plan.archive_head):]
    kept_body = ''.join(e.text for e in kept)
    body = cut_body + kept_body if plan.cut_first else kept_body + cut_body
    rebuilt = header.replace(plan.inserted, '', 1) + body + trailer
    if rebuilt.encode('utf-8') != plan.original.encode('utf-8'):
        raise Refuse('%s: the active file and the archive do not give back the original' % where)
    n0, n1, n2 = count_entries(plan.original), count_entries(active_text), count_entries(archive_text)
    if n0 != n1 + n2 or n1 != len(plan.kept) or n2 != len(plan.cut):
        raise Refuse('%s: entries do not add up: %d before, %d kept, %d archived (planned %d + %d)'
                     % (where, n0, n1, n2, len(plan.kept), len(plan.cut)))
    return n0, n1, n2


def suggest(entries, header_bytes, trailer_bytes, today, target):
    """The earliest --to that leaves the active file at or under target bytes;
    when none does, the one that cuts the most. None when no cut is possible."""
    whole = origin_of(entries, today)
    best = None
    for to in sorted({e.date for e in entries}):
        cut = [e for e in entries if e.date <= to]
        kept = [e for e in entries if e.date > to]
        if not kept or (entries[:len(cut)] != cut and entries[len(kept):] != cut):
            continue
        if origin_of(kept, today) != whole:
            continue
        left = header_bytes + trailer_bytes + sum(e.nbytes for e in kept)
        best = (to, len(cut), left)
        if left <= target:
            break
    return best


def read_bytes(path):
    with open(path, 'rb') as f:
        return f.read().decode('utf-8')


def parse_args(argv):
    ap = argparse.ArgumentParser(prog=NAME + '.py', add_help=True,
                                 description='Move the old entries of the audit ledger into an archive file, verbatim.')
    ap.add_argument('--file', required=True)
    ap.add_argument('--to')
    ap.add_argument('--trigger-bytes', type=int, default=DEFAULT_TRIGGER)
    ap.add_argument('--date', default=datetime.date.today().isoformat())
    ap.add_argument('--apply', action='store_true')
    try:
        return ap.parse_args(argv)
    except SystemExit as e:
        sys.exit(0 if e.code == 0 else 3)


def entry_table(entries, fixed, cut=None):
    rows = ['entries (bytes / running total from the newest, header and footer included / heading):']
    newest_first = sorted(range(len(entries)), key=lambda i: (entries[i].date, -i), reverse=True)
    total = fixed
    line = {}
    for i in newest_first:
        total += entries[i].nbytes
        line[i] = '  %7d  %8d  %s%s' % (entries[i].nbytes, total, entries[i].heading,
                                        '  [cut]' if cut is not None and entries[i] in cut else '')
    return rows + [line[i] for i in range(len(entries))]


def run(args, out):
    global CR
    if not os.path.isfile(CHECK_REFS):
        raise BadInput('kaizen-check-refs.py not found next to this script')
    CR = load_check_refs()
    for label, value in (('--to', args.to), ('--date', args.date)):
        if value is not None:
            try:
                datetime.date.fromisoformat(value)
            except ValueError:
                raise BadInput('%s is not YYYY-MM-DD: %s' % (label, value))
    if args.trigger_bytes < 0:
        raise BadInput('--trigger-bytes must be 0 or more')
    if args.apply and args.to is None:
        raise BadInput('--apply needs --to')
    if not os.path.isfile(args.file):
        raise BadInput('--file does not exist: %s' % args.file)
    path = os.path.realpath(args.file)
    try:
        original = read_bytes(path)
    except (OSError, UnicodeDecodeError) as e:
        raise BadInput('cannot read --file: %s' % type(e).__name__)
    size = len(original.encode('utf-8'))
    header, entries, trailer = parse(original)
    fixed = len(header.encode('utf-8')) + len(trailer.encode('utf-8'))
    armed = size > args.trigger_bytes
    dates = [e.date for e in entries]
    order = ('one date' if len(set(dates)) == 1 else 'oldest first' if dates == sorted(dates)
             else 'newest first' if dates == sorted(dates, reverse=True) else 'mixed')
    out.append('file=%s (%dB, %d entries, %s)' % (args.file, size, len(entries), order))
    if armed:
        out.append('trigger=met (%dB > %dB)' % (size, args.trigger_bytes))
    else:
        out.append('trigger=not met (%dB <= %dB): rotation is not needed' % (size, args.trigger_bytes))

    if args.to is None:
        out += entry_table(entries, fixed)
        if armed:
            s = suggest(entries, len(header.encode('utf-8')), len(trailer.encode('utf-8')), args.date,
                        args.trigger_bytes // 2)
            if s:
                out.append('suggest=--to %s (cuts %s, leaves about %dB; the target is half the trigger)'
                           % (s[0], n_entries(s[1]), s[2]))
            else:
                out.append('suggest=none (no cut keeps an entry, one run and the origin of the last audit)')
        return 'plan'

    if not armed:
        raise Refuse('the ledger is not over the trigger (%dB <= %dB). To cut anyway, name the exception: '
                     '--trigger-bytes N with N below %d (0 switches the guard off)'
                     % (size, args.trigger_bytes, size))
    plan = Plan(original, args.to, args.date, path)
    archive_dir = os.path.dirname(plan.archive_path)
    if os.path.lexists(plan.archive_path):
        raise Refuse('the archive file already exists (nothing is overwritten): %s' % plan.archive_path)
    for tmp in (plan.archive_path + TMP_SUFFIX, path + TMP_SUFFIX):
        if os.path.lexists(tmp):
            raise Refuse('a temporary file of an earlier run is in the way (look at it, then remove it): %s' % tmp)
    if os.path.isdir(archive_dir):
        heads = {e.heading for e in plan.cut}
        for name in sorted(os.listdir(archive_dir)):
            if not name.endswith('.md'):
                continue
            try:
                old = read_bytes(os.path.join(archive_dir, name))
            except (OSError, UnicodeDecodeError):
                raise Refuse('cannot read the existing archive %s (it may hold these entries already)' % name)
            dup = sorted(heads & {line for _, level, title, line in headings(old) if entry_date(level, title)})
            if dup:
                raise Refuse('the archive %s already holds an entry that would be cut: %s' % (name, dup[0]))
    elif os.path.lexists(archive_dir):
        raise Refuse('archive exists and is not a directory: %s' % archive_dir)

    n0, n1, n2 = verify(plan, plan.active_text, plan.archive_text, 'plan')
    out += entry_table(plan.entries, fixed, plan.cut)
    shown_archive = os.path.join(os.path.dirname(args.file), 'archive', plan.archive_name)
    out.append('cut: %s..%s (%s, %dB, from the %s of the list)'
               % (plan.first, plan.last, n_entries(len(plan.cut)), sum(e.nbytes for e in plan.cut),
                  'top' if plan.cut_first else 'bottom'))
    out.append('archive=%s (%dB, new)' % (shown_archive, len(plan.archive_text.encode('utf-8'))))
    out.append('active=%dB -> %dB (%d entries stay)' % (size, len(plan.active_text.encode('utf-8')), len(plan.kept)))
    out.append('list: %s ("## %s" %s)' % (plan.bullet, TEXT[plan.lang]['section'], plan.list_how))
    out.append('origin=%s (the last audit stays in the active file)' % plan.origin if plan.origin
               else 'origin=none (no entry counts as the last audit, before or after)')
    out.append('verify=round trip ok (plan); entries %d = %d kept + %d archived' % (n0, n1, n2))
    if not args.apply:
        return 'dry-run'

    written = []
    try:
        if not os.path.isdir(archive_dir):
            os.mkdir(archive_dir)
        # The archive first: if the second write fails, no entry is in neither file.
        tmp = plan.archive_path + TMP_SUFFIX
        with open(tmp, 'xb') as f:
            f.write(plan.archive_text.encode('utf-8'))
        os.replace(tmp, plan.archive_path)
        written.append(shown_archive)
        tmp = path + TMP_SUFFIX
        with open(tmp, 'xb') as f:
            f.write(plan.active_text.encode('utf-8'))
        shutil.copymode(path, tmp)
        os.replace(tmp, path)
        written.append(args.file)
        active, archive = read_bytes(path), read_bytes(plan.archive_path)
        if active != plan.active_text or archive != plan.archive_text:
            raise Refuse('the files read back differ from what was planned')
        verify(plan, active, archive, 'files read back')
    except Exception as e:
        out.append('written: %s' % (', '.join(written) or 'nothing'))
        raise Incomplete('%s: %s' % (type(e).__name__, e))
    out.append('written: %s' % ', '.join(written))
    out.append('verify=round trip ok (files read back); entries %d = %d kept + %d archived' % (n0, n1, n2))
    return 'applied'


def main(argv):
    args = parse_args(argv)
    out = []
    try:
        status, code = run(args, out), 0
    except BadInput as e:
        status, code, out = 'error', 3, ['error=%s' % e]
    except Refuse as e:
        status, code = 'refused', 1
        out = out[:2] + ['refused=%s' % e, 'written: nothing']
    except Incomplete as e:
        status, code = 'incomplete', 2
        out.append('incomplete=%s' % e)
    print('[%s]' % NAME)
    print('status=%s' % status)
    for line in out:
        print(line)
    if status == 'dry-run':
        print('note=dry run: nothing was written. Add --apply to write.')
    elif status == 'plan':
        print('note=plan only: nothing was written. Name the cut with --to YYYY-MM-DD.')
    return code


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as e:   # no traceback: the block is what callers read
        print('[%s]\nstatus=incomplete\nincomplete=unexpected %s: %s\n'
              'written: unknown (the script stopped where it should not: look at the files before going on)'
              % (NAME, type(e).__name__, e))
        sys.exit(2)
