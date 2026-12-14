#!/usr/bin/env python3
"""kaizen-split-section.py — move sections of a Markdown file into a new file, verbatim.

Splitting a file by hand loses text without an error: a paragraph is left
behind or copied twice, a reference to the old place keeps resolving because
the file is still there, and the reverse-lookup rows of an INDEX go on
pointing at a heading that is now empty. This script moves whole heading
blocks, proves that nothing but the heading level changed, leaves a heading
stub at the old place so that existing references still resolve, and repoints
the references of the files it is given.

Usage:
  kaizen-split-section.py --src <file> --dst <new file> --title <H1 text>
                          --heading <name> [--heading <name>]...
                          [--stub-section <name>] [--index <file>]...
                          [--date YYYY-MM-DD] [--apply]

  --src           the file that is too large (the parent).
  --dst           the file to create. It must not exist; its directory must.
                  The name has to be one the reference checker can read
                  (letters, digits, - and _, ending in .md).
  --title         text of the H1 line of the new file.
  --heading       text of a heading in --src, without the # marks: the whole
                  text, compared as a fixed string. Its block runs from the
                  heading line to the line before the next heading of the same
                  or a higher level, subheadings included. A `#` line inside a
                  code fence is not a heading. Repeatable; blocks keep the
                  order they have in the parent.
  --stub-section  collect the stubs under one H2 with this name at the end of
                  the parent, instead of leaving each at its old place. The
                  section is created when it is not there; a second split
                  with the same name adds to it.
  --index         a file whose references are repointed from the parent to the
                  new file (the reverse-lookup table of an INDEX.md; any other
                  Markdown file works by the same rules). Repeatable.
  --date          the date written into the stubs. Default: today.
  --apply         write. Without it nothing is written (dry run): every check
                  runs in memory and the plan is printed.

What is written:
  new file    `# <title>`, a blank line, the blocks. The shallowest moved
              heading becomes H2 and its subheadings follow by the same
              amount; no other character changes. Blocks are separated by one
              blank line. A `---` rule that closes a block stays in the parent:
              it separates the parent's sections, not the text that moved.
  parent      default: the heading line stays, and its text is replaced by
              one pointer line (a heading stub):
                  → [NEW.md § <heading>](./NEW.md#<anchor>) (<date>)
              `X.md § <heading>` and `X.md#<anchor>` keep resolving, and the
              reference checker lists whoever still lands on the stub.
              With --stub-section the block is removed and its stub is
              written under the H2 at the end (an H2 becomes an H3 there).
              A footer line (**Last updated** / **最終更新**) stays last.
  --index     in a link `[text](path#anchor)` the path and the anchor; in a
              link without an anchor whose text is `X.md § <heading>`, and in
              a code-span reference `path/X.md § <heading>`, the path. The
              words of a label and every other cell of the row are not
              touched. A row is found by what it points at: the parent, and a
              moved heading or one of its subheadings.

The check (always, before anything is written; with --apply once more on
what was read back from the disk):
  round trip  the parent as it will be, together with the new file, gives
              back the original, byte for byte: stubs out, heading levels
              restored, blocks put back where they stood. Blank lines and
              `---` rules that were dropped with a block are the only lines
              taken from the plan instead of the two files, and they are
              checked to be nothing else.
  references  every rewritten line of an --index file goes back to its
              original by the inverse replacement, and no reference to
              "parent + moved heading" is left in a form the script could not
              rewrite.
If a check fails, nothing is written.

Printed as well (warnings; nothing is rewritten for them):
  crossing=   references that change direction with the split — the moved
              text naming the parent for a section that came along, the moved
              text and the remaining text pointing at each other with a bare
              `§ Heading` or `(#anchor)`, relative links in text that moved to
              another directory.
  unstubbed=  subheadings of a moved block. Only the headings given with
              --heading get a stub; a reference to one of their subheadings
              is broken after the split, and the reference check reports it.

Not done here: the row of the new file in an INDEX file list, references from
files that were not given as --index (run the reference check afterwards:
kaizen-check-knowledge.sh --links-only lists what resolves to a stub), moving
anything smaller than a heading block.

Output: a [kaizen-split-section] block; status= is its second line.
Exit: 0 = planned (dry run) or written and verified
      1 = refused: a check failed (nothing was written)
      2 = incomplete: something was written and the check on the files read
          back did not pass, or writing failed half way (the block says what
          was written); also when the script stopped on an unexpected error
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
from pathlib import Path

sys.dont_write_bytecode = True
for _stream in ('stdout', 'stderr'):
    if hasattr(getattr(sys, _stream), 'reconfigure'):
        getattr(sys, _stream).reconfigure(encoding='utf-8', newline='\n')

CHECK_REFS = Path(__file__).resolve().parent / 'kaizen-check-refs.py'
NAME = 'kaizen-split-section'
# [text](href): the text has no `]`, the href no blank and no `)`.
MD_LINK = re.compile(r'\[([^\]]*)\]\(([^)\s]*)\)')
BARE_SECTION = re.compile(r'§\s*')
SEGMENT_END = re.compile(r'[`」』）)\]、。,;；]')
MIN_PREFIX_KEY = 6
TMP_SUFFIX = '.kaizen-split.tmp'


class Refuse(Exception):
    """A check failed; nothing has been written (exit 1)."""


class BadInput(Exception):
    """Arguments or input files do not fit (exit 3)."""


def load_check_refs():
    """Fences, headings, the normalization of a heading and the footer line
    are read by kaizen-check-refs.py; this script borrows them so that what
    it moves and what the checker later resolves are cut by the same rules."""
    spec = importlib.util.spec_from_file_location('kaizen_check_refs', str(CHECK_REFS))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


CR = None


def bare(line):
    return line.rstrip('\r')


def blank(line):
    return line.strip() == ''


def is_rule(line):
    return line.strip() == '---'


def headings_of(lines):
    """[(index, level, text)] of the # headings outside code fences."""
    out = []
    state = None
    for i, line in enumerate(lines):
        state, is_fence = CR.fence_update(bare(line), state)
        if is_fence or state is not None:
            continue
        m = CR.HEADING.match(bare(line))
        if m:
            out.append((i, len(m.group(1)), m.group(2)))
    return out


