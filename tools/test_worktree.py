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
    root = Path(tmp) / 'pycharm'
    root.mkdir()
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

    git(repo, 'config', 'navvie.ide', root)
    tip = subprocess.check_output(['git', '-C', repo, 'rev-parse', 'HEAD'], text=True).strip()

    # Two jobs can test exactly the same merge. A rerun replaces only its own evidence.
    tree = subprocess.check_output(['git', '-C', task, 'rev-parse', 'HEAD^{tree}'], text=True).strip()
    job = dict(run=17, job=21, attempt=1, head=tip, event='pull_request',
               tested='1' * 40, tree=tree, toolchain='2' * 64, result='PASS')
    jobs = [job, dict(job, run=18, job=22)]
    saved_jobs = root / 'jobs.json'
    saved_jobs.write_text(json.dumps(dict(origin=cfg['remote'], jobs=jobs)))
    jobs_pin = hashlib.sha256(saved_jobs.read_bytes()).hexdigest()
    fresh = dict(origin=cfg['remote'], commit=tip, approvals='none', dependencies='none',
                 required='public checks', reviews='pending', pycharm=False,
                 target=dict(event='pull_request', tested=job['tested'], tree=tree), jobs=jobs)

    def hosted_summary(current, pin, *args):
        return subprocess.run(['python3', '-B', SOURCE / 'evidence.py', 'resume',
                               '--hosted', saved_jobs, pin, *args], cwd=task,
                              input=json.dumps(current), capture_output=True, text=True)

    def resume(*, success=True, pin=jobs_pin, current=fresh):
        check = hosted_summary(current, pin)
        assert check.returncode == (0 if success else 1), check
        return json.loads(check.stdout)

    assert [x['reuse'] for x in resume()['hosted']] == [True, True]
    rerun = dict(fresh, jobs=[dict(job, attempt=2), jobs[1]])
    changed = resume(current=rerun, success=False)
    assert [x['reuse'] for x in changed['hosted']] == [False, True]

    # A matching tree alone cannot change a tested PR merge into a main push.
    push = dict(job, event='push', tested=tip)
    push_target = dict(fresh, target=dict(event='push', tested=tip, tree=tree))
    wrong = resume(current=push_target, success=False)
    assert not any(x['reuse'] for x in wrong['hosted'])
    assert not any(x['reuse'] for x in resume(
        current=dict(fresh, target=dict(fresh['target'], tested='3' * 40)), success=False)['hosted'])

    def reported(rows, target, *, success):
        saved_jobs.write_text(json.dumps(dict(origin=cfg['remote'], jobs=rows)))
        pin = hashlib.sha256(saved_jobs.read_bytes()).hexdigest()
        return resume(current=dict(target, jobs=rows), pin=pin, success=success)

    assert reported([push], push_target, success=True)['hosted'][0]['reuse']
    for invalid in [dict(push, head='3' * 40), dict(job, head='3' * 40),
                    dict(push, tested='4' * 40), dict(push, tree='5' * 40)]:
        target = {k: invalid[k] for k in ('event', 'tested', 'tree')}
        assert not reported([invalid], dict(fresh, target=target), success=False)['hosted'][0]['reuse']

    outcomes = ['PASS', 'FAIL', 'BLOCKED', 'NOT RUN']
    mixed = [dict(job, run=30+i, job=40+i, result=outcome) for i, outcome in enumerate(outcomes)]
    summary = reported(mixed, fresh, success=False)
    assert [x['result'] for x in summary['hosted']] == outcomes
    assert [x['reuse'] for x in summary['hosted']] == [True, False, False, False]
    assert summary['evidence']['hosted'] == str(saved_jobs)

    def unavailable(now, pin=jobs_pin, *args):
        invalid = hosted_summary(now, pin, *args)
        assert invalid.returncode and not invalid.stdout, invalid
        assert invalid.stderr.startswith('Evidence unavailable:'), invalid

    saved_jobs.write_text(json.dumps(dict(origin=cfg['remote'], jobs=jobs)))
    for bad in [dict(job, attempt=True), dict(job, job=0), dict(job, run=-1),
                dict(job, toolchain=''), dict(job, tested=''), dict(job, tree='0' * 40),
                dict(job, result='success')]:
        unavailable(dict(fresh, jobs=[bad]))
    unavailable(dict(fresh, jobs=jobs + [job]))
    unavailable(dict(fresh, jobs=[job, dict(jobs[1], job=job['job'])]))
    unavailable(fresh, '0' * 64)
    unavailable(fresh, '0' * 64, '--hosted', saved_jobs, jobs_pin)

    # Changed context must be reported from the new review, never from saved jobs.
    refreshed = dict(fresh, approvals='withdrawn', dependencies='blocked',
                     required='new check pending', reviews='changes requested')
    state = resume(current=refreshed)
    for key in ('approvals', 'dependencies', 'required', 'reviews'):
        assert state['current'][key] == refreshed[key]
        unavailable(dict(fresh, **{key: ' '}))
    assert state['current']['source']['commit'] == tip
    assert state['current']['source']['edits'] == []
    unavailable(dict(fresh, origin='other'))
    unavailable(dict(fresh, commit='3' * 40))
    unavailable(dict(fresh, pycharm='false'))
    unavailable(dict(fresh, pycharm=True))  # No selection yet.
    edit = task / 'new'
    edit.write_text('outstanding work')
    dirty = resume(success=False)
    assert dirty['current']['source']['edits'] == ['?? new']
    assert not any(row['reuse'] for row in dirty['hosted'])
    edit.unlink()

    # A new job must not disappear behind an older passing run.
    extra = dict(job, run=19, job=23, result='FAIL')
    more = resume(current=dict(fresh, jobs=[*jobs, extra]), success=False)['hosted']
    assert [row['reuse'] for row in more] == [True, True, False]
    assert more[-1]['job'] == 23 and more[-1]['result'] == 'FAIL'
    for change in (dict(job=24), dict(toolchain='f' * 64), dict(result='FAIL'), dict(tree='e' * 40)):
        observed = dict(fresh, jobs=[dict(job, **change), jobs[1]])
        rows = resume(current=observed, success=False)['hosted']
        assert [row['reuse'] for row in rows] == [False, True]
        assert rows[0]['current'] == observed['jobs'][0]

    # Reject conflicting extra claims instead of silently ignoring them.
    unavailable(dict(fresh, live='PASS'))
    unavailable(dict(fresh, target=[]))
    unavailable(dict(fresh, posted=True))
    unavailable(dict(fresh, reviews=None))
    unavailable(dict(fresh, commit=''))

    # Neither target may fall back to main or a previous build.
    projects = [root / 'Sketchboard/sketchboard.lpi', root / 'Templot5/OpenTemplot2026_564.lpi']
    projects[0].touch()
    (root / 'Sketchboard/build').mkdir()
    (root / 'Templot5/TEMPLOT5_OUTPUT').mkdir()
    builder = tools / 'lazbuild.local'
    builder.write_text('''#!/bin/sh
set -eu
echo "$2" >> tools/calls
test "$1" = --build-all
case "$2" in
    */Sketchboard/sketchboard.lpi) echo standalone > Sketchboard/build/sketchboard
        chmod +x Sketchboard/build/sketchboard ;;
    */Templot5/OpenTemplot2026_564.lpi) cp Templot5/open_sketchboard.inc Templot5/TEMPLOT5_OUTPUT/templot_5.exe ;;
    *) exit 1 ;;
esac
''')
    builder.chmod(0o755)

    def targets(at=task, *, reject=False):
        result = subprocess.run(['python3', '-B', SOURCE / 'evidence.py', 'targets'],
                                cwd=at, capture_output=True, text=True)
        if reject:
            assert result.returncode and 'PASS' not in result.stdout, result
            assert result.stderr.startswith('Evidence unavailable: '), result
        else:
            assert not result.returncode and f'PASS targets {tip}' in result.stdout, result
        return result.stdout

    calls = tools / 'calls'
    calls.touch()
    binaries = [root / 'Sketchboard/build/sketchboard', root / 'Templot5/TEMPLOT5_OUTPUT/templot_5.exe']
    receipts = [tools / (p.name + '.json') for p in projects]

    def reject_builds():
        before = calls.read_bytes()
        run('status', success=False)
        for project, binary, receipt in zip(projects, binaries, receipts):
            assert binary.exists() and receipt.exists()
            run('build', project, success=False)
            assert not binary.exists() and not receipt.exists(), 'Stale output survived failed selection'
        assert calls.read_bytes() == before, 'Builder called after selection failure'

    for output in binaries + receipts:
        output.write_text('old')
    reject_builds()
    run('select', repo)
    assert 'main' in run('status')
    selected_task = dict(fresh, pycharm=True)
    unavailable(selected_task)
    run('select', task)
    selected = resume(current=selected_task)['current']
    assert selected['pycharm'] == str(task)
    for project in projects:
        run('build', project)
    assert calls.read_text().splitlines() == list(map(str, projects))
    git(task, 'branch', '-m', 'renamed')
    run('select', root, success=False)
    reject_builds()
    assert (root / 'active').resolve() == task
    run('select', task)
    assert 'renamed' in run('status')
    for project in projects:
        run('build', project)

    configs = root.parent / '.idea/runConfigurations'
    configs.mkdir(parents=True)
    bridge = tools / 'templot'
    bridge.write_text('#!/bin/sh\nexit 1\n')
    bridge.chmod(0o755)
    for folder, title, entry, launch in [
            ('Sketchboard', 'Sketchboard', 'sketchboard.lpi', 'Sketchboard/build/sketchboard'),
            ('Templot5', 'Templot 5', 'OpenTemplot2026_564.lpi', 'tools/templot')]:
        (configs / (folder + '.xml')).write_text(f'''<component name="ProjectRunConfigurationManager">
<configuration name="{title}" default="false" factoryName="Program" type="FreePascalProgramConfiguration">
  <option name="backend" value="LAZBUILD"/>
  <option name="entryFile" value="$PROJECT_DIR$/pycharm/{folder}/{entry}"/>
  <option name="workingDirectory" value="$PROJECT_DIR$/pycharm/{folder}"/>
  <option name="executable" value="$PROJECT_DIR$/pycharm/{launch}"/>
  <method v="2"/>
</configuration></component>''')
    targets()

    wine = tools / 'prefix/drive_c/TEMPLOT_DEV/templot_5.exe'
    wine.parent.mkdir(parents=True)
    wine.write_bytes(b'earlier run')
    output = targets()
    assert 'Wine runtime ' + hashlib.sha256(b'earlier run').hexdigest() in output
    compiled = binaries[1]
    expected = hashlib.sha256(b'baseline').hexdigest()
    assert f'Compiled Templot5/TEMPLOT5_OUTPUT/templot_5.exe {expected}' in output
    wine.write_text('baseline')
    compiled.write_text('modified')
    targets(reject=True)
    compiled.write_text('baseline')
    assert f'Wine runtime {expected}' in targets()
    wine.unlink()
    assert 'Wine runtime absent' in targets()

    bridge.chmod(0o644)
    targets(reject=True)
    bridge.chmod(0o755)
    # Multiple run steps can replace the built executable before launch.
    path = configs / 'Templot5.xml'
    settings = path.read_text()
    path.write_text(settings.replace('<method v="2"/>', '<method v="2"><option name="Other"/></method>'))
    targets(reject=True)
    path.write_text(settings)
    configurations = [configs / 'Sketchboard.xml', configs / 'Templot5.xml']
    for path in [*configurations, *projects, bridge, *receipts]:
        stale = path.with_suffix('.old')
        path.rename(stale)
        path.symlink_to(stale)
        targets(reject=True)
        path.unlink()
        stale.rename(path)

    state = tools / 'selected.json'
    original = state.read_bytes()
    selected = json.loads(original)
    state.write_text(json.dumps([*selected[:-1], float(selected[-1])]))
    targets(reject=True)
    state.write_bytes(original)
    for target, extra in [('Sketchboard', ['sketchboard.lpr', 'examples']),
                          ('Templot5', ['host/open_sketchboard.inc'])]:
        for name in [*units, *extra]:
            link = root / target / Path(name).name
            right = link.readlink()
            link.unlink()
            link.symlink_to(repo / 'src' / name)
            targets(reject=True)
            link.unlink()
            link.symlink_to(right)
    targets()

    for config in configurations:
        xml = config.read_text()
        for field in ('entryFile', 'workingDirectory', 'executable', 'backend'):
            option = f'name="{field}" value="'
            assert xml.count(option) == 1
            config.write_text(xml.replace(option, option + 'old/'))
            targets(reject=True)
        config.write_text(xml.replace('<method', '<option name="entryFile" value="old"/><method'))
        targets(reject=True)
        config.write_text(xml)

    # The same commit and valid receipts are insufficient when another tree is selected.
    targets(repo, reject=True)
    for name in [*units, 'sketchboard.lpr', 'host/open_sketchboard.inc']:
        path = task / 'src' / name
        path.write_text('new input')
        targets(reject=True)
        path.write_text('baseline')
    targets()

    for receipt in receipts:
        good = receipt.read_bytes()
        build = json.loads(good)
        for key, value in [('project', 'wrong.lpi'), ('commit', '0' * 40),
                           ('inputs', {}), ('executable', 'f' * 64)]:
            receipt.write_text(json.dumps({**build, key: value}))
            targets(reject=True)
        for i, wrong in enumerate([str(repo), 'main', str(repo / '.git'), -1]):
            identity = build['selection'].copy()
            identity[i] = wrong
            receipt.write_text(json.dumps(dict(build, selection=identity)))
            targets(reject=True)
        receipt.write_bytes(b'{"commit":"previous",' + good[1:])
        targets(reject=True)
        receipt.write_bytes(good)
    targets()
    git(task, 'branch', '-m', 'feature')
    run('select', repo)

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

    finished = root / 'tasks/finished'
    finished.parent.mkdir()
    saved = root / 'preserved'
    git(repo, 'worktree', 'add', '-b', 'finished', finished)
    run('select', task)

    def retirement(*options, success=True, changed=None, head=tip):
        command = [SOURCE / 'inspect-worktrees', '--main', tip, '--expect', task, 'feature', tip]
        if options[0] != '--after':
            command.extend(['--expect', finished, 'finished', head])
        before = snapshot()
        result = subprocess.run([*command, *options], cwd=repo, env=inspection_env, capture_output=True)
        current = snapshot()
        if changed:
            assert current.pop(changed) != before.pop(changed)
        assert current == before, 'Retirement check modified the repository, evidence or selector'
        assert (result.returncode == 0) == success, (options, result.stdout, result.stderr)
        if not success:
            assert result.returncode == 1 and not result.stdout and b'Traceback' not in result.stderr
        return result.stdout

    (repo / '.git/info/exclude').write_text('scratch/\n*.BOX\n')
    (finished / 'scratch').mkdir()
    samples = {'scratch/drawing\n1.sketchboard': b'abc', 'scratch/page.SK9': b'sk9',
               'layout.BOX': b'plan', 'scratch/tool.exe': b'\0\1', 'scratch/build.lpi.json': b'{}',
               'scratch/unknown': b''}
    for name, content in samples.items():
        (finished / name).write_bytes(content)
    (finished / 'scratch/tool.exe').chmod(0o750)
    capture = ('--inventory', finished, saved)
    original = retirement(*capture)
    manifest = json.loads(original)
    assert manifest['source'] == str(finished) and manifest['destination'] == str(saved)
    assert manifest['branch'] == 'finished' and manifest['head'] == tip
    assert (manifest['count'], manifest['bytes']) == (6, 14)
    assert set(manifest['files']) == set(samples)
    for name, content in samples.items():
        meta = (finished / name).stat()
        assert manifest['files'][name] == dict(bytes=len(content), mode=meta.st_mode & 0o7777,
                                               uid=meta.st_uid, gid=meta.st_gid, mtime_ns=meta.st_mtime_ns,
                                               sha256=hashlib.sha256(content).hexdigest())

    retirement('--inventory', finished, task / 'backup', success=False)

    saved.mkdir()
    for name in ('scratch', 'layout.BOX'):
        (finished / name).rename(saved / name)
    retirement(*capture, success=False)  # Never replace the inventory with an empty one after moving.
    check = ('--before', finished, saved, hashlib.sha256(original).hexdigest())
    assert json.loads(retirement(*check))['eligible'] == str(finished)
    retirement('--before', task, saved, check[-1], *check, success=False)
    unknown = saved / 'scratch/unknown'
    unknown.rename(root / 'missing')
    retirement(*check, success=False)
    (root / 'missing').rename(unknown)

    plan = saved / 'layout.BOX'
    times = (plan.stat().st_atime_ns, plan.stat().st_mtime_ns)
    plan.write_bytes(b'lost')
    os.utime(plan, ns=times)
    retirement(*check, success=False)
    plan.write_bytes(b'plan')
    os.utime(plan, ns=(times[0], times[1] + 10**9))
    retirement(*check, success=False)
    os.utime(plan, ns=times)
    binary = saved / 'scratch/tool.exe'
    binary.chmod(0o640)
    retirement(*check, success=False)
    binary.chmod(0o750)
    extra = saved / 'scratch/unlisted'
    extra.touch()
    retirement(*check, success=False)
    extra.unlink()
    extra.symlink_to(unknown)
    retirement(*check, success=False)
    extra.unlink()
    retirement(*check[:-1], '0' * 64, success=False)
    assert json.loads(retirement(*check))['eligible'] == str(finished)

    leftover = finished / 'scratch/left.sketchboard'
    leftover.parent.mkdir()
    leftover.write_bytes(b'keep')
    retirement(*check, success=False)
    # Both status scans can lose the same complete record.
    silent = tools / 'git'
    inspection_env['REAL_GIT'] = shutil.which('git')
    omit_status = '#!/bin/sh\ncase "$*" in *finished*status*) exit 0;; esac\nexec "$REAL_GIT" "$@"\n'
    silent.write_text(omit_status)
    silent.chmod(0o755)
    retirement(*check, success=False)
    leftover.unlink()
    stage = finished / 'src/sbmodel.pas'
    stage.write_text('unreported staging')
    git(finished, 'add', 'src/sbmodel.pas')
    retirement(*check, success=False)
    silent.unlink()
    git(finished, 'restore', '--staged', '--worktree', 'src/sbmodel.pas')

    for target in ('Sketchboard', 'Templot5'):
        link = root / target / 'sbmodel.pas'
        expected_link = link.readlink()
        link.unlink()
        link.symlink_to(stage)
        retirement(*check, success=False)
        link.unlink()
        link.symlink_to(expected_link)

    run('select', repo)
    retirement(*check, success=False)
    run('select', task)

    git(repo, 'worktree', 'lock', finished)
    retirement(*check, success=False)
    git(repo, 'worktree', 'unlock', finished)
    lsof.write_text(idle + 'echo "p$$"\n')
    retirement(*check, success=False)
    lsof.write_text(idle)
    # An editor saves a tracked file after the first pair of status scans.
    lsof.write_text(idle + 'case "$3" in */finished) echo late > "$3/src/sbmodel.pas";; esac\n')
    retirement(*check, success=False, changed=stage)
    assert stage.read_bytes() == b'late\n'
    lsof.write_text(idle)
    git(finished, 'restore', 'src/sbmodel.pas')
    git(finished, 'update-index', '--skip-worktree', 'src/sbmodel.pas')
    retirement(*check, success=False)
    git(finished, 'update-index', '--no-skip-worktree', 'src/sbmodel.pas')
    run('select', finished)
    retirement(*check, success=False)
    empty = root / 'empty'
    empty.mkdir()
    no_files = retirement('--inventory', finished, empty)
    assert json.loads(no_files)['files'] == {}
    run('select', repo)
    reselected = ('--before', finished, empty, hashlib.sha256(no_files).hexdigest())
    assert json.loads(retirement(*reselected))['eligible'] == str(finished)
    (src / 'sbmodel.pas').write_text('dirty')
    run('status', success=False)
    retirement(*reselected, success=False)
    git(repo, 'add', 'src/sbmodel.pas')
    silent.write_text('#!/bin/sh\ncase "$*" in */main*status*) exit 0;; esac\nexec "$REAL_GIT" "$@"\n')
    silent.chmod(0o755)
    retirement(*reselected, success=False)
    git(repo, 'restore', '--staged', '--worktree', 'src/sbmodel.pas')
    (repo / 'unreported').touch()
    retirement(*reselected, success=False)
    (repo / 'unreported').unlink()
    silent.unlink()
    lsof.write_text(idle + 'case "$3" in */finished) echo late > src/sbmodel.pas;; esac\n')
    retirement(*reselected, success=False, changed=src / 'sbmodel.pas')
    run('status', success=False)
    lsof.write_text(idle)
    git(repo, 'restore', 'src/sbmodel.pas')
    run('select', task)
    assert 'feature' in run('status')

    git(repo, 'branch', 'retained', tip)
    silent.write_text('#!/bin/sh\ncase "$*" in *show-ref*) "$REAL_GIT" "$@" | head -n -1; exit;; esac\n'
                      'exec "$REAL_GIT" "$@"\n')
    silent.chmod(0o755)
    retirement(*check, success=False)
    silent.unlink()
    before = retirement(*check)
    after = ('--after', finished, hashlib.sha256(before).hexdigest())
    heads = ['git', '-C', repo, 'show-ref', '--heads']
    old_heads = subprocess.check_output(heads)
    selection = (tools / 'selected.json').read_bytes()
    git(repo, '-c', 'core.fsmonitor=false', '-c', 'core.trustctime=true', 'worktree', 'remove', finished)
    assert not finished.exists() and subprocess.check_output(heads) == old_heads
    assert (tools / 'selected.json').read_bytes() == selection and 'feature' in run('status')
    assert json.loads(retirement(*after))['retired'] == str(finished)
    # A loop prevents checking the path, even though Git has dropped the registration.
    finished.parent.rmdir()
    finished.parent.symlink_to(finished.parent)
    retirement(*after, success=False)
    finished.parent.unlink()
    finished.parent.mkdir()

    # Movement of a branch with no checkout cannot be seen in the registrations.
    other = subprocess.check_output(
        ['git', '-C', repo, '-c', 'user.name=Developer', '-c', 'user.email=dev@example.invalid',
         'commit-tree', 'HEAD^{tree}', '-p', tip, '-m', 'unexpected move'], text=True).strip()
    git(repo, 'update-ref', 'refs/heads/retained', other, tip)
    retirement(*after, success=False)
    git(repo, 'update-ref', '-d', 'refs/heads/retained', other)
    retirement(*after, success=False)
    git(repo, 'update-ref', 'refs/heads/retained', tip)
    assert json.loads(retirement(*after))['retired'] == str(finished)
    run('select', repo)
    retirement(*after, success=False)

    # Like PR #17, a deliberately failing check followed by an exact restoration.
    git(repo, 'worktree', 'add', finished, 'finished')
    example = finished / 'src/examples/willowbrook.sketchboard'

    def revision(message):
        git(finished, '-c', 'user.name=Developer', '-c', 'user.email=dev@example.invalid',
            'commit', '--allow-empty', '-am', message)
        return subprocess.check_output(['git', '-C', finished, 'rev-parse', 'HEAD'], text=True).strip()

    def pinned(name, record):
        file = root / name
        data = json.dumps(record).encode()
        file.write_bytes(data)
        return file, hashlib.sha256(data).hexdigest()

    example.write_text('baseline ')
    damage = revision('Exercise manifest failure')
    example.write_text('baseline')
    restored = revision('Restore the original input')
    evidence = dict(version=1, repository=cfg['remote'], branch='finished', purpose='Check the manifest',
                    pr=17, state='CLOSED', merged=False, deliberate=True, baseline=tip, head=restored,
                    authorised=[damage, restored])
    proof = ('--test', finished, *pinned('test.json', evidence))
    completed = json.loads(retirement(*proof, head=restored))
    test, = [row for row in completed['worktrees'] if row['path'] == str(finished)]
    assert test['classification'] == 'completed test' and test['ancestor'] is False
    assert test['test'] == evidence and 'unmerged commits' in test['blockers']
    assert 'eligible' not in completed

    example.write_text('staged')
    git(finished, 'add', example)
    staged = json.loads(retirement(*proof, head=restored))
    active, = [row for row in staged['worktrees'] if row['path'] == str(finished)]
    assert active['classification'] == 'active' and active['tracked'] == 1
    assert 'local changes' in active['blockers'] and 'eligible' not in staged

    # Neither status scan reports this staged edit. The index still differs from the restored tree.
    silent.write_text(omit_status)
    silent.chmod(0o755)
    retirement(*proof, head=restored, success=False)

    # Both scans can also stop after the first of two staged changes.
    stage.write_text('also staged')
    git(finished, 'add', stage)
    silent.write_text('#!/bin/sh\ncase "$*" in *finished*status*) "$REAL_GIT" "$@" | head -z -n 1; exit;; esac\n'
                      'exec "$REAL_GIT" "$@"\n')
    retirement(*proof, head=restored, success=False)
    git(finished, 'restore', '--staged', '--worktree', stage)
    silent.write_text(omit_status)
    git(finished, 'restore', '--staged', '--worktree', example)
    for name in ('draft.pas', 'remaining.BOX'):
        hidden = finished / name
        hidden.write_text('preserve')
        retirement(*proof, head=restored, success=False)
        hidden.unlink()
    silent.unlink()

    # Even a later empty commit cannot be concealed by moving the baseline off main.
    later = revision('Later work with the same tree')
    retirement(*proof, head=later, success=False)
    shifted = dict(evidence, baseline=restored, head=later, authorised=[later])
    retirement('--test', finished, *pinned('shifted.json', shifted), head=later, success=False)

    # Following only the expected first parent would miss the later work.
    merge = subprocess.check_output(
        ['git', '-C', finished, '-c', 'user.name=Developer', '-c', 'user.email=dev@example.invalid',
         'commit-tree', 'HEAD^{tree}', '-p', damage, '-p', later, '-m', 'Unexpected merge'], text=True).strip()
    git(repo, 'update-ref', 'refs/heads/finished', merge, later)
    merged_history = dict(evidence, head=merge, authorised=[damage, merge])
    retirement('--test', finished, *pinned('merge.json', merged_history), head=merge, success=False)
    git(repo, 'update-ref', 'refs/heads/finished', restored, merge)

    # The same bytes with a changed executable bit are not a restoration.
    for mode, content in ((0o755, 'baseline'), (0o644, 'baseline ')):
        example.chmod(mode)
        example.write_text(content)
        later = revision('Further development')
        retirement(*proof, head=later, success=False)
        changed = dict(evidence, head=later, authorised=[damage, restored, later])
        retirement('--test', finished, *pinned('changed.json', changed), head=later, success=False)
        git(repo, 'update-ref', 'refs/heads/finished', restored, later)
        git(finished, 'restore', '--staged', '--worktree', example)

    # Even a genuine restoration cannot establish test purpose or deliberate closure.
    for field, invalid in [('purpose', '  '), ('pr', True), ('pr', 0), ('version', True),
                           ('state', 'OPEN'), ('deliberate', False), ('merged', True),
                           ('branch', 'other'), ('repository', 'https://example.invalid/other.git')]:
        invalid_proof = pinned('invalid.json', {**evidence, field: invalid})
        retirement('--test', finished, *invalid_proof, head=restored, success=False)
    retirement(*proof[:-1], '0' * 64, head=restored, success=False)
    conflicting = root / 'duplicate.json'
    contradictory = b'{"merged":true,' + proof[2].read_bytes()[1:]
    conflicting.write_bytes(contradictory)
    retirement('--test', finished, conflicting, hashlib.sha256(contradictory).hexdigest(),
               head=restored, success=False)

    # Dropping the intervening commit would hide work behind an identical tree.
    for history in ([restored], [], [damage], [restored, damage], [damage, damage, restored],
                    [damage[:10], restored], None):
        incomplete = pinned('incomplete.json', dict(evidence, authorised=history))
        retirement('--test', finished, *incomplete, head=restored, success=False)

    # Completion and a verified inventory alone never authorise an unmerged checkout.
    storage = root / 'test-storage'
    storage.mkdir()
    inventory = retirement('--inventory', finished, storage, head=restored)
    final = ('--before', finished, storage, hashlib.sha256(inventory).hexdigest())
    retirement(*final, head=restored, success=False)
    retirement(*final, *proof, head=restored, success=False)
    authority = dict(version=1, source=str(finished), branch='finished', head=restored,
                     retire_unmerged=True, inventory_sha256=final[-1], test_sha256=proof[-1])
    approval = ('--authority', *pinned('authority.json', authority))
    eligible = retirement(*final, *proof, *approval, head=restored)
    assert json.loads(eligible)['eligible'] == str(finished)
    # Both branch listings see the same movement after the final registration check.
    silent.write_text('#!/bin/sh\ncase "$*" in *show-ref*|*for-each-ref*) "$REAL_GIT" "$@" | '
                      f'sed "s|^{restored} refs/heads/finished$|{tip} refs/heads/finished|"; exit;; '
                      'esac\nexec "$REAL_GIT" "$@"\n')
    silent.chmod(0o755)
    retirement(*final, *proof, *approval, head=restored, success=False)
    silent.unlink()
    for field, invalid in [('retire_unmerged', 1), ('retire_unmerged', False), ('source', str(task)),
                           ('branch', 'feature'), ('head', damage), ('inventory_sha256', '0' * 64),
                           ('test_sha256', '0' * 64)]:
        wrong = pinned('wrong.json', {**authority, field: invalid})
        retirement(*final, *proof, '--authority', *wrong, head=restored, success=False)
    retirement(*final, *approval, head=restored, success=False)
    retirement(*final, *proof, *approval[:-1], '0' * 64, head=restored, success=False)

    # An exception covers only ancestry. Preservation, activity and branch checks still apply.
    git(repo, 'worktree', 'lock', finished)
    retirement(*final, *proof, *approval, head=restored, success=False)
    git(repo, 'worktree', 'unlock', finished)
    drawing = finished / 'plan.BOX'
    drawing.write_text('preserve')
    retirement(*final, *proof, *approval, head=restored, success=False)
    drawing.rename(storage / drawing.name)
    retirement(*final, *proof, *approval, head=restored, success=False)
    (storage / drawing.name).rename(root / drawing.name)
    assert retirement(*final, *proof, *approval, head=restored) == eligible

    # A completed test with a drawing needs its own preservation record and approval.
    drawing = finished / 'scratch/scene.sketchboard'
    drawing.parent.mkdir()
    drawing.write_bytes(b'fictional scene')
    report = json.loads(retirement(*proof, head=restored))
    active, = [row for row in report['worktrees'] if row['path'] == str(finished)]
    assert active['classification'] == 'active' and active['ignored'] == 1
    assert 'preserve ignored files' in active['blockers'] and 'eligible' not in report
    inventory = retirement('--inventory', finished, storage, head=restored)
    assert set(json.loads(inventory)['files']) == {'scratch/scene.sketchboard'}
    final = ('--before', finished, storage, hashlib.sha256(inventory).hexdigest())
    drawing.parent.rename(storage / 'scratch')
    retirement(*final, *proof, *approval, head=restored, success=False)
    renewed = dict(authority, inventory_sha256=final[-1])
    approval = ('--authority', *pinned('renewed.json', renewed))
    preserved = storage / 'scratch/scene.sketchboard'
    preserved.rename(root / drawing.name)
    retirement(*final, *proof, *approval, head=restored, success=False)
    (root / drawing.name).rename(preserved)
    eligible = retirement(*final, *proof, *approval, head=restored)
    assert json.loads(eligible)['eligible'] == str(finished)
    git(repo, '-c', 'core.fsmonitor=false', '-c', 'core.trustctime=true', 'worktree', 'remove', finished)
    post_test = ('--after', finished, hashlib.sha256(eligible).hexdigest())
    assert json.loads(retirement(*post_test))['retired'] == str(finished)
    assert preserved.read_bytes() == b'fictional scene'
    git(repo, 'update-ref', 'refs/heads/finished', tip, restored)
    retirement(*post_test, success=False)
    git(repo, 'update-ref', 'refs/heads/finished', restored, tip)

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
