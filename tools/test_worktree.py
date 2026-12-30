#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the installed selector against disposable repositories."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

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
    print('PASS explicit selection, dirty task, clean main, both targets, patch drift and removal')