def fence_after(lines):
    state = None
    for line in lines:
        state, _ = CR.fence_update(bare(line), state)
    return state


def footer_start(lines):
    """Index where the footer of a file begins: the footer line
    (**Last updated** / **最終更新**) when it is the last non-blank line,
    together with a `---` rule right above it. len(lines) minus the trailing
    blank lines when there is no footer."""
    j = len(lines)
    while j > 0 and blank(lines[j - 1]):
        j -= 1
    if j == 0 or not CR.FOOTER.match(lines[j - 1].strip()):
        return j
    j -= 1
    k = j
    while k > 0 and blank(lines[k - 1]):
        k -= 1
    if k > 0 and is_rule(lines[k - 1]) and fence_after(lines[:k - 1]) is None:
        return k - 1
    return j


def shift_heading(line, by):
    """The heading line with `by` fewer # marks (more, when negative)."""
    m = re.match(r'^(#{1,6})', line)
    return '#' * (len(m.group(1)) - by) + line[len(m.group(1)):]


def shift_block(block, by):
    """Shift every heading of a block (outside fences) by `by` levels."""
    out = []
    state = None
    for line in block:
        state, is_fence = CR.fence_update(bare(line), state)
        if not is_fence and state is None and CR.HEADING.match(bare(line)):
            out.append(shift_heading(line, by))
        else:
            out.append(line)
    return out


class Block:
    """One moved heading block. Indexes are line indexes of the original."""

    def __init__(self, lines, start, end, level, text):
        self.start, self.end, self.level, self.text = start, end, level, text
        # The text that moves: up to the last line that is neither blank nor
        # a closing `---` rule.
        j = end
        while j > start + 1 and blank(lines[j - 1]):
            j -= 1
        if j > start + 1 and is_rule(lines[j - 1]) and fence_after(lines[start:j - 1]) is None:
            j -= 1
            while j > start + 1 and blank(lines[j - 1]):
                j -= 1
        self.content_end = j
        self.carried = lines[start:j]
        self.tail = lines[j:end]


