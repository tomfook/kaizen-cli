#!/usr/bin/env python3
"""kaizen-ref-grep.py — after a project's documents were edited, list the references the edit broke or left behind.

A reference breaks without an error: a heading is renamed and another file
still names the old one; a lesson is replaced by a one-line pointer and a
sentence elsewhere still sends the reader to its text; a claim is corrected
in one file and survives in two others. Each of these needs its own search,
and a search that is assembled by hand is the one that gets skipped. This
script starts from `git diff`, runs the searches that can be decided
mechanically, and prints, per direction, either "none" or the lines to read.
It never decides what a hit means: whether a line is a pointer to repoint or
a dated record to leave alone is the reader's call.

Usage:
  kaizen-ref-grep.py --project <root> [--base <git-ref>] [--term <word>]...
                     [--memory <dir>] [--knowledge <dir>] [--exclude <name>]...
                     [--replaced <old> <new>]... [--pending] [--max <N>]

  --project    project root (a git work tree, or a directory inside one).
  --base       what the work tree is compared with. Default: HEAD, i.e. what
               is not committed yet. Pass the commit the session started from
               when part of the session's edits is already committed. In a
               repository without a commit, every file counts as new.
  --term       direction 5: a word of the claim that was corrected or
               withdrawn (the old value, the old name). Fixed string,
               repeatable. Not a word that this change introduced.
  --memory     the auto memory directory of this session. Its *.md files are
               searched as well; nothing is derived when it is not given.
  --knowledge  knowledge directory. Default for direction 5: <root>/knowledge
               (the registry this project is linked to), then
               $KAIZEN_KNOWLEDGE_DIR (the parent of every registry).
  --exclude    file or directory name to leave out (past logs, archives).
               Repeatable; passed on to kaizen-check-refs.py.
  --replaced   this change replaced one fixed string by another everywhere it
               occurred. The replacement is applied to the old text again, and
               a section that comes out as it stands now is counted under
               uniform= instead of being listed under rewritten:. Repeatable;
               applied in the order given. It says that nothing else changed
               in the section — not that the new word is right there.
  --pending    direction 6: this change settled a point that was open. Lists
               the lines of docs/ and CLAUDE.md with a waiting-state word.
  --max        lines listed per direction (default 25); the rest is counted.
               The rewritten: and other_changed: rows are never folded.

What counts as what:
  changed files    `git diff --name-status -M <base>` below <root>, plus the
                   untracked *.md under docs/ and an untracked CLAUDE.md.
  project docs     docs/**/*.md and CLAUDE.md (the default scope of
                   kaizen-check-refs.py --project).
  searched files   every tracked *.md below <root>, the untracked project
                   docs, and the memory directory. Markdown only: a comment
                   in source code that names a heading is not found.

Directions (d1 … d7):
  d1  the referenced side changed. Searched for: a heading that is no longer
      in a changed *.md (its text, and link anchors to it), a `- **Label**:`
      list label that is gone (only as `§ Label`), a file that was deleted
      or renamed (its name; its path when another file has the same name),
      and a function or class that is gone from the diff of *.py, *.sh,
      *.bash, *.R, *.js, *.ts files (only inside code spans or code fences,
      or followed by a parenthesis). A definition that moved into a file git
      does not track yet is reported as gone: `git add` the new file first.
  d2  the content went, the heading stayed. A section that lost lines and
      gained a pointer line (`→ path.md § Heading`), or whose heading was
      struck through (`~~…~~`): the lines that still mention the heading.
  d3  a heading was swallowed. A line added by this change that carries a
      heading marker (`## …`) in its middle — an edit joined a heading to
      the line before it. The file loses the heading; a search for its text
      still finds it.
  d4  references written by this change. kaizen-check-refs.py on the changed
      project docs; the result lines on lines that this change added.
  d5  a claim was corrected or withdrawn (--term): the lines that still
      carry the word, in the searched files; knowledge/ is searched by
      kaizen-search-knowledge.sh, whose block is printed unchanged.
  d6  an open point was settled (--pending): the lines of the project docs
      with a waiting-state word (pending, TBD, on hold, 検討中, 保留, 未決,
      …). Which of them describe the point that was settled is not something
      a script can tell, so the direction runs only when asked.
  d7  the file was edited, so its old references are looked at once. The
      result lines of kaizen-check-refs.py on lines that were already there,
      and line-number references (`x.py:123`, `x.py#L123`, `x.py L123`)
      whose target is gone, shorter than the number, or changed in this run.

What is left to read (not a direction: no row below is a finding, so fired=,
status= and the exit code do not depend on it). An old sentence that stayed in
a section whose other sentences changed is neither a heading nor a reference;
only reading the section finds it. The script says which sections those are, so
that the list does not come from the memory of whoever made the edit. Whether
a section was read is not something it can tell.
  rewritten:       a section, in any changed *.md that has an old version, that
                   lost a line — removed, replaced, or handed over by a heading
                   that is gone. Sections are flat (up to the next heading of
                   any level), as kaizen-extract-section.sh prints them. A
                   section that only gained lines is counted, not listed, and
                   one that consists of new lines only, or is gone as a whole,
                   has nothing to compare with: the diff shows all of it.
                   Blank lines do not count.
  uniform:         only with --replaced: how many of the rewritten sections of a
                   file lost or changed no line but by the replacement (a line
                   that was added is in the diff). One occurrence left as it was,
                   or one more word changed, and the section stays under
                   rewritten:.
  other_changed:   the other changed files that still exist: not Markdown, or
                   new. They have no section to compare; the diff is what there
                   is to read.
  untracked:       files git neither tracks nor ignores. `git diff` does not
                   show them. Which of them this session wrote is not something
                   the script can tell (a data file that was always there is in
                   the list too), so they are counted apart. Symlinks are left
                   out: what they point at is not a file of this project.

Output: a [kaizen-ref-grep] block.
  changed= / changed:      what the run started from
  rewritten= / rewritten:  sections to read back whole: first line, lines lost
                           and gained, size of the text in bytes
  replaced:                the replacement, and how often <old> was in the old
                           text of the changed *.md files and is in the new one
  uniform= / uniform:      sections taken off the rewritten: rows (the count of
                           rewritten= still holds them)
  other_changed= / other_changed:  files to read in the diff
  untracked= / untracked:  files to Read, if this session wrote them
  gone= / gone:            what d1 searched for
  d<N>=<n> hit(s) | none (<why>) | not-run (<why>) | not-judged (<why>)
  d<N>: <file>:<line>: [<what>] <text>
  d<N>_more=<n>            lines beyond --max
  d3_headings:             a changed file with fewer # headings than before
  refs_total=              the last line of kaizen-check-refs.py (d4 and d7 together)
  d7_line_refs=            line-number references that were checked / not judged
  unread: / git_failed:    what could not be read — a "none" does not cover it
  fired=<d1,d4,…> | none
  next=                    where the rules for reading the hits are written
  status=clean | hits | incomplete | skipped

Exit codes:
  0 = every direction ran and found nothing
  1 = at least one direction has lines to read
  2 = incomplete: a file could not be read, a git command or
      kaizen-check-refs.py failed, a .git is there that git does not open, the
      memory directory does not exist or could not be listed in full
      (hits found so far are printed; "none" is a lower bound)
  3 = nothing was judged: bad arguments (stderr only), not a git work tree
      or no git command (status=skipped), --base cannot be resolved

python3 standard library only. Headings, fences, and pointer lines are read
with the functions of kaizen-check-refs.py, which sits next to this script.
"""
import difflib
import importlib.util
import os
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

