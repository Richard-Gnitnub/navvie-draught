#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the installed selector against disposable repositories."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--real-lsof', action='store_true', help='also check activity with the installed lsof')
args = parser.parse_args()

# Keep inherited repository overrides out of the disposable repositories.
for key in list(os.environ):
    if key.startswith('GIT_'):
        del os.environ[key]
os.environ.update(GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL=os.devnull)
SOURCE = Path(__file__).resolve().parent

def git(at, *args):
    subprocess.run(['git', '-C', at, *args], check=True, capture_output=True)

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    repo = root / 'main'
    repo.mkdir()
    git(repo, 'init', '-b', 'main')
    git(repo, 'remote', 'add', 'origin', 'https://example.invalid/test.git')
    src = repo / 'src'
    (src / 'host').mkdir(parents=True)
    (src / 'examples').mkdir()
    units = ['sbmodel.pas', 'sbassets.pas', 'sbpaint.pas', 'sbcanvas.pas', 'sbwindow.pas']
    for name in units + ['host/open_sketchboard.inc', 'sketchboard.lpr', 'host/564g.patch',
                         'examples/willowbrook.sketchboard']:
        (src / name).write_text('baseline')
    git(repo, 'add', 'src')
    git(repo, '-c', 'user.name=Developer', '-c', 'user.email=dev@example.invalid', 'commit', '-m', 'base')
    git(repo, 'update-ref', 'refs/remotes/origin/main', 'HEAD')
    task = root / 'task'
    git(repo, 'worktree', 'add', '-b', 'feature', task)
    tools = root / 'tools'
    tools.mkdir()
    launcher = tools / 'worktree'
    shutil.copy(SOURCE / 'worktree', launcher)
    cfg = dict(repository=str(repo), remote='https://example.invalid/test.git',
               patch=hashlib.sha256(b'baseline').hexdigest(), host=dict.fromkeys(['pad_unit.pas', 'pad_unit.lfm', 'grid_unit.pas',
               'math_unit.pas', 'control_room.pas', 'OpenTemplot2026_564.lpi'], hashlib.sha256(b'base').hexdigest()))
    (tools / 'navvie.json').write_text(json.dumps(cfg))
    for target in ['Sketchboard', 'Templot5']:
        folder = root / target
        folder.mkdir()
        for name in units + (['sketchboard.lpr', 'examples'] if target == 'Sketchboard' else ['host/open_sketchboard.inc']):
            (folder / Path(name).name).symlink_to(root / 'active/src' / name)
    for name in cfg['host']:
        (root / 'Templot5' / name).write_text('base')

    def run(*args, success=True):
        p = subprocess.run([launcher, *args], capture_output=True, text=True)
        assert (p.returncode == 0) == success, (args, p.stdout, p.stderr)
        if not success:
            assert 'Traceback' not in p.stderr and p.stderr.strip(), p.stderr
        return p.stdout

    run('status', success=False)
    run('select', repo)
    assert 'main' in run('status')

    git(repo, 'config', 'navvie.ide', root)
    tip = subprocess.check_output(['git', '-C', repo, 'rev-parse', 'HEAD'], text=True).strip()

    def snapshot():
        return {p: (p.lstat().st_ino, p.lstat().st_mtime_ns, p.lstat().st_mode,
                    p.read_bytes() if not p.is_symlink() and p.is_file() else None)
                for p in root.rglob('*')}

    # Synthetic process activity keeps the public checks independent of host processes.
    lsof = tools / 'lsof'
    idle = '#!/bin/sh\nif [ "$3" = "$PWD" ]; then echo "p$PPID"; fi\n'
    lsof.write_text(idle)
    lsof.chmod(0o755)
    inspection_env = dict(os.environ, PATH=str(tools) + os.pathsep + os.environ['PATH'])

    def inspect(*, success=True, expected=tip, concurrent_rename=False, real=False):
        before = snapshot()
        command = ['python3', '-B', SOURCE / 'inspect-worktrees', '--main', tip,
                   '--expect', task, 'feature', expected]
        result = subprocess.run(command, cwd=repo, env=None if real else inspection_env,
                                text=True, capture_output=True)
        if not concurrent_rename:
            assert snapshot() == before, 'Inspection modified the repository or selector'
        assert (result.returncode == 0) == success, (result.stdout, result.stderr)
        report = json.loads(result.stdout)
        assert report['repository'] == str(repo) and report['origin_main'] == tip
        primary, linked = report['worktrees']
        assert primary['classification'] == 'primary' and primary['path'] == str(repo)
        assert linked['path'] == str(task)
        if real:
            assert primary['activity'] is True, 'The inspector runs inside the primary checkout'
        return linked

    if args.real_lsof:
        assert inspect(real=True)['activity'] is False
        with (task / 'src/sbmodel.pas').open('rb'):
            held = inspect(real=True)
            assert held['activity'] is True and held['classification'] == 'active'
        assert inspect(real=True)['activity'] is False

    # A silent probe cannot account for the caller's working directory.
    lsof.write_text('#!/bin/sh\nexit 0\n')
    inspect(success=False)
    lsof.write_text(idle)

    clean = inspect()
    assert clean['owner'] == task.owner() and clean['head'] == tip and clean['branch'] == 'feature'
    assert clean['classification'] == 'integrated' and clean['ancestor'] is True

    monitor = tools / 'monitor'
    monitor.write_text('#!/bin/sh\ntouch "$0.called"\nprintf "token\\0/\\0"\n')
    monitor.chmod(0o755)
    git(repo, 'config', 'core.fsmonitor', monitor)
    assert inspect()['classification'] == 'integrated'
    git(repo, 'config', '--unset', 'core.fsmonitor')

    intended = task / 'pending file'
    intended.write_text('new content')
    git(task, 'add', '-N', intended.name)
    visible = inspect()
    assert visible['classification'] == 'active' and 'local changes' in visible['blockers']
    assert visible['tracked'] == visible['mismatched'] == 1 and not visible.get('incomplete')
    git(task, 'restore', '--staged', intended.name)
    intended.unlink()

    git(task, 'branch', '-m', 'unexpected')
    switched = inspect(success=False)
    assert switched['classification'] == 'uncertain' and 'unexpected identity' in switched['blockers']
    git(task, 'branch', '-m', 'feature')

    ignored = task / 'drawing\n1.sketchboard'
    untracked = task / 'new file'
    edited = task / 'src/sbmodel.pas'
    (repo / '.git/info/exclude').write_text('*.sketchboard\n')
    ignored.write_bytes(b'preserve')
    untracked.touch()
    edited.write_text('changed')
    changed = inspect()
    assert changed['classification'] == 'active'
    assert (changed['tracked'], changed['untracked'], changed['ignored'], changed['ignored_bytes']) == (1, 1, 1, 8)
    assert 'drawing' not in json.dumps(changed)
    ignored.unlink()
    untracked.unlink()
    git(task, 'restore', 'src/sbmodel.pas')

    git(task, 'update-index', '--assume-unchanged', 'src/sbmodel.pas')
    edited.write_text('unseen!!')
    hidden = inspect(success=False)
    assert hidden['tracked'] == 0 and hidden['classification'] == 'uncertain'
    assert hidden['flagged'] == 1 and hidden['mismatched'] == 1
    git(task, 'update-index', '--no-assume-unchanged', 'src/sbmodel.pas')
    git(task, 'restore', 'src/sbmodel.pas')

    git(repo, 'worktree', 'lock', '--reason', 'keep', task)
    locked = inspect()
    assert locked['locked'] and 'locked' in locked['blockers'] and locked['classification'] == 'active'
    git(repo, 'worktree', 'unlock', task)

    lsof.write_text(idle + 'echo "p$$"\n')
    opened = inspect()
    assert opened['activity'] and 'open files' in opened['blockers'] and opened['classification'] == 'active'
    lsof.write_text(idle)

    run('select', task)
    selected = inspect()
    assert selected['selected'] and 'PyCharm selection' in selected['blockers']
    assert selected['classification'] == 'active'
    run('select', repo)

    # Git can skip an unreadable directory with a warning and a successful exit.
    wrapper = tools / 'git'
    wrapper.touch(mode=0o755)
    inspection_env['REAL_GIT'] = shutil.which('git')
    for match, fault in [('status', 'echo "warning: could not open directory" >&2; exit 0'),
                         ('status', 'printf "?? truncated"; exit 0'),
                         ('core.trustctime=true*status', 'printf "?? extra\\0"; exit 0'),
                         ('core.trustctime=true*status', 'exit 1')]:
        wrapper.write_text(f'#!/bin/sh\ncase "$*" in *{match}*) {fault};; esac\nexec "$REAL_GIT" "$@"\n')
        incomplete = inspect(success=False)
        assert incomplete['classification'] == 'uncertain' and incomplete['tracked'] is None
    wrapper.write_text('#!/bin/sh\ncase "$*" in *merge-base*) echo warning >&2;; esac\n'
                       'exec "$REAL_GIT" "$@"\n')
    ancestry = inspect(success=False)
    assert ancestry['ancestor'] is None and ancestry['classification'] == 'uncertain'

    inspection_env['TASK'] = str(task)

    def check_short_listing(match, tracked):
        # Simulate a successful Git command that stops at a complete NUL record.
        wrapper.write_text(f'#!/bin/sh\ncase "$*" in *"$TASK"*{match}*) '
                           '"$REAL_GIT" "$@" | head -z -n -1; exit;; esac\nexec "$REAL_GIT" "$@"\n')
        short = inspect(success=False)
        assert short['incomplete'] and short['classification'] == 'uncertain'
        assert 'incomplete Git output' in short['blockers']
        assert short['tracked'] == tracked and short['flagged'] is None

    last = 'src/sketchboard.lpr'
    git(task, 'update-index', '--assume-unchanged', last)
    (task / last).write_text('unseen!!')
    check_short_listing('ls-files*-v', 0)
    check_short_listing('ls-files*--stage*-z', 0)
    check_short_listing('ls-files', 0)
    check_short_listing('ls-*', 0)
    git(task, 'update-index', '--no-assume-unchanged', last)
    git(task, 'restore', last)

    added = 'staged\tfile\n'
    (task / added).write_text('new')
    git(task, 'add', added)
    git(task, 'rm', last)
    check_short_listing('ls-files', 2)
    check_short_listing('ls-tree', 2)
    wrapper.unlink()
    staged = inspect()
    assert staged['tracked'] == 2 and staged['classification'] == 'active'
    assert staged['mismatched'] == staged['flagged'] == 0
    git(task, 'restore', '--staged', '--worktree', added, last)

    git(task, 'update-index', '--skip-worktree', 'src/sbmodel.pas')
    assert inspect(success=False)['flagged'] == 1
    git(task, 'update-index', '--no-skip-worktree', 'src/sbmodel.pas')
    git(repo, 'config', 'core.filemode', 'false')
    edited.chmod(0o700)
    mode = inspect(success=False)
    assert mode['tracked'] == 0 and mode['mismatched'] == 1
    visible = task / 'src/sbpaint.pas'
    visible.write_text('visible edit')
    mixed = inspect(success=False)
    assert mixed['tracked'] == 1 and mixed['mismatched'] == 2
    assert mixed['classification'] == 'uncertain' and 'hidden edits' in mixed['blockers']
    git(task, 'restore', 'src/sbpaint.pas')
    edited.chmod(0o600)
    git(repo, 'config', 'core.filemode', 'true')
    edited.unlink()
    edited.symlink_to(src / 'sbmodel.pas')
    assert inspect(success=False)['classification'] == 'uncertain'
    edited.unlink()
    git(task, 'restore', 'src/sbmodel.pas')

    for fault in ('exit 1', 'echo p123; exit 1', 'echo warning >&2', 'echo warning >&2; exit 1',
                  'printf p123', 'echo invalid', 'echo p123; echo invalid'):
        lsof.write_text(f'#!/bin/sh\n{fault}\n')
        uncertain = inspect(success=False)
        assert uncertain['activity'] is None and uncertain['tracked'] == 0 and not uncertain['selected']
        assert uncertain['classification'] == 'uncertain' and 'unknown activity' in uncertain['blockers']

    # Have the activity probe perform a concurrent real branch rename during inspection.
    lsof.write_text(idle + 'if [ "$3" = "$TASK" ]; then\n'
                    '  "$REAL_GIT" -C "$TASK" branch -m renamed\nfi\n')
    raced = inspect(success=False, concurrent_rename=True)
    assert raced['classification'] == 'uncertain' and 'registration changed' in raced['blockers']
    assert subprocess.check_output(['git', '-C', task, 'branch', '--show-current']) == b'renamed\n'
    git(task, 'branch', '-m', 'feature')
    lsof.write_text(idle)

    state = tools / 'selected.json'
    saved_state = state.read_bytes()
    state.write_text('null')
    assert inspect(success=False)['selected'] is None
    state.write_bytes(saved_state)

    def commit_tree(*parents):
        return subprocess.check_output(
            ['git', '-C', task, '-c', 'user.name=Developer', '-c', 'user.email=dev@example.invalid',
             'commit-tree', 'HEAD^{tree}', *parents, '-m', 'synthetic history'], text=True).strip()

    # A no-checkout bisect keeps the branch, HEAD and working files unchanged.
    middle = commit_tree('-p', tip)
    bad = commit_tree('-p', middle)
    git(task, 'bisect', 'start', '--no-checkout', bad, tip)
    bisecting = inspect()
    assert bisecting['locked'] and 'locked' in bisecting['blockers']
    assert bisecting['classification'] == 'active'
    git(task, 'bisect', 'reset')
    assert inspect() == clean

    # An unrelated root and its child can falsify ancestry by replacing the main commit.
    unmerged = commit_tree()
    git(task, 'update-ref', 'refs/heads/feature', unmerged, tip)
    assert inspect(expected=unmerged)['ancestor'] is False
    assert 'unexpected identity' in inspect(success=False)['blockers']
    git(repo, 'update-ref', 'refs/replace/' + tip, commit_tree('-p', unmerged))
    git(repo, 'merge-base', '--is-ancestor', unmerged, tip)
    assert inspect(expected=unmerged)['ancestor'] is False
    git(repo, 'update-ref', '-d', 'refs/replace/' + tip)
    git(task, 'switch', '--detach', tip)
    assert inspect(success=False)['branch'] is None
    git(task, 'switch', 'feature')

    (src / 'sbmodel.pas').write_text('dirty')
    run('status', success=False)
    git(repo, 'restore', 'src/sbmodel.pas')

    binary = root / 'Sketchboard/build/sketchboard'
    receipt = tools / 'sketchboard.lpi.json'
    outputs = [binary, receipt, root / 'Templot5/TEMPLOT5_OUTPUT/templot_5.exe',
               tools / 'OpenTemplot2026_564.lpi.json']
    for output in outputs:
        output.parent.mkdir(exist_ok=True)
        output.write_text('previous build')
    pending = root / '.active-next'
    pending.write_text('keep')
    run('select', task, success=False)
    assert pending.read_text() == 'keep'
    pending.unlink()
    pending.mkdir()
    run('select', task, success=False)
    assert pending.is_dir() and 'main' in run('status')
    assert all(output.read_text() == 'previous build' for output in outputs)
    pending.rmdir()
    pending.symlink_to(root / 'removed-task')
    run('select', task)
    assert not pending.is_symlink() and (root / 'active').resolve() == task
    assert all(not output.exists() for output in outputs)

    config = tools / 'navvie.json'
    config.write_text(json.dumps(dict(cfg, host={})))
    run('status', success=False)
    config.write_text(json.dumps(cfg))
    (root / 'Templot5/pad_unit.lfm').write_text('drift')
    run('status', success=False)
    (root / 'Templot5/pad_unit.lfm').write_text('base')
    (task / 'src/sbmodel.pas').write_text('edited')
    assert 'feature' in run('status') and 'dirty' in run('status')
    for target in ['Sketchboard', 'Templot5']:
        assert (root / target / 'sbmodel.pas').read_text() == 'edited'
    run('select', root, success=False)
    run('select', repo)
    assert (root / 'Sketchboard/sbmodel.pas').read_text() == 'baseline'
    run('select', task)
    project = root / 'Sketchboard/sketchboard.lpi'
    project.touch()
    binary.write_text('stale executable')
    builder = tools / 'lazbuild.local'
    builder.write_text('#!/bin/sh\nexit 0\n')
    builder.chmod(0o755)
    run('build', project, success=False)
    assert not binary.exists(), 'Stale executable survived an empty build'
    builder.write_text('#!/bin/sh\ntest "$1" = --build-all || exit 1\ncp Sketchboard/sbmodel.pas Sketchboard/build/sketchboard\n')
    run('build', project)
    assert binary.read_text() == 'edited'
    assert json.loads(receipt.read_text())['executable'] == hashlib.sha256(b'edited').hexdigest()
    config.unlink()
    run('build', project, success=False)
    assert not binary.exists() and not receipt.exists()
    config.write_text(json.dumps(cfg))
    builder.write_text('#!/bin/sh\nset -e\ncp Sketchboard/sbmodel.pas Sketchboard/build/sketchboard\n'
                       'echo changed > active/src/sbmodel.pas\n')
    run('build', project, success=False)
    assert (task / 'src/sbmodel.pas').read_text() == 'changed\n'
    assert not binary.exists() and not receipt.exists()
    builder.write_text('#!/bin/sh\ntouch Sketchboard/build/sketchboard\nexit 1\n')
    run('build', project, success=False)
    assert not binary.exists()
    (task / 'src/host/564g.patch').write_text('drift')
    run('status', success=False)
    git(task, 'restore', 'src/host/564g.patch', 'src/sbmodel.pas')
    evidence = tools / 'selected.json'
    selection = evidence.read_bytes()
    git(repo, 'worktree', 'remove', task)
    assert evidence.read_bytes() == selection
    run('status', success=False)
    assert not (root / 'active').exists()

    # Reach the real IDE probe through the selector and publication guard. This
    # disposable repository has no notices, so it stops before any build.
    commands = repo / 'tools'
    commands.mkdir()
    modes = {'src/' + name: '100644' for name in units + [
        'host/open_sketchboard.inc', 'sketchboard.lpr', 'host/564g.patch', 'examples/willowbrook.sketchboard']}
    for name in ('check', 'check-all', 'check-publication', 'worktree', 'evidence.py'):
        shutil.copy(SOURCE / name, commands / name)
        modes['tools/' + name] = '100644' if name == 'evidence.py' else '100755'
    git(repo, 'add', 'tools')
    git(repo, '-c', 'user.name=Developer', '-c', 'user.email=dev@example.invalid', 'commit', '-m', 'fixture')
    git(repo, 'update-ref', 'refs/remotes/origin/main', 'HEAD')
    hooks = repo / '.git/hooks'
    hook = hooks / 'pre-push'
    shutil.copy(commands / 'check-publication', hook)
    register = root / 'fixture.csv'
    register.write_text('Path inside SYNTHETIC_RESERVE,,,,,,SHA-256\n' + ''.join(
        f'item{i}.pas,,,,,,{hashlib.sha256(str(i).encode()).hexdigest()}\n' for i in range(247)))
    policy = hooks / 'publication.json'
    policy.write_text(json.dumps(dict(remote=cfg['remote'], register=str(register), files=modes,
                                      sha256=hashlib.sha256(register.read_bytes()).hexdigest(),
                                      guard_sha256=hashlib.sha256(hook.read_bytes()).hexdigest())))
    git(repo, 'config', 'navvie.publicationSHA256', hashlib.sha256(policy.read_bytes()).hexdigest())
    run('select', repo)
    archive = root / 'fixture.zip'
    archive.write_bytes(b'fixture')
    native = tools / 'native compiler'
    git(repo, 'config', 'navvie.native', native)
    git(repo, 'config', 'navvie.cross', tools / 'cross')
    (tools / 'components/aggpas/src').mkdir(parents=True)
    for program in ('unzip', 'Xvfb', 'xauth', 'xvfb-run'):
        (tools / program).symlink_to('/bin/false')
    for program, version in [('lazbuild.local', '3.0'), ('cross', '3.4.0'), ('fpc', '3.2.2'), ('lazbuild', '3.0'),
                             ('pdfinfo', '24.02.0'), ('pdfimages', '24.02.0'), ('pdftoppm', '24.02.0')]:
        probe = tools / program
        probe.write_text(f'#!/bin/sh\necho {version}\n')
        probe.chmod(0o755)
    inc = tools / 'lazarus-lazarus_4_2/ide/packages/ideconfig/version.inc'
    inc.parent.mkdir(parents=True)
    inc.write_text("'4.2'\n")

    def probe_build():
        result = subprocess.run([commands / 'check-all', archive], cwd=repo,
                                env=dict(inspection_env, L=str(tools)), capture_output=True, text=True)
        assert result.returncode, 'Incomplete fixture reported success'
        return Path(result.stdout.splitlines()[0].removeprefix('Evidence: '))

    missing = probe_build()
    assert (missing / 'status').read_text().endswith('BLOCKED prerequisites\n')
    assert f'Invalid IDE compiler: {native}' in (missing / 'log').read_text().splitlines()
    native.write_text('#!/bin/sh\ntest "$1" = -iV || exit 1\necho 9.8.7\n')
    native.chmod(0o755)
    checked = probe_build()
    record = json.loads((checked / 'record.json').read_text())
    assert record['result'] == 'FAIL notices', (checked / 'log').read_text().splitlines()[-4:]
    assert 'IDE Free Pascal 9.8.7' in record['toolchain'].splitlines()
    assert 'IDE Free Pascal 9.8.7' in (checked / 'log').read_text().splitlines()

    print('PASS explicit selection, dirty task, clean main, both targets, patch drift and removal')