def find_blocks(lines, names):
    heads = headings_of(lines)
    limit = footer_start(lines)
    blocks = []
    for name in names:
        hits = [(i, lv, t) for i, lv, t in heads if t.strip() == name.strip()]
        if not hits:
            raise BadInput('heading not found in --src: %s' % name)
        if len(hits) > 1:
            raise BadInput('heading matches %d lines (%s): %s — make it unique first'
                           % (len(hits), ', '.join('L%d' % (i + 1) for i, _, _ in hits), name))
        start, level, text = hits[0]
        if level == 1:
            raise BadInput('an H1 block is the whole file (use git mv to rename a file): %s' % name)
        end = limit
        for i, lv, _ in heads:
            if i > start and lv <= level:
                end = min(i, limit)
                break
        if start >= limit:
            raise BadInput('heading stands after the footer line: %s' % name)
        b = Block(lines, start, end, level, text)
        body = [l.strip() for l in b.carried[1:] if not blank(l)]
        if not body:
            raise BadInput('section has no text to move: %s' % name)
        if len(body) == 1 and CR.POINTER.match(body[0]) and '.md' in body[0]:
            raise BadInput('section is already a heading stub: %s' % name)
        if fence_after(b.carried) is not None:
            raise BadInput('code fence is not closed inside the section: %s' % name)
        if any(not blank(l) and not is_rule(l) for l in b.tail):
            raise BadInput('unexpected text after the section body: %s' % name)
        blocks.append(b)
    blocks.sort(key=lambda b: b.start)
    for a, b in zip(blocks, blocks[1:]):
        if b.start < a.end:
            raise BadInput('sections overlap (do not name a heading and one of its subheadings): '
                           '%s / %s' % (a.text, b.text))
    return blocks


def rel_href(from_dir, to_file):
    rel = os.path.relpath(to_file, from_dir).replace(os.sep, '/')
    return rel if rel.startswith('../') else './' + rel


class Plan:
    """Everything that is decided before a byte is written."""

    def __init__(self, original, blocks, title, src_real, dst_real, stub_section, date):
        self.original = original
        self.lines = original.split('\n')
        self.cr = '\r' if '\r\n' in original else ''
        self.blocks = blocks
        self.shift = min(b.level for b in blocks) - 2
        self.stub_section = stub_section
        self.href = rel_href(os.path.dirname(src_real), dst_real)
        self.label = self.href[2:] if self.href.startswith('./') else self.href
        self.date = date
        self.header = ['# %s%s' % (title, self.cr), self.cr]
        self.dst_lines = self._build_dst()
        # Anchors in the new file, counted the way GitHub does: a heading whose
        # text is already taken (by the title, usually) gets -1, -2, …
        self.slugs = []      # (level, text, anchor) of every heading below the title
        self.anchor = {}     # normalized text -> anchor of its first moved heading
        seen = {}
        for i, lv, text in headings_of(self.dst_lines):
            key = CR.normalize(text)
            n = seen.get(key, 0)
            seen[key] = n + 1
            if i >= len(self.header):
                slug = key if n == 0 else '%s-%d' % (key, n)
                self.slugs.append((lv, text, slug))
                self.anchor.setdefault(key, slug)
        self.new_src, self.inserted = self._build_src()

    def pointer(self, text):
        anchor = self.anchor[CR.normalize(text)]
        shown = self.label if ('[' in text or ']' in text) else '%s § %s' % (self.label, text)
        return '→ [%s](%s#%s) (%s)%s' % (shown, self.href, anchor, self.date, self.cr)

    def _build_dst(self):
        out = list(self.header)
        for k, b in enumerate(self.blocks):
            if k:
                out.append(self.cr)
            out.extend(shift_block(b.carried, self.shift))
        out.append('')
        return out

    def _build_src(self):
        lines, new, inserted = self.lines, [], set()

        def insert(items):
            inserted.update(range(len(new), len(new) + len(items)))
            new.extend(items)

        cursor = 0
        for b in self.blocks:
            new.extend(lines[cursor:b.start])
            if self.stub_section:
                cursor = b.end
                continue
            new.append(lines[b.start])
            stub = [self.cr, self.pointer(b.text)]
            # A pointer line right above a `---` rule would be read as a heading.
            if b.content_end < len(lines) and not blank(lines[b.content_end]):
                stub.append(self.cr)
            insert(stub)
            cursor = b.content_end
        new.extend(lines[cursor:])
        if self.stub_section:
            self._gather_stubs(new, inserted)
        return new, inserted

    def _gather_stubs(self, new, inserted):
        name = self.stub_section
        h2 = [(i, t) for i, lv, t in headings_of(new) if lv == 2]
        self.stub_created = not any(t.strip() == name for _, t in h2)
        if not self.stub_created and h2[-1][1].strip() != name:
            raise BadInput('"## %s" is not the last H2 of --src: the stubs would land in another section' % name)
        at = footer_start(new)
        while at > 0 and blank(new[at - 1]):
            at -= 1
        stubs = []
        if at > 0:
            stubs.append(self.cr)
        if self.stub_created:
            # A parent that separates its H2 sections with a rule gets one
            # before the new H2 as well, unless one already stands there.
            if self._rules_between_h2() and not (at > 0 and is_rule(new[at - 1])):
                stubs += ['---' + self.cr, self.cr]
            stubs += ['## %s%s' % (name, self.cr), self.cr]
        for k, b in enumerate(self.blocks):
            if k:
                stubs.append(self.cr)
            stubs += ['%s %s%s' % ('#' * max(b.level, 3), b.text, self.cr), self.cr, self.pointer(b.text)]
        if at < len(new) and not blank(new[at]):
            stubs.append(self.cr)
        if at == len(new):
            # The file had no final newline; the last stub line ends it as before.
            stubs[-1] = stubs[-1].rstrip('\r')
        shifted = {i + len(stubs) if i >= at else i for i in inserted}
        inserted.clear()
        inserted.update(shifted)
        new[at:at] = stubs
        inserted.update(range(at, at + len(stubs)))

    def _rules_between_h2(self):
        for i, lv, _ in headings_of(self.lines):
            k = i
            while k > 0 and blank(self.lines[k - 1]):
                k -= 1
            if lv == 2 and k > 0 and is_rule(self.lines[k - 1]):
                return True
        return False

    def src_text(self):
        return '\n'.join(self.new_src)

    def dst_text(self):
        return '\n'.join(self.dst_lines)