# Importing kaizen-check-refs.py must not leave a __pycache__ in the distribution.
sys.dont_write_bytecode = True

for _name in ('stdout', 'stderr'):
    _stream = getattr(sys, _name)
    if hasattr(_stream, 'reconfigure'):
        _stream.reconfigure(encoding='utf-8', newline='\n')

HERE = Path(__file__).resolve().parent
CHECK_REFS = HERE / 'kaizen-check-refs.py'
SEARCH = HERE / 'kaizen-search-knowledge.sh'
GIT_STATE = HERE / 'kaizen-git-state.sh'
TAG = 'kaizen-ref-grep'
RULES = '.claude/skills/kaizen-update-docs/REF_CHECK.md § 参照チェックの読み方'
CLIP = 200

# A heading marker in the middle of a line: something that is neither space
# nor `#`, then `##` … `######`, then text. Level 1 is left out (`PR # 12`).
SWALLOWED = re.compile(r'[^\s#][ \t]*#{2,6}[ \t]+\S')
PENDING = re.compile(
    r'検討中|要検討|持ち越し|保留|未決|未定|待ち(?!時間|行列|受け|合わせ)'
    r'|(?<![A-Za-z])(?:TBD|pending|undecided|awaiting|on hold'
    r'|under (?:consideration|discussion|review)|to be (?:decided|determined)'
    r'|waiting (?:for|on))(?![A-Za-z])', re.IGNORECASE)
LINE_REF = re.compile(r'([A-Za-z0-9_./-]+\.[A-Za-z][A-Za-z0-9]{0,5})(?::|#L| L)(\d+)(?![\d.])')
SYMBOLS = (
    (('.py',), re.compile(r'^\s*(?:async\s+)?(?:def|class)\s+([A-Za-z_]\w*)')),
    (('.sh', '.bash'), re.compile(r'^\s*(?:function\s+([A-Za-z_]\w*)|([A-Za-z_]\w*)\s*\(\))')),
    (('.R', '.r'), re.compile(r'^\s*([A-Za-z.][\w.]*)\s*(?:<-|=)\s*function\b')),
    (('.js', '.jsx', '.mjs', '.cjs', '.ts', '.tsx'),
     re.compile(r'^\s*(?:export\s+)?(?:default\s+)?(?:async\s+)?(?:function\*?|class)\s+([A-Za-z_$][\w$]*)')),
)
SYMBOL_GLOBS = ['*' + ext for exts, _ in SYMBOLS for ext in exts]
HUNK = re.compile(r'^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@', re.M)
SYMBOL_MIN = 3   # shorter names match everywhere


class Stop(Exception):
    """Ends the run with a message and an exit code."""

    def __init__(self, code, lines, stderr=False):
        Exception.__init__(self, code)
        self.code, self.lines, self.stderr = code, lines, stderr


