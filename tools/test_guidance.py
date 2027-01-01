# SPDX-License-Identifier: GPL-3.0-or-later
"""Validate the public project guidance, without loading private settings."""
from hashlib import sha256
import os
from pathlib import Path
import re
from runpy import run_path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SKILLS = ROOT / '.agents/skills'
# Use the guard's public patterns without calling its private policy loader.
PRIVATE = run_path(str(ROOT / 'tools/check-publication'))['PRIVATE']
# Complete wording from the approved guides at 3a4d158. Review any change independently.
APPROVED = {
    'AGENTS.md': '5f723ecf54986e62fdb6f2386e3aa3cbbbe9b02ec77fd17576717f5164e91a27',
    '.agents/skills/navvie-editor/SKILL.md': '05c98d257f3bbd81480d46faa235767917f62a5bc72c7918d59193218fb05584',
    '.agents/skills/navvie-templot/SKILL.md': 'd94f77ea367c7190614242aa04299d6310a0afae81c0d5218c41c79afb57034e',
}
CODE_OR_COMMENT = re.compile(r'(`+|~{3,}).*?\1|<!--.*?-->', re.DOTALL)
# Check each selection cue, root fallback and a key safeguard in the procedure.
ROUTES = {
    'navvie-editor': ('scenery placement', 'src/EDITOR.md', 'one independent, editable group'),
    'navvie-templot': ('Trackpad', 'src/host/README.md#try-the-round-trip', 'Never infer a real host pass'),
    'navvie-worktree': ('PyCharm', 'tools/README.md#choose-a-source-tree', 'Stop on any selector error'),
    'navvie-verify': ('choose checks', 'src/VERIFICATION.md', 'Reject stale, conflicting or partial evidence'),
    'navvie-publish': ('publication', 'tools/README.md#guard-the-public-repository',
                       'Require explicit owner approval for each action'),
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def read_guide(path, tracked):
    label = path.relative_to(ROOT)
    require(path in tracked and path.resolve() == path and path.is_file(), f'Missing or redirected {label}')
    text = path.read_text(encoding='utf-8')
    require(not PRIVATE.search(text), f'Private marker in {label}')

    # Guidance uses inline relative links and simple Markdown heading anchors.
    prose = CODE_OR_COMMENT.sub('code', text)
    links = re.findall(r'(?<![!\\])\[[^\]\n]+\]\(([^()\s]+)\)', prose)
    require(links and len(links) == text.count('[') == text.count(']'), f'Invalid links in {label}')
    for link in links:
        filename, separator, anchor = link.partition('#')
        filename = filename or path.name
        target = Path(os.path.abspath(path.parent / filename))
        require(not Path(filename).is_absolute() and target in tracked
                and (path.parent / filename).is_file() and target.resolve() == target, f'Invalid public target in {label}')
        if separator:
            contents = CODE_OR_COMMENT.sub('code', target.read_text(encoding='utf-8'))
            headings = re.findall(r'^#{1,6} (.+)$', contents, re.MULTILINE)
            anchors = [h.strip().lower().replace(' ', '-') for h in headings]
            require(anchors.count(anchor) == 1, f'Invalid heading link in {label}')
    return text


def main():
    files = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT)
    tracked = {ROOT / os.fsdecode(name) for name in files.split(b'\0') if name}
    root = read_guide(ROOT / 'AGENTS.md', tracked)
    lines = root.splitlines()
    # Preserve a distinguishing obligation on each of the ten root lines.
    rules = (
        ('native Object Pascal', 'GPL-3.0-or-later'),
        ('Load only matching skills', 'Never weaken safeguards'),
        ('dedicated linked task worktree', 'Preserve existing worktrees'),
        ('$navvie-worktree', 'both PyCharm targets'),
        ('$navvie-editor', 'separately from BOX plans'),
        ('$navvie-templot', 'Leave installed Templot untouched'),
        ('$navvie-verify', 'Never derive expectations from candidates'),
        ('Record exact revision', 'Reject stale, empty or incomplete results', 'Exclude host sources'),
        ('compatible open-source', 'Never upload restricted material'),
        ('$navvie-publish', 'Publish source only', 'Require explicit approval each time',
         'independent inventory approval', 'tools/check-publication --check'),
    )
    require(len(lines) == len(rules), 'Expected ten root instructions')
    for line, rule in zip(lines, rules):
        require(line.startswith('- ') and all(part in line for part in rule), f'Check root rule for {rule[0]}')

    expected = {SKILLS / name / 'SKILL.md' for name in ROUTES}
    require(set(SKILLS.rglob('SKILL.md')) == expected, 'Expected the five project skills')
    descriptions = set()
    for name, (cue, fallback, safeguard) in ROUTES.items():
        routes = [line for line in lines if line.startswith(f'- `${name}` ')]
        require(len(routes) == 1 and f']({fallback})' in routes[0], f'Check the root route for {name}')
        path = SKILLS / name / 'SKILL.md'
        text = read_guide(path, tracked)
        # The project uses two single-line, plain YAML fields. Reject other forms.
        header = re.match(r'---\nname: ([\w-]+)\ndescription: (Use [\w ,.-]+)\n---\n\n# \S[^\n]*\n', text)
        require(header and header[1] == name, f'Invalid skill metadata or title: {name}')
        require(cue in header[2] and header[2] not in descriptions, f'Check the description for {name}')
        require(safeguard in text[header.end():], f'Missing procedure safeguard: {name}')
        if name == 'navvie-worktree':
            require('retiring them' in header[2], 'Missing retirement route')
            require('[verify the completed test](../../../tools/README.md#verify-a-completed-test)' in text,
                    'Check the completed test link')
        if name == 'navvie-verify':
            require('investigate a rotated PDF' in header[2], 'Missing PDF investigation route')
            require('resume work from saved evidence' in header[2], 'Missing evidence reuse route')
            require('[build receipts](../navvie-worktree/SKILL.md#build-and-debug-both-targets)' in text,
                    'Check the build receipt link')
        if name == 'navvie-publish':
            require('blocked reviews' in header[2], 'Missing blocked review route')
            review = text.partition('\n## Before requesting another review\n')[2].split('\n## ', 1)[0]
            for phrase in ('#assess-a-blocked-review', 'formal review decision', 'CodeRabbit’s approval notice',
                           'CHANGES_REQUESTED', 'blocking thread', 'linked follow-up', 'documented limitation',
                           'explicit owner acceptance of the risk', 'explicit authority to resolve that thread',
                           'Never bulk-resolve, dismiss a review or weaken branch protection',
                           'Always recheck formal approval, branch protection, required checks, '
                           'the CodeRabbit notice, unresolved threads and merge state against the same head',
                           'If the head changed, reassess all evidence', 'permission to merge'):
                require(phrase in review, f'Missing review safeguard: {phrase}')
            procedure = CODE_OR_COMMENT.sub('', text).partition('\n## After a merge\n')[2].split('\n## ')[0]
            require('[verification evidence](../navvie-verify/SKILL.md#report-each-check)' in procedure,
                    'Check the delivery evidence link')
            controls = ('every acceptance criterion', 'explicit authority for that ticket', 'Recheck its state',
                        'remaining prerequisites', 'no implementation authority')
            require('post-merge ticket checks' in header[2] and all(term in procedure for term in controls),
                    'Check post-merge delivery and closure safeguards')
            diff = 'git --no-replace-objects diff --no-ext-diff --no-textconv --no-renames "$merge^1" "$merge" --'
            require(diff in (ROOT / 'tools/README.md').read_text(encoding='utf-8').splitlines(),
                    'Check the unmodified first-parent diff command')
        descriptions.add(header[2])
    for path, digest in APPROVED.items():
        require(sha256((ROOT / path).read_bytes()).hexdigest() == digest, f'Check approved wording in {path}')
    for suite, expected in (
            ('review', b'PASS review decisions, blockers, deferrals and head changes\n'),
            ('delivery', b'PASS owner merge, delivery evidence, closure readback and remaining prerequisites\n')):
        result = subprocess.run(['python3', '-B', f'tools/test_{suite}.py'], cwd=ROOT, capture_output=True)
        require(result.returncode == 0 and not result.stderr and result.stdout == expected,
                f'Missing or incorrect {suite} result')
    print('PASS AGENTS.md and five Navvie skills')


if __name__ == '__main__':
    main()