def restore(plan, src_text, dst_text):
    """The original, rebuilt from the two files. Only the positions, the
    lengths and the dropped blank / rule lines come from the plan."""
    src = src_text.split('\n')
    dst = dst_text.split('\n')
    if dst[:len(plan.header)] != plan.header or dst[-1:] != ['']:
        raise Refuse('the new file does not start with the title line or does not end with a newline')
    body = dst[len(plan.header):-1]
    carried = []
    off = 0
    for k, b in enumerate(plan.blocks):
        if k:
            if off >= len(body) or not blank(body[off]):
                raise Refuse('the new file has no blank line between two moved sections')
            off += 1
        n = len(b.carried)
        carried.append(shift_block(body[off:off + n], -plan.shift))
        off += n
    if off != len(body):
        raise Refuse('the new file holds %d line(s) that are not part of a moved section' % (len(body) - off))
    for b in plan.blocks:
        if any(not blank(l) and not is_rule(l) for l in b.tail) or sum(1 for l in b.tail if is_rule(l)) > 1:
            raise Refuse('a line other than a blank line or one closing rule would be dropped: %s' % b.text)
    kept = [l for i, l in enumerate(src) if i not in plan.inserted]
    out = []
    cursor = 0   # index into kept
    gone = 0     # lines of the original that are not in kept so far
    for b, block in zip(plan.blocks, carried):
        at = b.start - gone
        out.extend(kept[cursor:at])
        if plan.stub_section:
            out.extend(block + b.tail)
            cursor = at
            gone += b.end - b.start
        else:
            if at >= len(kept) or kept[at] != block[0]:
                raise Refuse('the heading left in the parent is not the heading of the moved section: %s' % b.text)
            out.extend(block)
            cursor = at + 1
            gone += b.content_end - b.start - 1
    out.extend(kept[cursor:])
    return '\n'.join(out)


def verify(plan, src_text, dst_text, where):
    try:
        rebuilt = restore(plan, src_text, dst_text)
    except Refuse as e:
        raise Refuse('round trip (%s): %s' % (where, e))
    if rebuilt.encode('utf-8') != plan.original.encode('utf-8'):
        a, b = rebuilt.split('\n'), plan.original.split('\n')
        n = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
        raise Refuse('round trip (%s): the parent and the new file do not give back the original '
                     '(first difference at line %d of the original)' % (where, n + 1))