def load_check_refs():
    spec = importlib.util.spec_from_file_location('kaizen_check_refs', str(CHECK_REFS))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class Git:
    def __init__(self, root):
        self.root = root
        self.failures = []

    def run(self, *args, **kw):
        """stdout as text, or None when git failed. A failure is recorded
        unless soft=True: an empty answer looks the same as "no change"."""
        soft = kw.get('soft', False)
        try:
            r = subprocess.run(['git', '-C', str(self.root), '-c', 'core.quotepath=false'] + list(args),
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        except OSError as e:
            if not soft:
                self.failures.append("git %s -> %s" % (' '.join(args), e))
            return None
        if r.returncode != 0:
            if not soft:
                err = r.stderr.decode('utf-8', 'replace').strip().splitlines()
                self.failures.append("git %s -> %s" % (' '.join(args), err[-1] if err else 'exit %d' % r.returncode))
            return None
        return r.stdout.decode('utf-8', 'replace')

    def unreadable(self):
        """Why the repository cannot be read; None when there is none, or git answers.
        git says "not a git repository" for both, so kaizen-git-state.sh is asked."""
        try:
            r = subprocess.run(['bash', str(GIT_STATE), str(self.root)],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        except OSError as e:
            return str(e)
        if r.returncode in (0, 1):
            return None
        return r.stdout.decode('utf-8', 'replace').strip() or 'exit %d' % r.returncode

    def has(self, rev, term):
        """True / False: the fixed string is / is not in the tree of rev. None: unknown."""
        try:
            rc = subprocess.run(['git', '-C', str(self.root), 'grep', '-I', '-q', '-F', '-e', term, rev, '--', '.'],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE).returncode
        except OSError:
            return None
        return True if rc == 0 else False if rc == 1 else None


class Doc:
    """One Markdown text: its lines, the lines inside code fences, its headings and list labels."""

    def __init__(self, cr, shown, text, path=None):
        self.shown, self.text, self.path = shown, text, path
        self.lines = [l.rstrip('\r') for l in text.split('\n')]
        self.heads, self.labels, self.fenced = [], [], set()
        seen = set()
        for n, line, in_fence in cr.iter_lines(text):
            seen.add(n)
            if in_fence:
                self.fenced.add(n)
                continue
            m = cr.HEADING.match(line)
            if m:
                self.heads.append((n, len(m.group(1)), m.group(2)))
                continue
            m = cr.LIST_BULLET.match(line)
            if m:
                self.labels.append((n, m.group(1)))
        # The fence delimiters themselves are not yielded: they are not body text either.
        self.fenced.update(n for n in range(1, len(self.lines) + 1) if n not in seen)
        self.head_lines = {n for n, _, _ in self.heads}

    def sections(self):
        """[(title, first body line, last body line)] — the body runs to the next heading of any level."""
        out = []
        for k, (n, _, title) in enumerate(self.heads):
            end = self.heads[k + 1][0] - 1 if k + 1 < len(self.heads) else len(self.lines)
            out.append((title, n + 1, end))
        return out

    def blocks(self):
        """[(title or None, first line, last line)] — the sections with their heading
        line, after the part before the first heading (title None) when there is one."""
        out = [(title, a - 1, b) for title, a, b in self.sections()]
        end = out[0][1] - 1 if out else len(self.lines)
        if any(l.strip() for l in self.lines[:end]):
            out.insert(0, (None, 1, end))
        return out


def rewritten_blocks(old, new, hunks):
    """Which blocks of new lost a line of old. hunks: [(old start, old count,
    new start, new count)] as `diff -U0` gives them.

    A lost line is charged to where the rest of its old block went: the blocks
    that hold the nearest surviving line before it and after it. The position
    of the hunk alone does not say that — a line deleted at the end of a section
    and one deleted at the start of the next leave the same gap.
    Returns ([(title, first, last, lost, gained)], number of blocks that only gained)."""
    lost, gained, to_new = set(), set(), {}
    shift, pos = 0, 1
    for a, n, c, m in hunks + [(len(old.lines), 0, 0, 0)]:
        first = a if n else a + 1     # with a count of 0, git names the line before the gap
        for k in range(pos, min(first, len(old.lines) + 1)):
            to_new[k] = k + shift
        lost.update(k for k in range(first, first + n) if old.lines[k - 1].strip())
        gained.update(k for k in range(c, c + m) if new.lines[k - 1].strip())
        pos, shift = first + n, shift + m - n
    blocks = new.blocks()
    owner = {k: i for i, (_, a, b) in enumerate(blocks) for k in range(a, b + 1)}
    charged = Counter()
    for _, a, b in old.blocks():
        alive = [k for k in range(a, b + 1) if k in to_new and old.lines[k - 1].strip()]
        for k in (k for k in range(a, b + 1) if k in lost):
            near = [x for x in alive if x < k][-1:] + [x for x in alive if x > k][:1]
            for i in {owner[to_new[x]] for x in near}:
                charged[i] += 1
    rows, grew = [], 0
    for i, (title, a, b) in enumerate(blocks):
        plus = sum(1 for k in range(a, b + 1) if k in gained)
        if charged[i]:
            rows.append((title, a, b, charged[i], plus))
        elif plus:
            grew += 1
    return rows, grew


def line_hunks(old, new):
    """The hunks between two Docs, in the form rewritten_blocks takes."""
    ops = difflib.SequenceMatcher(None, old.lines, new.lines, autojunk=False).get_opcodes()
    return [(i1 + (i2 > i1), i2 - i1, j1 + (j2 > j1), j2 - j1) for tag, i1, i2, j1, j2 in ops if tag != 'equal']


def clean_title(title):
    return title.replace('~~', '').strip()


def needles(title):
    t = clean_title(title)
    out = [t]
    if '`' in t:
        out.append(t.replace('`', ''))   # a reference drops the inner backticks
    return [x for x in out if x]


def clip(s):
    s = s.strip()
    return s if len(s) <= CLIP else s[:CLIP] + '…'


def parse_args(argv):
    opt = {'project': None, 'base': None, 'terms': [], 'memory': None, 'knowledge': None,
           'excludes': [], 'replaced': [], 'pending': False, 'max': 25}
    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ('-h', '--help'):
            print(__doc__.strip())
            raise Stop(0, [])
        if a == '--pending':
            opt['pending'] = True
            i += 1
            continue
        if a == '--replaced':
            pair = argv[i + 1:i + 3]
            if len(pair) < 2:
                raise Stop(3, ["--replaced needs two values: <old> <new>"], stderr=True)
            if not pair[0].strip() or pair[0] == pair[1]:
                raise Stop(3, ["--replaced needs a non-empty <old> that differs from <new>"], stderr=True)
            opt['replaced'].append(tuple(pair))
            i += 3
            continue
        if a in ('--project', '--base', '--term', '--memory', '--knowledge', '--exclude', '--max'):
            if i + 1 >= len(argv):
                raise Stop(3, ["%s needs a value" % a], stderr=True)
            v = argv[i + 1]
            if a == '--term':
                if not v.strip():
                    raise Stop(3, ["--term needs a non-empty word"], stderr=True)
                opt['terms'].append(v)
            elif a == '--exclude':
                opt['excludes'].append(v)
            elif a == '--max':
                if not re.match(r'^[0-9]+$', v) or int(v) < 1:
                    raise Stop(3, ["--max needs an integer of 1 or more: %s" % v], stderr=True)
                opt['max'] = int(v)
            else:
                opt[a[2:]] = v
            i += 2
            continue
        raise Stop(3, ["unknown argument: %s" % a], stderr=True)
    if not opt['project']:
        raise Stop(3, ["--project <root> is required"], stderr=True)
    if opt['knowledge'] is not None and not Path(opt['knowledge']).is_dir():
        raise Stop(3, ["knowledge directory does not exist: %s" % opt['knowledge']], stderr=True)
    return opt


class Run:
    def __init__(self, opt):
        self.opt = opt
        self.root = Path(opt['project']).resolve()
        if not self.root.is_dir():
            raise Stop(3, ["project directory does not exist: %s" % opt['project']], stderr=True)
        self.git = Git(self.root)
        self.unread = []        # (shown, why)
        self.fired = []
        self.not_judged = []
        self.incomplete = []    # reasons
        self.cr = None

    # -- output ------------------------------------------------------------
    def say(self, line=''):
        print(line)

    def direction(self, key, hits, none_why, extra=()):
        """Print one direction. hits: list of (shown, lineno, what, text) or plain strings."""
        if not hits:
            self.say("%s=none (%s)" % (key, none_why))
        else:
            self.fired.append(key)
            self.say("%s=%d hit(s)" % (key, len(hits)))
        for line in extra:
            self.say(line)
        for h in hits[:self.opt['max']]:
            if isinstance(h, tuple):
                self.say("%s: %s:%d: [%s] %s" % (key, h[0], h[1], h[2], clip(h[3])))
            else:
                self.say("%s: %s" % (key, clip(h) if len(h) > CLIP * 2 else h))
        if len(hits) > self.opt['max']:
            self.say("%s_more=%d (raise --max to list them)" % (key, len(hits) - self.opt['max']))

    def skip_direction(self, key, word, why):
        self.say("%s=%s (%s)" % (key, word, why))
        if word == 'not-judged':
            self.not_judged.append(key)

    # -- files ---------------------------------------------------------------
    def excluded(self, rel):
        parts = rel.split('/')
        ex = self.opt['excludes']
        return parts[-1] in ex or any(p in ex for p in parts[:-1])

    @staticmethod
    def is_project_doc(rel):
        return rel == 'CLAUDE.md' or (rel.startswith('docs/') and rel.endswith('.md'))

    def read(self, path, shown):
        text, why = self.cr.read_text(path)
        if text is None:
            self.unread.append((shown, why))
        return text

    def old_text(self, rel):
        out = self.git.run('show', '%s:./%s' % (self.base, rel))
        return out

    # -- setup ---------------------------------------------------------------
    def prepare(self):
        opt = self.opt
        why = self.git.unreadable()
        if why:
            raise Stop(2, ["[%s]" % TAG, "project=%s" % self.root,
                           "error=the repository of the project cannot be read, so nothing was judged: %s" % why,
                           "status=incomplete"])
        inside = self.git.run('rev-parse', '--is-inside-work-tree', soft=True)
        if inside is None or inside.strip() != 'true':
            raise Stop(3, ["[%s]" % TAG, "project=%s" % self.root,
                           "reason=not a git work tree (or the git command is missing): the directions start "
                           "from git diff, so nothing was judged",
                           "note=without git, name what the edit removed or changed (an old heading, a file "
                           "name, a corrected word) and run, from the project root: kaizen-search-knowledge.sh "
                           "--also . <word> — it reads the project's files (CLAUDE.md among them) and knowledge/; add "
                           "--also <memory dir> when the session has one. "
                           "Whether the references in docs/ and CLAUDE.md resolve: kaizen-check-refs.py --project "
                           "<root>, which needs no git. How to read a hit: .claude/skills/kaizen-update-docs/REF_CHECK.md "
                           "§ 参照チェックの読み方",
                           "status=skipped"])
        try:
            self.cr = load_check_refs()
        except Exception as e:  # noqa: BLE001 - reported, not raised
            raise Stop(2, ["[%s]" % TAG, "project=%s" % self.root,
                           "error=cannot load %s (%s: %s) — headings are read with its functions, so no "
                           "direction was run" % (CHECK_REFS.name, type(e).__name__, e),
                           "status=incomplete"])
        has_head = self.git.run('rev-parse', '--verify', '--quiet', 'HEAD^{commit}', soft=True) is not None
        self.zero_commit = False
        if opt['base'] is None:
            self.base = 'HEAD'
            if not has_head:
                self.zero_commit = True
        else:
            self.base = opt['base']
            if self.git.run('rev-parse', '--verify', '--quiet', self.base + '^{commit}', soft=True) is None:
                why = ("the repository has no commit yet — run without --base" if not has_head
                       else "no such commit (a shallow history, or a misspelled ref)")
                raise Stop(3, ["--base %s cannot be resolved: %s" % (self.base, why)], stderr=True)

    def collect_changes(self):
        """self.changed: [(rel, status, old_rel)] below the root. Status: A M D R."""
        changed = []
        if self.zero_commit:
            out = self.git.run('ls-files', '-z') or ''
            changed = [(p, 'A', None) for p in out.split('\0') if p]
        else:
            out = self.git.run('diff', '--name-status', '-M', '-z', '--relative', self.base, '--', '.') or ''
            tok = [t for t in out.split('\0')]
            i = 0
            while i < len(tok) and tok[i]:
                st = tok[i][0]
                if st in ('R', 'C') and i + 2 < len(tok):
                    changed.append((tok[i + 2], 'R' if st == 'R' else 'A', tok[i + 1] if st == 'R' else None))
                    i += 3
                elif i + 1 < len(tok):
                    changed.append((tok[i + 1], st if st in ('A', 'D') else 'M', None))
                    i += 2
                else:
                    break
        known = {c[0] for c in changed}
        out = self.git.run('ls-files', '--others', '--exclude-standard', '-z') or ''
        self.untracked = [p for p in out.split('\0') if p and not p.endswith('/') and not self.excluded(p)
                          and not (self.root / p).is_symlink()]
        self.untracked_docs = [p for p in out.split('\0') if p and self.is_project_doc(p)]
        for p in self.untracked_docs:
            if p not in known:
                changed.append((p, 'A', None))
        self.changed = [c for c in changed if not self.excluded(c[0])]
        out = self.git.run('ls-files', '-z') or ''
        self.tracked = [p for p in out.split('\0') if p]

    def load_corpus(self):
        """Current text of every searched file."""
        opt = self.opt
        self.corpus = []
        self.by_rel = {}
        rels = [p for p in self.tracked if p.endswith('.md')] + self.untracked_docs
        for rel in sorted(set(rels)):
            if self.excluded(rel):
                continue
            path = self.root / rel
            if not path.is_file():
                continue     # deleted in the work tree, or not a regular file
            text = self.read(path, rel)
            if text is None:
                continue
            doc = Doc(self.cr, rel, text, path)
            self.corpus.append(doc)
            self.by_rel[rel] = doc
        self.memory_line = 'memory=not-given'
        if opt['memory'] is not None:
            mdir = Path(opt['memory'])
            if not mdir.is_dir():
                self.memory_line = 'memory=no-dir (%s)' % opt['memory']
                self.incomplete.append('the memory directory does not exist')
            else:
                n = 0
                gaps = {}
                for path in self.cr.md_files(mdir, gaps):
                    shown = 'memory/' + path.relative_to(mdir).as_posix()
                    text = self.read(path, shown)
                    if text is None:
                        continue
                    self.corpus.append(Doc(self.cr, shown, text, path))
                    n += 1
                top = mdir.resolve()
                self.memory_line = ('memory=not-counted (%s)' % gaps[top] if top in gaps else 'memory=%d file(s)' % n)
                for p, why in sorted(gaps.items()):
                    self.unread.append(('memory/' + ('' if p == top else p.relative_to(top).as_posix()), why))

    # -- what is left to read -----------------------------------------------------
    DIFF = ('diff', '--no-color', '--no-ext-diff', '--no-textconv', '-M', '--relative')

    def say_rewritten(self, pairs):
        rows, grew, total = [], 0, 0
        uniform, uniform_size = Counter(), 0
        for rel, st, old, new, old_rel in pairs:
            if old is None or new is None:
                continue
            out = self.git.run(*(self.DIFF + ('--text', '-U0', '--inter-hunk-context=0', self.base, '--')
                                 + ((old_rel, rel) if old_rel else (rel,))))
            if out is None:
                continue        # in git_failed:
            hunks = [(int(a), int(n or 1), int(c), int(m or 1)) for a, n, c, m in HUNK.findall(out)]
            found, more = rewritten_blocks(old, new, hunks)
            grew += more
            titles = Counter(t for _, _, t in new.heads)
            raw = new.text.split('\n')
            # The first lines of the sections that still lost a line once the replacement is made again.
            differs = None
            if self.opt['replaced'] and found:
                text = old.text
                for was, now in self.opt['replaced']:
                    text = text.replace(was, now)
                again = Doc(self.cr, old.shown, text)
                differs = {a for _, a, _, _, _ in rewritten_blocks(again, new, line_hunks(again, new))[0]}
                if not differs <= {a for _, a, _, _, _ in found}:
                    differs = None      # the two comparisons disagree on where a line went: list them all
            for title, a, b, minus, plus in found:
                body = '\n'.join(raw[a - 1 if title is None else a:b]) + ('\n' if b < len(raw) else '')
                size = len(body.encode('utf-8'))
                total += size
                if differs is not None and a not in differs:
                    uniform[rel] += 1
                    uniform_size += size
                    continue
                what = '(before the first heading)' if title is None else '§ ' + title
                note = ('; %d headings with this text: Read the file' % titles[title]
                        if title is not None and titles[title] > 1 else '')
                rows.append('rewritten: %s %s (line %d, -%d +%d, %d B%s)' % (rel, what, a, minus, plus, size, note))
        self.say("rewritten=%d section(s), %d B (%d more section(s) only gained lines)" % (len(rows) + sum(uniform.values()), total, grew))
        for r in rows:
            self.say(r)
        if not self.opt['replaced']:
            return
        texts = [(old.text, new.text) for _, _, old, new, _ in pairs if old is not None and new is not None]
        for was, now in self.opt['replaced']:
            before, after = (sum(t[k].count(was) for t in texts) for k in (0, 1))
            self.say('replaced: "%s" -> "%s" (%d in the old text, %d in the new)' % (was, now, before, after))
            if not before:
                self.say('warning: "%s" is not in the old text of a changed *.md file' % was)
        self.say("uniform=%d section(s), %d B (no line lost or changed but by the replacement; a line that was added is in the diff)"
                 % (sum(uniform.values()), uniform_size))
        for rel in sorted(uniform):
            self.say("uniform: %s (%d section(s))" % (rel, uniform[rel]))

    def say_other_changed(self):
        counts = {}
        if not self.zero_commit:
            tok = (self.git.run(*(self.DIFF + ('--numstat', '-z', self.base, '--', '.'))) or '').split('\0')
            i = 0
            while i < len(tok) and tok[i]:
                plus, minus, name = tok[i].split('\t', 2)
                if not name and i + 2 < len(tok):       # a rename: the two names follow
                    name, i = tok[i + 2], i + 2
                counts[name] = 'binary' if plus == '-' else '-%s +%s' % (minus, plus)
                i += 1
        untracked = set(self.untracked) | set(self.untracked_docs)
        rows = []
        for rel, st, _ in self.changed:
            if st == 'D' or rel in untracked or (rel.endswith('.md') and st != 'A'):
                continue
            rows.append('other_changed: %s (%s)' % (rel, ', '.join(
                x for x in ('new' if st == 'A' else '', counts.get(rel, '')) if x) or 'changed'))
        self.say("other_changed=%d file(s)" % len(rows))
        for r in rows:
            self.say(r)
        self.say("untracked=%d file(s)%s" % (len(self.untracked), '' if not self.untracked else
                                             ' (git diff does not show them: Read the ones this session wrote)'))
        for rel in self.untracked[:self.opt['max']]:
            self.say("untracked: %s" % rel)
        if len(self.untracked) > self.opt['max']:
            self.say("untracked_more=%d (raise --max to list them)" % (len(self.untracked) - self.opt['max']))

    # -- searches --------------------------------------------------------------
    def title_hits(self, title, what, owner=None, owner_names=(), skip=None):
        """Lines outside code fences that mention a heading. In the file that
        owns the heading, heading lines and the skip range are left out. A
        longer heading of that file which contains the text is not a mention
        of it."""
        nds = needles(title)
        slug = self.cr.normalize(clean_title(title))
        supers = []
        if owner is not None:
            for _, _, t in owner.heads:
                t = clean_title(t)
                for cand in (t, t.replace('`', '')):
                    if cand not in nds and any(nd in cand for nd in nds) and cand not in supers:
                        supers.append(cand)
        supers.sort(key=len, reverse=True)
        hits = []
        for doc in self.corpus:
            same = owner is not None and doc.path == owner.path
            if not any(nd in doc.text for nd in nds) and not (slug and '](' in doc.text):
                continue
            for n, line in enumerate(doc.lines, 1):
                if n in doc.fenced:
                    continue
                if same and (n in doc.head_lines or (skip and skip[0] <= n <= skip[1])):
                    continue
                probe = line
                for s in supers:
                    probe = probe.replace(s, '')
                hit = any(nd in probe for nd in nds)
                if not hit and slug and '](' in line:
                    for link_path, anchor in self.cr.ANCHOR_LINK.findall(line):
                        if self.cr.normalize(anchor) == slug and Path(link_path).name in owner_names:
                            hit = True
                    if same and any(self.cr.normalize(a) == slug for a in self.cr.BARE_ANCHOR.findall(line)):
                        hit = True
                if hit:
                    hits.append((doc.shown, n, what, line))
        return hits

    def label_hits(self, label, what):
        pat = re.compile(r'§\s*' + re.escape(label.strip()))
        hits = []
        for doc in self.corpus:
            if '§' not in doc.text:
                continue
            for n, line in enumerate(doc.lines, 1):
                if n not in doc.fenced and pat.search(line):
                    hits.append((doc.shown, n, what, line))
        return hits

    def file_hits(self, needle, what, drop=None):
        pat = re.compile(r'(?<![A-Za-z0-9_.-])' + re.escape(needle) + r'(?![A-Za-z0-9_-])')
        hits = []
        for doc in self.corpus:
            if needle not in doc.text:
                continue
            for n, line in enumerate(doc.lines, 1):
                probe = line.replace(drop, '') if drop else line
                if needle in probe and pat.search(probe):
                    hits.append((doc.shown, n, what, line))
        return hits

    def symbol_hits(self, name, what):
        core = r'(?<![0-9A-Za-z_$])' + re.escape(name) + r'(?![0-9A-Za-z_$])'
        pat, call = re.compile(core), re.compile(core + r'\(')
        hits = []
        for doc in self.corpus:
            if name not in doc.text:
                continue
            for n, line in enumerate(doc.lines, 1):
                if name not in line:
                    continue
                if n in doc.fenced:
                    ok = pat.search(line)
                else:
                    ok = call.search(line) or any(pat.search(s) for s in self.cr.INLINE_CODE.findall(line))
                if ok:
                    hits.append((doc.shown, n, what, line))
        return hits

    def gone_symbols(self):
        if self.zero_commit:
            return []
        out = self.git.run('diff', '-U0', '--no-color', '--relative', self.base, '--', *SYMBOL_GLOBS)
        if out is None:
            return []
        removed, added = set(), set()
        rx, in_hunk = None, False
        for l in out.split('\n'):
            if l.startswith('diff --git '):
                rx, in_hunk = None, False
                continue
            if not in_hunk:
                if l.startswith(('--- ', '+++ ')) and not l.endswith('/dev/null'):
                    name = l[4:].strip()
                    rx = next((r for exts, r in SYMBOLS if name.endswith(exts)), rx)
                elif l.startswith('@@'):
                    in_hunk = True
                continue
            if l.startswith('@@') or rx is None or l[:1] not in '+-' or not l:
                continue
            m = rx.match(l[1:])
            if m:
                name = next(g for g in m.groups() if g)
                (removed if l[0] == '-' else added).add(name)
        return sorted(removed - added)

    # -- directions ------------------------------------------------------------
    def run(self):
        opt = self.opt
        self.prepare()
        self.collect_changes()
        self.load_corpus()
        cr = self.cr
        md_changed = [c for c in self.changed if c[0].endswith('.md')]
        doc_changed = [c for c in md_changed if self.is_project_doc(c[0])]

        self.say("[%s]" % TAG)
        self.say("project=%s" % self.root)
        self.say("base=%s" % ("(no commit yet — every file counts as new)" if self.zero_commit else self.base))
        self.say(self.memory_line)
        if opt['excludes']:
            self.say("excluded=%s" % ', '.join(opt['excludes']))
        self.say("changed=%d file(s) (markdown %d, other %d)"
                 % (len(self.changed), len(md_changed), len(self.changed) - len(md_changed)))
        for rel, st, old in self.changed[:opt['max']]:
            self.say("changed: %s %s%s" % (st, rel, ' (was %s)' % old if old else ''))
        if len(self.changed) > opt['max']:
            self.say("changed_more=%d" % (len(self.changed) - opt['max']))
        if not self.changed and not self.zero_commit and opt['base'] is None:
            self.say("note=nothing differs from HEAD. If edits of this session are already committed, they are "
                     "outside this run: pass --base <the commit the session started from>")
        self.say("searched=%d markdown file(s) (tracked *.md, new files under docs/, CLAUDE.md, memory)"
                 % len(self.corpus))

        # Old and new text of each changed Markdown file.
        pairs = []   # (rel, status, old Doc or None, new Doc or None, old_rel)
        for rel, st, old_rel in md_changed:
            # None for a deleted file, and for one that could not be read (it is in self.unread):
            # every direction below skips a pair without a new text.
            new = self.by_rel.get(rel) if st != 'D' else None
            old = None
            if st in ('M', 'R'):
                text = self.old_text(old_rel or rel)
                if text is not None:
                    old = Doc(cr, old_rel or rel, text)
            pairs.append((rel, st, old, new, old_rel))

        self.say_rewritten(pairs)
        self.say_other_changed()

        # ---- d1: the referenced side changed
        gone = []      # printable
        hits1 = []
        n_head = n_label = n_file = n_sym = 0
        for rel, st, old, new, old_rel in pairs:
            if old is None or new is None:
                continue
            names = {Path(rel).name} | ({Path(old_rel).name} if old_rel else set())
            lost = Counter(cr.normalize(t) or clean_title(t) for _, _, t in old.heads)
            lost.subtract(Counter(cr.normalize(t) or clean_title(t) for _, _, t in new.heads))
            for _, _, title in old.heads:
                key = cr.normalize(title) or clean_title(title)
                if lost.get(key, 0) > 0:
                    lost[key] -= 1
                    n_head += 1
                    gone.append('heading "%s" (%s)' % (clean_title(title), rel))
                    hits1 += self.title_hits(title, 'heading "%s"' % clean_title(title), owner=new, owner_names=names)
            # A label is gone when no list item of the file carries it any more
            # (`§ Label` still resolves while one does).
            kept = {cr.normalize(t) for _, t in new.labels} | {cr.normalize(t) for _, _, t in new.heads}
            for _, label in old.labels:
                key = cr.normalize(label)
                if key not in kept:
                    kept.add(key)
                    n_label += 1
                    gone.append('label "%s" (%s; searched as § %s only)' % (label.strip(), rel, label.strip()))
                    hits1 += self.label_hits(label, 'label "%s"' % label.strip())
        names_now = Counter(Path(p).name for p in self.tracked if (self.root / p).exists())
        for rel, st, old_rel in self.changed:
            if st == 'D':
                was, now = rel, None
            elif st == 'R':
                was, now = old_rel, rel
            else:
                continue
            base_name = Path(was).name
            others = names_now.get(base_name, 0) - (1 if now and Path(now).name == base_name else 0)
            needle = was if others > 0 else base_name
            n_file += 1
            gone.append('file %s%s%s' % (was, ' (now %s)' % now if now else '',
                                         '; searched by path: another file is named %s' % base_name
                                         if others > 0 else ''))
            hits1 += self.file_hits(needle, 'file %s' % was, drop=now)
        for name in self.gone_symbols():
            n_sym += 1
            if len(name) < SYMBOL_MIN:
                gone.append('symbol %s (not searched: shorter than %d characters)' % (name, SYMBOL_MIN))
                continue
            gone.append('symbol %s' % name)
            hits1 += self.symbol_hits(name, 'symbol %s' % name)
        hits1 = sorted(set(hits1), key=lambda h: (h[0], h[1], h[2]))
        self.say("gone=%d (headings %d, labels %d, files %d, symbols %d)"
                 % (n_head + n_label + n_file + n_sym, n_head, n_label, n_file, n_sym))
        for g in gone[:opt['max']]:
            self.say("gone: %s" % g)
        if len(gone) > opt['max']:
            self.say("gone_more=%d" % (len(gone) - opt['max']))
        self.direction('d1', hits1, 'nothing was removed or renamed' if not gone
                       else 'no line mentions what is gone')

        # ---- d2: the content went, the heading stayed
        hits2 = []
        for rel, st, old, new, old_rel in pairs:
            if old is None or new is None:
                continue
            names = {Path(rel).name} | ({Path(old_rel).name} if old_rel else set())
            old_sec = {}
            dup = Counter(cr.normalize(t) for t, _, _ in old.sections())
            for title, a, b in old.sections():
                old_sec[cr.normalize(title)] = (title, [l.strip() for l in old.lines[a - 1:b] if l.strip()])
            for title, a, b in new.sections():
                key = cr.normalize(title)
                if not key or key not in old_sec or dup[key] > 1:
                    continue
                old_title, old_body = old_sec[key]
                body = [(n, new.lines[n - 1]) for n in range(a, b + 1) if new.lines[n - 1].strip()]
                now = {l.strip() for _, l in body}
                was = set(old_body)
                struck = title.strip().startswith('~~') and not old_title.strip().startswith('~~')
                pointer = any(n not in new.fenced and l.strip() not in was
                              and cr.ARROW_REF.search(cr.INLINE_CODE.sub('', l)) for n, l in body)
                lost = any(l not in now and not cr.ARROW_REF.search(cr.INLINE_CODE.sub('', l)) for l in old_body)
                if struck:
                    what = 'struck "%s"' % clean_title(title)
                elif pointer and lost:
                    what = 'emptied "%s"' % clean_title(title)
                else:
                    continue
                hits2 += self.title_hits(title, what, owner=new, owner_names=names, skip=(a, b))
        hits2 = sorted(set(hits2), key=lambda h: (h[0], h[1], h[2]))
        self.direction('d2', hits2, 'no section was replaced by a pointer line or struck through, '
                                    'or nothing mentions the ones that were')

        # ---- d3: a heading was swallowed
        hits3, counts = [], []
        for rel, st, old, new, old_rel in pairs:
            if new is None:
                continue
            was = set(old.lines) if old is not None else set()
            if old is not None and len(old.heads) > len(new.heads):
                counts.append("d3_headings: %s %d -> %d (# headings outside code fences)"
                              % (rel, len(old.heads), len(new.heads)))
            for n, line in enumerate(new.lines, 1):
                if n in new.fenced or n in new.head_lines or line in was:
                    continue
                if SWALLOWED.search(cr.INLINE_CODE.sub('', line)):
                    hits3.append((rel, n, 'heading marker inside a line', line))
        self.direction('d3', hits3, 'no added line carries a heading marker in its middle', extra=counts)

        # ---- d4 / d7: kaizen-check-refs.py on the changed project docs
        hits4, hits7 = [], []
        total_line = None
        refs_note = None
        files = [rel for rel, st, _ in doc_changed if st != 'D' and rel in self.by_rel]
        if files:
            cmd = [sys.executable, str(CHECK_REFS), '--project', str(self.root)]
            if opt['knowledge']:
                cmd += ['--knowledge', opt['knowledge']]
            for x in opt['excludes']:
                cmd += ['--exclude', x]
            cmd += files
            try:
                r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                rc = r.returncode
                out = r.stdout.decode('utf-8', 'replace')
                err = r.stderr.decode('utf-8', 'replace')
            except OSError as e:
                rc, out, err = 3, '', str(e)
            old_lines = {}
            for rel, st, old, new, old_rel in pairs:
                old_lines[rel] = set(old.lines) if old is not None else set()
            for l in out.split('\n'):
                l = l.rstrip()
                if l.startswith('total:'):
                    total_line = l
                    continue
                if l.startswith('UNREAD'):
                    self.unread.append((l[len('UNREAD'):].strip(), 'reported by %s' % CHECK_REFS.name))
                    continue
                m = re.match(r'^(MISS|NUM|OK~|OK)\s+(.+?):(\d+)  ', l)
                if not m:
                    continue
                rel, ln = m.group(2), int(m.group(3))
                doc = self.by_rel.get(rel)
                text = doc.lines[ln - 1] if doc is not None and 0 < ln <= len(doc.lines) else None
                (hits7 if text is not None and text in old_lines.get(rel, set()) else hits4).append(l)
            if rc not in (0, 1):
                tail = [x.strip() for x in (err or out).split('\n') if x.strip()]
                refs_note = "%s ended with exit code %d: %s" % (CHECK_REFS.name, rc, tail[-1][:CLIP] if tail else 'no output')
                self.incomplete.append(refs_note)
        if total_line:
            self.say("refs_total=%s" % total_line)
        if not files:
            self.skip_direction('d4', 'not-run', 'no changed file under docs/ and no changed CLAUDE.md')
        elif refs_note and not hits4:
            self.skip_direction('d4', 'not-judged', refs_note)
        else:
            self.direction('d4', hits4, 'no MISS / NUM / OK~ on the lines this change added')

        # ---- d5: a claim was corrected or withdrawn
        search_block = None
        if not opt['terms']:
            self.skip_direction('d5', 'not-run', 'no --term. When this change corrects, withdraws, or narrows a '
                                                 'statement, run again with --term <a word of the old statement>')
        else:
            hits5 = []
            where = {}
            for t in dict.fromkeys(opt['terms']):
                for doc in self.corpus:
                    if t not in doc.text:
                        continue
                    for n, line in enumerate(doc.lines, 1):
                        if t in line:
                            hits5.append((doc.shown, n, 'term "%s"' % t, line))
                            where.setdefault(t, set()).add(doc.shown)
            extra = []
            # The project's own link first: $KAIZEN_KNOWLEDGE_DIR is the parent of every
            # registry, and a search there walks into the registries of other contexts.
            kdir = opt['knowledge']
            if kdir is None and (self.root / 'knowledge').is_dir():
                kdir = str(self.root / 'knowledge')
            if kdir is None:
                kdir = os.environ.get('KAIZEN_KNOWLEDGE_DIR') or None
            k_hits = 0
            if kdir is None or not Path(kdir).is_dir():
                extra.append("d5_knowledge=not-searched (no knowledge directory%s)"
                             % (': %s' % kdir if kdir else ''))
            else:
                try:
                    r = subprocess.run(['bash', str(SEARCH), '--knowledge', str(Path(kdir).resolve()), '--']
                                       + list(dict.fromkeys(opt['terms'])),
                                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
                    rc, search_block = r.returncode, r.stdout.decode('utf-8', 'replace').rstrip('\n')
                except OSError as e:
                    rc, search_block = 2, str(e)
                for l in search_block.split('\n'):
                    m = re.match(r'^\[K\] ".*": ([0-9]+) file', l)
                    if m:
                        k_hits += int(m.group(1))
                if rc in (0, 1):
                    extra.append("d5_knowledge=%d file(s) in the [kaizen-search-knowledge] block below%s"
                                 % (k_hits, ' (status=partial: read its not-scanned: lines)' if rc == 1 else ''))
                else:
                    extra.append("d5_knowledge=not-searched (kaizen-search-knowledge.sh ended with exit code %d; "
                                 "its output is below)" % rc)
                    self.incomplete.append('kaizen-search-knowledge.sh could not search')
            changed_now = {c[0] for c in self.changed}
            if not self.zero_commit:
                for t in dict.fromkeys(opt['terms']):
                    # Only a word whose every hit is in a file this change touched can be new.
                    if not where.get(t) or where[t] - changed_now:
                        continue
                    if self.git.has(self.base, t) is False:
                        extra.append('warning: --term "%s" is not in %s — this change wrote it. Direction 5 needs '
                                     'a word of the old statement (the value or name that was removed); a hit on '
                                     'a new word says nothing about what is left of the old one' % (t, self.base))
            if hits5:
                self.direction('d5', hits5, '', extra=extra)
            elif k_hits:
                self.fired.append('d5')
                self.say("d5=none in the project (knowledge/ has hits)")
                for l in extra:
                    self.say(l)
            else:
                self.direction('d5', [], 'no line carries the word — a zero is not proof: the old statement may '
                                         'be worded differently elsewhere', extra=extra)

        # ---- d6: an open point was settled
        if not opt['pending']:
            self.skip_direction('d6', 'not-run', 'no --pending. When this change settles a point that was open '
                                                 '(a decision was made, something waited for has arrived), run '
                                                 'again with --pending')
        else:
            hits6 = []
            for doc in self.corpus:
                if not self.is_project_doc(doc.shown):
                    continue
                for n, line in enumerate(doc.lines, 1):
                    if n not in doc.fenced and PENDING.search(line):
                        hits6.append((doc.shown, n, 'waiting-state word', line))
            self.direction('d6', hits6, 'no waiting-state word in docs/ and CLAUDE.md')

        # ---- d7: old references of the edited files, and line-number references
        tracked_set = set(self.tracked)
        by_name = {}
        for p in self.tracked:
            by_name.setdefault(Path(p).name, []).append(p)
        changed_now = {c[0]: c[1] for c in self.changed}
        gone_files = {c[0] for c in self.changed if c[1] == 'D'} | {c[2] for c in self.changed if c[2]}
        edited = {rel for rel, st, _ in doc_changed if st != 'D'}
        code_changed = any(not c[0].endswith('.md') for c in self.changed)
        line_hits, unresolved, checked = [], 0, 0
        line_count = {}
        for doc in self.corpus:
            if not self.is_project_doc(doc.shown) or (doc.shown not in edited and not code_changed):
                continue
            for n, line in enumerate(doc.lines, 1):
                if n in doc.fenced or ('.' not in line):
                    continue
                for m in LINE_REF.finditer(line):
                    written, ln = m.group(1), int(m.group(2))
                    if written.startswith('//') or line[:m.start()].endswith('//'):
                        continue    # a host and a port
                    target = None
                    for cand in (written.lstrip('./') if written.startswith('./') else written,
                                 os.path.normpath(os.path.join(os.path.dirname(doc.shown), written)).replace(os.sep, '/')):
                        if cand in tracked_set or (self.root / cand).is_file():
                            target = cand
                            break
                    if target is None:
                        cands = [p for p in by_name.get(Path(written).name, [])
                                 if p == written or p.endswith('/' + written.lstrip('./'))]
                        if len(cands) == 1:
                            target = cands[0]
                    what = '%s:%d' % (written, ln)
                    if target is None or not (self.root / target).is_file():
                        was_gone = [g for g in gone_files if g == written or Path(g).name == Path(written).name]
                        if was_gone:
                            line_hits.append((doc.shown, n, what, 'the file was removed or renamed by this change — ' + line))
                        elif doc.shown in edited:
                            unresolved += 1
                        continue
                    if target in changed_now:
                        line_hits.append((doc.shown, n, what, 'the target changed in this run, so the line may have '
                                                               'moved — ' + line))
                        continue
                    if doc.shown not in edited:
                        continue
                    if target not in line_count:
                        try:
                            with open(str(self.root / target), 'rb') as fh:
                                data = fh.read()
                            line_count[target] = data.count(b'\n') + (1 if data and not data.endswith(b'\n') else 0)
                        except OSError as e:
                            self.unread.append((target, type(e).__name__))
                            line_count[target] = None
                    total = line_count[target]
                    if total is None:
                        continue
                    checked += 1
                    if ln > total:
                        line_hits.append((doc.shown, n, what, 'beyond the end of %s (%d lines) — %s' % (target, total, line)))
        extra7 = []
        if edited:
            extra7.append("d7_line_refs=%d checked and in range, %d not judged (no such file in the project)"
                          % (checked - sum(1 for h in line_hits if 'beyond the end' in h[3]), unresolved))
        if not files and not line_hits and not code_changed:
            self.skip_direction('d7', 'not-run', 'no changed file under docs/ and no changed CLAUDE.md')
        elif refs_note and not hits7 and not line_hits:
            self.skip_direction('d7', 'not-judged', refs_note)
        else:
            self.direction('d7', hits7 + line_hits,
                           'no MISS / NUM / OK~ on the lines that were already there, and no line-number '
                           'reference to a missing, shorter, or changed file', extra=extra7)

        # ---- result
        for shown, why in self.unread:
            self.say("unread: %s (%s)" % (shown, why))
        for f in self.git.failures:
            self.say("git_failed: %s" % f)
        if self.unread:
            self.incomplete.append('%d file(s) could not be read' % len(self.unread))
        if self.git.failures:
            self.incomplete.append('%d git command(s) failed' % len(self.git.failures))
        self.say("fired=%s" % (','.join(self.fired) if self.fired else 'none'))
        if self.not_judged:
            self.say("not_judged=%s" % ','.join(self.not_judged))
        if self.incomplete:
            self.say("incomplete=%s" % '; '.join(self.incomplete))
        if self.fired:
            self.say("next=classify each hit before editing anything (how: %s)" % RULES)
        status = 'incomplete' if self.incomplete else 'hits' if self.fired else 'clean'
        self.say("status=%s" % status)
        if search_block is not None:
            self.say()
            self.say(search_block)
        return 2 if self.incomplete else 1 if self.fired else 0


def main(argv):
    try:
        return Run(parse_args(argv)).run()
    except Stop as s:
        for line in s.lines:
            if s.stderr:
                print("Error: " + line, file=sys.stderr)
            else:
                print(line)
        if s.stderr:
            print("Usage: kaizen-ref-grep.py --project <root> [--base <git-ref>] [--term <word>]... "
                  "[--memory <dir>] [--knowledge <dir>] [--exclude <name>]... "
                  "[--replaced <old> <new>]... [--pending] [--max <N>]  "
                  "(--help for the details)", file=sys.stderr)
        return s.code


def run(argv):
    """An uncaught exception would exit 1, the same value as "hits found"."""
    try:
        return main(argv)
    except Exception as e:  # noqa: BLE001 - last-resort guard
        import traceback
        traceback.print_exc()
        print("error=crashed with %s: %s — the output above is partial" % (type(e).__name__, str(e)[:CLIP]))
        print("status=incomplete")
        return 2


if __name__ == '__main__':
    sys.exit(run(sys.argv[1:]))