# ---------------------------------------------------------------------------
# --index: repoint references from the parent to the new file
# ---------------------------------------------------------------------------
class Repointer:
    def __init__(self, src_real, dst_real, moved_keys, kept_keys, anchor_of):
        self.src, self.dst = src_real, dst_real
        self.anchor_of = anchor_of
        self.src_name = os.path.basename(src_real)
        self.moved, self.kept = moved_keys, kept_keys
        self.path_re = re.compile(CR.PATH_PART)

    def style(self, prefix, filename, base_dir):
        """How a written path names the parent: 'rel' (relative to the
        referring file), 'name' (file name alone, found by name), 'root'
        (from a directory above), or None when it is another file."""
        if filename != self.src_name:
            return None
        if prefix == '' or prefix.startswith(('./', '../')):
            here = os.path.join(base_dir, prefix + filename)
            if os.path.realpath(here) == self.src:
                return 'rel'
            if prefix == '' and not os.path.exists(here):
                return 'name'
            return None
        written = prefix + filename
        if written.startswith('knowledge/'):
            written = written[len('knowledge/'):]
        return 'root' if self.src.endswith('/' + written) else None

    def new_path(self, style, prefix, filename, base_dir):
        if style == 'name':
            return os.path.basename(self.dst)
        if style == 'rel':
            rel = os.path.relpath(self.dst, base_dir).replace(os.sep, '/')
            return './' + rel if prefix.startswith('./') and not rel.startswith('../') else rel
        written = prefix + filename
        lead = 'knowledge/' if written.startswith('knowledge/') else ''
        root = self.src[:len(self.src) - len(written[len(lead):])]
        return lead + os.path.relpath(self.dst, root).replace(os.sep, '/')

    def label_key(self, text, keys):
        """The heading a link text names after its `§`, when it is one of keys."""
        if '§' not in text:
            return None
        _, _, variants = CR.section_variants(text.partition('§')[2].strip().strip('`'))
        return next((CR.normalize(v) for v in variants if CR.normalize(v) in keys), None)

    def link_target(self, m, base_dir):
        """(style, prefix, filename, anchor) when the link points at the parent."""
        path, _, anchor = m.group(2).partition('#')
        pm = self.path_re.fullmatch(path)
        if not pm:
            return None
        style = self.style(pm.group(1), pm.group(2), base_dir)
        return (style, pm.group(1), pm.group(2), anchor) if style else None

    def rewrite_line(self, line, base_dir):
        """(new line, [(old segment, new segment)])."""
        segs = []
        name_in_text = re.compile(r'((?:\.\.?/)*(?:[A-Za-z0-9_.-]+/)*)' + re.escape(self.src_name) + r'(?=\s*§)')

        def sub_link(m):
            hit = self.link_target(m, base_dir)
            if not hit:
                return m.group(0)
            style, prefix, filename, anchor = hit
            key = CR.normalize(anchor) if anchor else self.label_key(m.group(1), self.moved)
            if key not in self.moved:
                return m.group(0)
            href = self.new_path(style, prefix, filename, base_dir) + ('#' + self.anchor_of.get(key, key) if anchor else '')

            def sub_text(tm):
                tstyle = self.style(tm.group(1), self.src_name, base_dir)
                return self.new_path(tstyle, tm.group(1), self.src_name, base_dir) if tstyle else tm.group(0)

            new = '[%s](%s)' % (name_in_text.sub(sub_text, m.group(1), count=1), href)
            segs.append((m.group(0), new))
            return new

        out = MD_LINK.sub(sub_link, line)
        spans = [(m.start(), m.end()) for m in MD_LINK.finditer(out)]

        def sub_ref(m):
            prefix, filename, section = m.groups()
            if any(s <= m.start() < e for s, e in spans):
                return m.group(0)   # the text of a link: its href decides
            style = self.style(prefix, filename, base_dir)
            _, _, variants = CR.section_variants(section)
            if style is None or not any(CR.normalize(v) in self.moved for v in variants):
                return m.group(0)
            new = '`' + self.new_path(style, prefix, filename, base_dir) + m.group(0)[1 + len(prefix) + len(filename):]
            segs.append((m.group(0), new))
            return new

        return CR.TEXT_REF.sub(sub_ref, out), segs

    def pointing_at(self, line, base_dir, keys):
        """Segments of a line that name the parent together with a heading of keys."""
        out = []
        spans = []
        for m in MD_LINK.finditer(line):
            spans.append((m.start(), m.end()))
            hit = self.link_target(m, base_dir)
            if not hit:
                continue
            key = CR.normalize(hit[3]) if hit[3] else self.label_key(m.group(1), keys)
            if key in keys:
                out.append(m.group(0))
        for m in CR.TEXT_REF.finditer(line):
            prefix, filename, section = m.groups()
            if any(s <= m.start() < e for s, e in spans):
                continue
            _, _, variants = CR.section_variants(section)
            if self.style(prefix, filename, base_dir) and any(CR.normalize(v) in keys for v in variants):
                out.append(m.group(0))
        return out

    def unmatched_labels(self, line, base_dir):
        """Links to the parent without an anchor whose `§` label is no heading
        of the parent at all: nobody can tell whether they meant a moved one."""
        out = []
        for m in MD_LINK.finditer(line):
            hit = self.link_target(m, base_dir)
            if hit and not hit[3] and '§' in m.group(1):
                if self.label_key(m.group(1), {**self.moved, **self.kept}) is None:
                    out.append(m.group(0))
        return out

    def rewrite_file(self, path):
        """(original text, new text, changes, unmatched) for one --index file."""
        real = os.path.realpath(path)
        with open(real, 'rb') as f:
            original = f.read().decode('utf-8')
        base_dir = os.path.dirname(real)
        new_lines, changes, unmatched = [], [], []
        state = None
        for i, line in enumerate(original.split('\n')):
            state, is_fence = CR.fence_update(bare(line), state)
            if is_fence or state is not None:
                new_lines.append(line)
                continue
            new, segs = self.rewrite_line(line, base_dir)
            back = new
            for old_seg, new_seg in reversed(segs):
                back = back.replace(new_seg, old_seg, 1)
            if back != line:
                raise Refuse('%s L%d: the inverse replacement does not give back the line' % (path, i + 1))
            changes += [(i + 1, o, n) for o, n in segs]
            left = self.pointing_at(new, base_dir, self.moved)
            if left:
                raise Refuse('%s L%d: still points at the parent for a moved section, in a form that '
                             'could not be rewritten: %s' % (path, i + 1, ' / '.join(left)))
            unmatched += [(i + 1, seg) for seg in self.unmatched_labels(new, base_dir)]
            new_lines.append(new)
        return original, '\n'.join(new_lines), changes, unmatched


# ---------------------------------------------------------------------------
# references that change direction with the split (warnings)
# ---------------------------------------------------------------------------
def bare_hits(line, keys):
    """Bare `§ Heading` (no file name in front) and `(#anchor)` that name a heading of keys."""
    out = []
    spans = [(m.start(), m.end()) for m in CR.TEXT_REF.finditer(line)]
    spans += [(m.start(), m.end()) for m in MD_LINK.finditer(line)]
    for m in BARE_SECTION.finditer(line):
        if any(s <= m.start() < e for s, e in spans):
            continue
        before = line[:m.start()].rstrip().rstrip('`')
        if before.endswith('.md'):
            continue
        rest = line[m.end():]
        whole = CR.normalize(rest)
        segment = CR.normalize(SEGMENT_END.split(rest.lstrip('`'))[0])
        hit = keys.get(segment)
        if hit is None:
            cands = [k for k in keys if len(k) >= MIN_PREFIX_KEY and whole.startswith(k)]
            hit = keys[max(cands, key=len)] if cands else None
        if hit is not None:
            out.append((hit, line[m.start():m.start() + 60].strip()))
    for anchor in CR.BARE_ANCHOR.findall(line):
        if CR.normalize(anchor) in keys:
            out.append((keys[CR.normalize(anchor)], '(#%s)' % anchor))
    return out


def crossings(plan, rp, src_real, dst_real):
    out = []
    src_dir, dst_dir = os.path.dirname(src_real), os.path.dirname(dst_real)
    state = None
    for i, line in enumerate(plan.dst_lines):
        state, is_fence = CR.fence_update(bare(line), state)
        if is_fence or state is not None or i < len(plan.header):
            continue
        for seg in rp.pointing_at(line, src_dir, rp.moved):
            out.append('new file L%d: names the parent for a section that moved with it — point it at this file: %s'
                       % (i + 1, seg))
        for text, seg in bare_hits(line, rp.kept):
            out.append('new file L%d: "%s" stayed in the parent — write the parent\'s path: %s' % (i + 1, text, seg))
        if src_dir != dst_dir:
            for m in MD_LINK.finditer(line):
                href = m.group(2)
                if href and not href.startswith(('#', '/')) and ':' not in href:
                    out.append('new file L%d: relative link is now resolved from another directory: %s'
                               % (i + 1, m.group(0)))
    state = None
    for i, line in enumerate(plan.new_src):
        state, is_fence = CR.fence_update(bare(line), state)
        if is_fence or state is not None or i in plan.inserted:
            continue
        for text, seg in bare_hits(line, rp.moved):
            out.append('parent L%d: "%s" moved — write the new file\'s path: %s' % (i + 1, text, seg))
        for seg in rp.pointing_at(line, src_dir, rp.moved):
            out.append('parent L%d: names itself for a section that moved — point it at the new file: %s'
                       % (i + 1, seg))
    return out


# ---------------------------------------------------------------------------
def write_new(path, text):
    with open(path, 'xb') as f:
        f.write(text.encode('utf-8'))


def write_over(path, text):
    """Replace a file through a temporary file beside it, keeping its mode."""
    tmp = path + TMP_SUFFIX
    with open(tmp, 'xb') as f:
        f.write(text.encode('utf-8'))
    shutil.copymode(path, tmp)
    os.replace(tmp, path)


def read_back(path):
    with open(path, 'rb') as f:
        return f.read().decode('utf-8')


def parse_args(argv):
    ap = argparse.ArgumentParser(prog=NAME + '.py', add_help=True,
                                 description='Move sections of a Markdown file into a new file, verbatim.')
    ap.add_argument('--src', required=True)
    ap.add_argument('--dst', required=True)
    ap.add_argument('--title', required=True)
    ap.add_argument('--heading', action='append', default=[], required=True)
    ap.add_argument('--stub-section')
    ap.add_argument('--index', action='append', default=[])
    ap.add_argument('--date', default=datetime.date.today().isoformat())
    ap.add_argument('--apply', action='store_true')
    try:
        return ap.parse_args(argv)
    except SystemExit as e:
        sys.exit(0 if e.code == 0 else 3)


def run(args, out):
    global CR
    if not CHECK_REFS.is_file():
        raise BadInput('kaizen-check-refs.py not found next to this script')
    CR = load_check_refs()
    try:
        datetime.date.fromisoformat(args.date)
    except ValueError:
        raise BadInput('--date is not YYYY-MM-DD: %s' % args.date)
    if not os.path.isfile(args.src):
        raise BadInput('--src does not exist: %s' % args.src)
    if os.path.lexists(args.dst):
        raise BadInput('--dst already exists (nothing is overwritten): %s' % args.dst)
    dst_dir = os.path.dirname(os.path.abspath(args.dst))
    if not os.path.isdir(dst_dir):
        raise BadInput('the directory of --dst does not exist: %s' % dst_dir)
    if not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_-]*\.md', os.path.basename(args.dst)):
        raise BadInput('--dst needs a name the reference checker can read '
                       '(letters, digits, - and _, ending in .md): %s' % os.path.basename(args.dst))
    if not args.title.strip() or '\n' in args.title:
        raise BadInput('--title must be one line of text')
    if args.stub_section is not None and (not args.stub_section.strip() or '\n' in args.stub_section):
        raise BadInput('--stub-section must be one line of text')
    # Real paths: knowledge/ is a symlink in a project, and a reference is
    # resolved to the same file whichever way the path was written.
    src_real = os.path.realpath(args.src)
    dst_real = os.path.join(os.path.realpath(dst_dir), os.path.basename(args.dst))
    if os.path.basename(src_real) == os.path.basename(dst_real):
        raise BadInput('--dst has the name of --src: a reference by file name could not tell them apart')
    index_reals = []
    for ix in args.index:
        if not os.path.isfile(ix):
            raise BadInput('--index does not exist: %s' % ix)
        if os.path.realpath(ix) in (src_real, dst_real):
            raise BadInput('--index cannot be the parent or the new file: %s' % ix)
        index_reals.append(os.path.realpath(ix))
    for real in [src_real] + index_reals:
        if os.path.lexists(real + TMP_SUFFIX):
            raise BadInput('a temporary file of an earlier run is in the way (look at it, then remove it): %s'
                           % (real + TMP_SUFFIX))
    try:
        original = read_back(src_real)
    except (OSError, UnicodeDecodeError) as e:
        raise BadInput('cannot read --src: %s' % type(e).__name__)

    lines = original.split('\n')
    blocks = find_blocks(lines, args.heading)
    plan = Plan(original, blocks, args.title.strip(), src_real, dst_real,
                args.stub_section.strip() if args.stub_section else None, args.date)

    # Keys: the headings that move (subheadings included) and those that stay.
    moved_keys, kept_keys = {}, {}
    removed = set()
    for b in blocks:
        removed.update(range(b.start, b.end))
    for i, _, text in headings_of(lines):
        (moved_keys if i in removed else kept_keys).setdefault(CR.normalize(text), text)
    given_keys = [CR.normalize(b.text) for b in blocks]
    for b in blocks:
        if given_keys.count(CR.normalize(b.text)) > 1:
            raise BadInput('two of the headings given normalize to the same text, so their stubs would '
                           'point at one anchor: %s' % b.text)
    if args.index:
        clash = [t for k, t in moved_keys.items() if k in kept_keys]
        if clash:
            raise BadInput('a moved heading and a heading that stays normalize to the same text, so a '
                           'reference cannot be told apart: %s — repoint by hand, without --index' % clash[0])

    verify(plan, plan.src_text(), plan.dst_text(), 'plan')
    rp = Repointer(src_real, dst_real, moved_keys, kept_keys, plan.anchor)
    index_results = []
    for given, real in zip(args.index, index_reals):
        try:
            index_results.append((given, real) + rp.rewrite_file(real))
        except (OSError, UnicodeDecodeError) as e:
            raise BadInput('cannot read --index %s: %s' % (given, type(e).__name__))
    cross = crossings(plan, rp, src_real, dst_real)

    src_b, dst_b = len(plan.src_text().encode('utf-8')), len(plan.dst_text().encode('utf-8'))
    out.append('src=%s (%dB -> %dB)' % (args.src, len(original.encode('utf-8')), src_b))
    out.append('dst=%s (%dB, new)' % (args.dst, dst_b))
    for b in blocks:
        out.append('moved: "%s" L%d-%d (%d lines, H%d -> H%d)'
                   % (b.text, b.start + 1, b.content_end, len(b.carried), b.level, b.level - plan.shift))
    if plan.stub_section:
        out.append('stubs: under "## %s" at the end of the parent (%s)'
                   % (plan.stub_section, 'created' if plan.stub_created else 'added to'))
    else:
        out.append('stubs: in place (heading + pointer line)')
    for given, _, _, _, changes, unmatched in index_results:
        out.append('index: %s rows=%d (segments %d)' % (given, len({c[0] for c in changes}), len(changes)))
        for n, old, new in changes:
            out.append('  L%d: %s -> %s' % (n, old, new))
        for n, seg in unmatched:
            out.append('  unmatched L%d: %s (the label after § is no heading of the parent — check by hand)'
                       % (n, seg))
    given = {b.start for b in blocks}
    unstubbed = [t for i, _, t in headings_of(lines) if i in removed and i not in given]
    out.append('unstubbed=%d%s' % (len(unstubbed), ' (subheadings get no stub: a reference to one of them breaks, '
                                   'and the reference check reports it as broken)' if unstubbed else ' (none)'))
    out += ['  "%s"' % t for t in unstubbed]
    out.append('anchors:')
    for _, text, slug in plan.slugs:
        out.append('  %s  #%s' % (text, slug))
    out.append('crossing=%d%s' % (len(cross), '' if cross else ' (none)'))
    out += ['  ' + c for c in cross]
    out.append('verify=round trip ok (plan)')

    if not args.apply:
        return 'dry-run'

    written = []
    try:
        write_new(dst_real, plan.dst_text())
        written.append(args.dst)
        write_over(src_real, plan.src_text())
        written.append(args.src)
        for given, real, _, new_text, changes, _ in index_results:
            if changes:
                write_over(real, new_text)
                written.append(given)
        verify(plan, read_back(src_real), read_back(dst_real), 'files read back')
        for given, real, _, new_text, _, _ in index_results:
            if read_back(real) != new_text:
                raise Refuse('%s read back differs from what was planned' % given)
    except Exception as e:
        out.append('written: %s' % (', '.join(written) or 'nothing'))
        raise Incomplete('%s: %s' % (type(e).__name__, e))
    out.append('written: %s' % ', '.join(written))
    out.append('verify=round trip ok (files read back)')
    return 'applied'


class Incomplete(Exception):
    """Something was written and the result is not verified (exit 2)."""


def main(argv):
    args = parse_args(argv)
    out = []
    try:
        status = run(args, out)
        code = 0
    except BadInput as e:
        status, code = 'error', 3
        out = ['error=%s' % e]
    except Refuse as e:
        status, code = 'refused', 1
        out = ['refused=%s' % e, 'written: nothing']
    except Incomplete as e:
        status, code = 'incomplete', 2
        out.append('incomplete=%s' % e)
    print('[%s]' % NAME)
    print('status=%s' % status)
    for line in out:
        print(line)
    if status == 'dry-run':
        print('note=dry run: nothing was written. Add --apply to write.')
    return code


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as e:   # no traceback: the block is what callers read
        print('[%s]\nstatus=incomplete\nincomplete=unexpected %s: %s\n'
              'written: unknown (the script stopped where it should not: look at the files before going on)'
              % (NAME, type(e).__name__, e))
        sys.exit(2)
