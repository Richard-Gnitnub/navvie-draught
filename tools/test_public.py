# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify public failure cases against a disposable clone of HEAD."""
import argparse
from contextlib import contextmanager
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

source = Path(__file__).resolve().parents[1]
env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
env.update(GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL=os.devnull)


@contextmanager
def damaged_file(path, data):
    original = path.read_bytes()
    try:
        if data is None:
            path.unlink()
        else:
            path.write_bytes(data)
        yield
    finally:
        path.write_bytes(original)


def test_workflow(repo, scratch):
    """Replay only the public verification step from a reviewed checkout."""
    import yaml

    workflow = repo / '.github/workflows/public-checks.yml'
    jobs = yaml.safe_load(workflow.read_text())['jobs']
    job, = jobs.values()
    step, = [s for s in job['steps'] if s.get('id') == 'verify']

    def verify(case, success, expected):
        run = subprocess.run(['bash', '-eo', 'pipefail', '-c', step['run']], cwd=repo,
                             env={**env, 'RUNNER_TEMP': scratch}, capture_output=True, text=True)
        if (run.returncode == 0) != success or run.stderr or run.stdout.splitlines() != expected:
            raise AssertionError((case, run.returncode, run.stdout, run.stderr))
        print('PASS', case)

    # A damaged public drawing must fail without exposing the build log.
    example = repo / 'src/examples/willowbrook.sketchboard'
    with damaged_file(example, b'{}'):
        verify('rejected damaged example', False, ['FAIL manifest'])
    receipts = repo / '.git/verification'
    receipts.rename(Path(scratch) / 'failed')

    hashes = (repo / 'tools/exports.txt').read_text().splitlines()
    complete_results = hashes + ['PASS AGENTS.md and five Navvie skills',
                                 'PASS public checks including 7 editor suites and 5 simulated callbacks']
    verify('complete public results', True, complete_results)
    original_log = (Path(scratch) / 'public-checks.log').read_text()
    pin, = re.findall(r'^Record SHA-256: ([0-9a-f]{64})$', original_log, re.M)

    receipt, = receipts.glob('public-*')
    test_resume(repo, receipt, pin, repo / 'tools/evidence.py')

    # Replay the real receipt with a faulty checker that reports success.
    (repo / 'tools/check').write_text('#!/bin/sh\necho "raw diagnostic"\nexit 0\n')
    verify('intact replay', True, complete_results)

    def reject_evidence(name, case, data, diagnostic=None):
        with damaged_file(receipt / name, data):
            verify(f'rejected {case}', False, ['FAIL incomplete public evidence'])

    reject_evidence('guidance', 'substituted guidance', (receipt / 'publication').read_bytes())
    reject_evidence('guidance', 'duplicate guidance', (receipt / 'guidance').read_bytes() * 2)
    reject_evidence('guidance', 'missing guidance', None)
    reject_evidence('guidance', 'empty guidance', b'')
    reject_bad_pdfs(receipt, reject_evidence)

    status = (receipt / 'status').read_bytes()
    reject_evidence('status', 'skipped callbacks', status.replace(b'Running callbacks\n', b''))
    reject_evidence('results', 'empty results', b'')
    test_portable(repo, receipt, Path(scratch), pin)


def fresh_context(repo):
    def git(*args):
        return subprocess.check_output(['git', *args], cwd=repo, env=env, text=True).strip()

    return dict(origin=git('remote', 'get-url', 'origin'), commit=git('rev-parse', 'HEAD'),
                approvals='none', dependencies='none', required='public checks', reviews='none', pycharm=False)


def local_summary(repo, tool, run, pin, fresh, *args):
    return subprocess.run(['python3', '-B', tool, 'resume', '--local', run, pin, *args],
                          cwd=repo, env=env, text=True, input=json.dumps(fresh), capture_output=True)


def test_interrupted(repo, run, output, expected, tool):
    pin, = re.findall(r'^Record SHA-256: ([0-9a-f]{64})$', output, re.M)
    result = local_summary(repo, tool, run, pin, fresh_context(repo))
    assert result.returncode == 1 and result.stdout, result
    local = json.loads(result.stdout)['local']
    assert local['result'] == expected and not local['reuse']
    if expected == 'FAIL staging':
        assert local['stages']['safeguards'] == 'PASS'
        assert local['stages']['staging'] == 'FAIL'
    else:
        assert local['stages']['prerequisites'] == 'BLOCKED'
        assert local['stages']['safeguards'] == 'NOT RUN'
    for stage in ('editor', 'callbacks', 'exports'):
        assert local['stages'][stage] == 'NOT RUN'
    assert 'NOT RUN real Templot 5 and interactive IDE checks' in local['skipped']


def test_resume(repo, run, pin, tool):
    # Collect independently of both the saved run and its toolchain digest.
    versions = b''
    for label, command in [(b'', 'git --version'), (b'', 'python3 --version'),
                           (b'Lazarus ', 'lazbuild --version'), (b'Free Pascal ', 'fpc -iV'),
                           (b'', 'pdfinfo -v'), (b'', 'pdfimages -v'), (b'', 'pdftoppm -v')]:
        versions += label + subprocess.check_output(command.split(), cwd=repo, stderr=subprocess.STDOUT,
                                                    env=dict(env, LC_ALL='C.UTF-8'))
    fresh = dict(fresh_context(repo), toolchain=sha256(versions).hexdigest())

    def resume(*args, current=fresh, success=True):
        result = local_summary(repo, tool, run, pin, current, *args)
        assert result.returncode == (0 if success else 1), result
        return json.loads(result.stdout)

    duplicate = local_summary(repo, tool, run, '0' * 64, fresh, '--local', run, pin)
    assert duplicate.returncode and not duplicate.stdout, duplicate
    summary = resume()
    local = summary['local']
    assert local['result'] == 'PASS public' and local['reuse']
    assert local['source']['commit'] == fresh['commit'] and local['source']['tree'] == subprocess.check_output(
        ['git', 'rev-parse', 'HEAD^{tree}'], cwd=repo, env=env, text=True).strip()
    assert local['references']['tools/results.txt'] == sha256((repo / 'tools/results.txt').read_bytes()).hexdigest()
    assert local['toolchain'] == fresh['toolchain']
    assert 'NOT RUN real Templot 5 and interactive IDE checks' in local['skipped']
    assert summary['evidence']['local'] == str(run)
    assert not resume(current=dict(fresh, toolchain='1' * 64), success=False)['local']['reuse']

    scratch = Path((run / 'scratch').read_text().strip())
    moved = run.parent / 'saved outputs'
    scratch.rename(moved)
    try:
        mapping = ('--map', scratch, moved)
        assert resume(*mapping)['local'] == local
        with damaged_file(moved / 'build/portrait.png', b'changed'):
            broken = local_summary(repo, tool, run, pin, fresh, *mapping)
            assert broken.returncode and not broken.stdout and 'inventory mismatch' in broken.stderr, broken
    finally:
        moved.rename(scratch)
    with damaged_file(repo / 'tools/results.txt', b'new references'):
        assert not resume(success=False)['local']['reuse']


def reject_bad_pdfs(receipt, reject_evidence):
    for name in ('landscape', 'portrait', 'images'):
        reject_evidence(name, f'missing {name}', None)
        reject_evidence(name, f'empty {name}', b'')

    for name, other in (('landscape', 'portrait'), ('portrait', 'landscape')):
        reject_evidence(name, f'wrong {name} orientation', (receipt / other).read_bytes())
        pages = (receipt / name).read_bytes()
        reject_evidence(name, f'multiple {name} pages', re.sub(rb'(?m)^Pages: +1$', b'Pages: 2', pages))
        rotated = re.sub(rb'(?m)^Page rot: +0$', b'Page rot: 90', pages)
        reject_evidence(name, f'rotated {name}', rotated)
        embedded = pages.replace(b'\nPage rot:', b'\rPage rot:')
        reject_evidence(name, f'embedded {name} rotation', embedded)
        reject_evidence(name, f'hidden {name} rotation', b'Author: test\0Page rot: 90\n' + pages)
        reject_evidence(name, f'conflicting {name} rotation', pages + b'\nPage rot: 90\n')
        reject_evidence(name, f'duplicate {name} page count', pages + b'Pages: 1\n')
        reject_evidence(name, f'conflicting {name} size', pages + b'Page size: 1 x 1 pts\n')

    listing = (receipt / 'images').read_bytes()
    for kind in ('image', 'smask'):
        row = next(line for line in listing.splitlines(keepends=True)
                   if line.split()[2:3] == [kind.encode()])
        reject_evidence('images', f'missing {kind} row', listing.replace(row, b'', 1))
        reject_evidence('images', f'extra {kind} row', listing + row)
        wrong_page = re.sub(rb'^ *1 ', b'2 ', row)
        reject_evidence('images', f'{kind} on page 2', listing.replace(row, wrong_page, 1),
                        diagnostic=f'PDF {kind} on page 2')
        joined = listing.replace(row, row.rstrip(b'\n') + b'\r', 1)
        reject_evidence('images', f'joined {kind} rows', joined)
        padded = b'\xc2\xa0' + row.lstrip()
        reject_evidence('images', f'nonbreaking space before {kind} page', listing.replace(row, padded, 1))


def test_portable(repo, run, tmp, pin):
    """Check the real run before retiring the disposable public clone."""
    record = json.loads((run / 'record.json').read_text())
    scratch = Path(record['scratch'])
    assert scratch.parent == repo / 'build'
    assert record['exit'] == 0 and record['result'] == 'PASS public'
    assert record['source']['root'] == str(repo)
    assert record['source']['branch'] == subprocess.check_output(
        ['git', 'branch', '--show-current'], cwd=repo, text=True).strip()
    for key, base, name in (('outputs', scratch, 'build/paint/willowbrook.pdf'),
                            ('reports', run, 'results'), ('reports', run, 'status')):
        data = (base / name).read_bytes()
        assert record[key][name] == {'bytes': len(data), 'sha256': sha256(data).hexdigest()}
    print('PASS complete run records reports and retained outputs')

    assert sha256((run / 'record.json').read_bytes()).hexdigest() == pin
    saved = tmp / 'saved results'
    outputs = tmp / 'preserved build'
    relocated = tmp / 'retired'
    command = ['python3', '-B', relocated / 'tools/evidence.py', 'verify', saved, pin]
    mapping = ['--map', scratch, outputs]

    def verify(success, *options):
        check = subprocess.run([*command, *options], cwd=tmp, env=env,
                               capture_output=True, text=True)
        if success:
            assert check.returncode == 0 and 'PASS public' in check.stdout, check
            assert record['source']['commit'] in check.stdout
        else:
            assert check.returncode and 'PASS' not in check.stdout, check
            assert check.stderr.startswith('Evidence unavailable: '), check.stderr
        return check

    run.rename(saved)
    scratch.rename(outputs)
    repo.rename(relocated)
    try:
        assert not repo.exists() and not scratch.exists()
        verify(False)
        verify(True, *mapping)
        assert sha256((saved / 'record.json').read_bytes()).hexdigest() == pin
        print('PASS explicit mapping recovers the run without its original checkout')
        for path in (saved / 'results', outputs / 'build/paint/willowbrook.pdf'):
            for changed in (None, b'changed'):
                with damaged_file(path, changed):
                    error = verify(False, *mapping).stderr
                    assert record['source']['commit'] in error and path.name in error, error
        with damaged_file(saved / 'record.json', b'{}'):
            verify(False, *mapping)
        verify(False, '--map', tmp, outputs)
        print('PASS rejected damaged reports, changed outputs, wrong mapping and untrusted record')

        # A matching digest is insufficient when the record contradicts its own reports.
        def reject_record(**overrides):
            broken = json.dumps({**record, **overrides}).encode()
            command[-1] = sha256(broken).hexdigest()
            try:
                with damaged_file(saved / 'record.json', broken):
                    verify(False, *mapping)
            finally:
                command[-1] = pin

        reject_record(source={**record['source'], 'commit': '0' * 40})
        print('PASS rejected contradictory source identity')
        reject_record(result='PASS host', mode='host')
        reject_record(exit=1)
        reject_record(references={})
        reject_record(reports=[])
        reject_record(toolchain='')
        print('PASS rejected incomplete or inconsistent run details')
        reject_record(source={**record['source'], 'branch': 'wrong-branch'})
        reject_record(source={**record['source'], 'edits': ['?? fictional']})
        reject_record(run=str(tmp / 'other'))
        print('PASS rejected mismatched original run and local edits')
        with tempfile.TemporaryDirectory(dir=tmp) as fixture:
            test_preserved_builds(saved, outputs, Path(fixture), command[2])
    finally:
        relocated.rename(repo)
        outputs.rename(scratch)
        saved.rename(run)


def test_preserved_builds(run, outputs, tmp, tool):
    """Exercise a separate full-build archive with fictional binaries."""
    record = json.loads((run / 'record.json').read_text())
    saved = tmp / 'private-run'
    shutil.copytree(run, saved)
    old = tmp / 'original-ide'
    new = tmp / 'saved-ide'
    (saved / 'ide').write_text(str(old) + '\n')
    public = (saved / 'results').read_bytes()
    expected = (saved / 'results.txt').read_bytes()
    archive = b'/fixtures/564g archive.zip'
    archive_hash = b'751a1a07c408375765e84aa99dcbd7967df76559feb07ebad000fc6ca0c1d585'
    archive_line = archive_hash + b'  ' + archive + b'\n'
    archive_ok = archive + b': OK\n'
    common = record['toolchain']
    private = ('IDE Lazarus 3.0\nIDE Free Pascal 9.8.7\n'
               'Win64 Lazarus 4.2\nWin64 Free Pascal 3.4.0\n')
    record['toolchain'] = common + private
    (saved / 'toolchain').write_text(record['toolchain'])
    build_log = (saved / 'log').read_bytes().replace(common.encode(), record['toolchain'].encode(), 1)
    ide_banner = b'Free Pascal Compiler version 9.8.7\nTarget OS: Linux for x86-64\n'
    win_banner = b'Free Pascal Compiler version 3.4.0\n(1002) Target OS: Win64 for x64\n'
    build_log += (b'Building Sketchboard/sketchboard.lpi\n' + ide_banner +
                  b'Building Templot5/OpenTemplot2026_564.lpi\n' + win_banner)
    (saved / 'log').write_bytes(build_log + archive_line + archive_ok)
    (saved / 'host').write_bytes(archive_ok + expected[len(public):])
    (saved / 'results').write_bytes(expected)
    status = (saved / 'status').read_text().splitlines()[2:-2]
    status.extend(['Running 564g', 'Running exports', 'Running applications', 'Running Win64', 'PASS all'])
    (saved / 'status').write_text('\n'.join(status) + '\n')
    identity = json.loads((saved / 'identity.json').read_text())
    identity.update(mode='all', run=str(saved))
    (saved / 'identity.json').write_text(json.dumps(identity))
    record.update(identity, result='PASS all', applications={}, ide=str(old))

    def details(data):
        return dict(bytes=len(data), sha256=sha256(data).hexdigest())

    source = record['source']
    selection = [source[key] for key in ('root', 'branch', 'git_dir', 'inode')]
    names = ('sbmodel.pas', 'sbassets.pas', 'sbpaint.pas', 'sbcanvas.pas', 'sbwindow.pas',
             'sketchboard.lpr', 'host/open_sketchboard.inc')
    inputs = {name: sha256((outputs / name).read_bytes()).hexdigest() for name in names}
    receipts = {}
    host = 'Templot5/TEMPLOT5_OUTPUT/templot_5.exe'
    for project, rel in [('sketchboard.lpi', 'Sketchboard/build/sketchboard'),
                         ('OpenTemplot2026_564.lpi', host)]:
        exe = new / rel
        exe.parent.mkdir(parents=True)
        exe.write_bytes(project.encode())
        entry = details(exe.read_bytes())
        record['applications'][rel] = entry
        receipt = saved / (project + '.json')
        data = dict(project=project, commit=source['commit'], selection=selection,
                    inputs=inputs, executable=entry['sha256'])
        receipts[receipt] = json.dumps(data).encode()
        receipt.write_bytes(receipts[receipt])

    builds = tmp / 'saved-builds'
    shutil.copytree(outputs, builds)
    target = 'build/win64/sketchboard.exe'
    (builds / target).parent.mkdir()
    (builds / target).write_bytes(b'synthetic Win64 executable')
    win = details((builds / target).read_bytes())
    record['outputs'][target] = win
    win64 = (f"{win['sha256']}  {Path(record['scratch']) / target}\n"
             f"{record['applications'][host]['sha256']}  {old / host}\n")
    (saved / 'win64').write_text(win64)

    def seal():
        record['reports'] = {}
        for path in saved.iterdir():
            if path.name != 'record.json':
                record['reports'][path.name] = details(path.read_bytes())
        raw = json.dumps(record).encode()
        (saved / 'record.json').write_bytes(raw)
        return sha256(raw).hexdigest()

    mapping = ['--map', record['scratch'], builds]

    def verify(digest):
        cmd = ['python3', '-B', tool, 'verify', saved, digest, *mapping]
        return subprocess.run(cmd, env=env, capture_output=True, text=True)

    def accepts(digest):
        return verify(digest).returncode == 0

    pin = seal()
    assert not accepts(pin), 'Missing IDE archive accepted'
    mapping.extend(['--map', old, new])
    assert accepts(pin), 'Preserved IDE outputs did not resolve'
    with damaged_file(exe, b'changed'):
        assert not accepts(pin)
    with damaged_file(receipt, b'changed'):
        assert not accepts(pin)
    assert all(path.read_bytes() == data for path, data in receipts.items())
    # Even a matching receipt and inventory cannot make an empty binary a build.
    native = 'Sketchboard/build/sketchboard'
    first = saved / 'sketchboard.lpi.json'
    empty = details(b'')
    changed = dict(json.loads(receipts[first]), executable=empty['sha256'])
    with damaged_file(new / native, b''), damaged_file(first, json.dumps(changed).encode()):
        record['applications'][native] = empty
        assert not accepts(seal()), 'Empty application with matching receipt accepted'
    record['applications'][native] = details((new / native).read_bytes())
    assert accepts(seal()), 'Restored binaries rejected'
    with damaged_file(builds / target, b''), damaged_file(
            saved / 'win64', win64.replace(win['sha256'], empty['sha256']).encode()):
        record['outputs'][target] = empty
        assert not accepts(seal()), 'Empty standalone Win64 executable accepted'
    record['outputs'][target] = win
    assert accepts(seal()), 'Restored Win64 outputs rejected'
    # Old runs have no target summary. New summaries must agree with both receipts.
    summary = (f"Compiled {native} {record['applications'][native]['sha256']}\n"
               f"Compiled {host} {record['applications'][host]['sha256']}\n"
               f"Wine runtime absent\nPASS targets {source['commit']}\n")
    log = saved / 'log'
    original = log.read_bytes()
    with damaged_file(log, original + summary.encode()):
        assert accepts(seal()), 'Consistent live build results rejected'
    for value in (source['commit'], record['applications'][host]['sha256'],
                  record['applications'][native]['sha256']):
        with damaged_file(log, original + summary.replace(value, '0' * len(value)).encode()):
            assert not accepts(seal()), 'Contradictory target result accepted'
    with damaged_file(log, original + summary.encode() * 2):
        assert not accepts(seal()), 'Repeated target results accepted'
    assert accepts(seal()), 'Older build without a summary rejected'
    identity_path = saved / 'identity.json'
    with damaged_file(identity_path, b'{"source":{},' + identity_path.read_bytes()[1:]):
        assert not accepts(seal()), 'Ambiguous recorded identity accepted'
    seal()
    manifest = saved / 'record.json'
    raw = b'{"applications":{},' + manifest.read_bytes()[1:]
    with damaged_file(manifest, raw):
        assert not accepts(sha256(raw).hexdigest()), 'Ambiguous application inventory accepted'
    assert accepts(seal()), 'Original identity and application inventory rejected'
    print('PASS preserved binary mapping and unchanged receipts')
    with damaged_file(saved / 'log', build_log + archive_ok):
        assert not accepts(seal()), 'Missing 564g archive identity accepted'
    assert accepts(seal()), 'Restored 564g evidence rejected'
    for invalid in (archive_line.replace(archive_hash, b'0' * 64) + archive_ok,
                    archive_line * 2 + archive_ok, archive_line, archive_line + b'/other.zip: OK\n'):
        with damaged_file(saved / 'log', build_log + invalid):
            assert not accepts(seal()), 'Conflicting 564g archive evidence accepted'
    with damaged_file(saved / 'host', b'/other.zip: OK\n' + expected[len(public):]):
        assert not accepts(seal()), 'Different 564g archive checked'
    for report in ('host', 'log'):
        path = saved / report
        for conflict in (archive + b': FAILED\n', b'0' * 64 + b'  ' + archive + b'\n'):
            with damaged_file(path, path.read_bytes() + conflict):
                assert not accepts(seal()), 'Contradictory archive report accepted'
    print('PASS rejected missing or conflicting 564g archive evidence')
    versions = record['toolchain']

    def reject_versions(changed):
        record['toolchain'] = changed
        original = (saved / 'log').read_bytes()
        log = original.replace(versions.encode(), changed.encode())
        assert log != original, 'Toolchain mutation missed the log'
        with damaged_file(saved / 'toolchain', changed.encode()), damaged_file(saved / 'log', log):
            assert not accepts(seal()), 'Incomplete or contradictory toolchain accepted'
        record['toolchain'] = versions

    compiler = next(line for line in versions.splitlines(True) if line.startswith('Free Pascal '))
    reject_versions(common)
    for line in private.splitlines(True):
        reject_versions(versions.replace(line, ''))
    reject_versions(versions + 'Win64 Free Pascal 0.1\n')
    reject_versions(versions.replace(compiler, '', 1))
    reject_versions(versions.replace(compiler, 'Free Pascal unknown\n', 1))
    reject_versions(versions + 'Free Pascal 0.1\n')
    wrong_log = build_log.replace(compiler.encode(), b'Free Pascal 0.1\n', 1)
    with damaged_file(saved / 'log', wrong_log + archive_line + archive_ok):
        assert not accepts(seal()), 'Different compiler in log accepted'
    for banner, wrong in ((win_banner, win_banner.replace(b'3.4.0', b'3.2.2')),
                          (win_banner, win_banner.replace(b'3.4.0', b'9.8.7')),
                          (ide_banner, ide_banner.replace(b'9.8.7', b'3.4.0'))):
        wrong_log = build_log.replace(banner, wrong)
        with damaged_file(saved / 'log', wrong_log + archive_line + archive_ok):
            assert not accepts(seal()), 'Compiler version for another target accepted'
    for report in ('log', 'callbacks', 'host'):
        path = saved / report
        with damaged_file(path, path.read_bytes() + b'Free Pascal Compiler version 0.1 for x86_64\n'):
            assert not accepts(seal()), 'Contradictory compiler banner accepted'
    assert accepts(seal()), 'Restored toolchain rejected'
    print('PASS rejected missing or conflicting tool versions')
    with damaged_file(saved / 'status', b'NOT RUN host archive and patch\n' + (saved / 'status').read_bytes()):
        assert not accepts(seal()), 'Contradictory skipped checks accepted'
    with damaged_file(saved / 'results', public):
        assert not accepts(seal()), 'Missing host results accepted'
    for field, wrong in [('selection', [*selection[:-1], -1]), ('inputs', {})]:
        changed = {**json.loads(receipts[receipt]), field: wrong}
        with damaged_file(receipt, json.dumps(changed).encode()):
            assert not accepts(seal()), f'Conflicting {field} accepted'
    with damaged_file(saved / 'win64', win64.splitlines(keepends=True)[1].encode()):
        assert not accepts(seal()), 'Missing standalone Win64 output accepted'
    for name in ('examples/willowbrook.sketchboard', 'build/paint/plan.png'):
        with damaged_file(builds / name, b'wrong'):
            record['outputs'][name] = details(b'wrong')
            assert not accepts(seal()), f'Unapproved {name} accepted'
        record['outputs'][name] = details((builds / name).read_bytes())
    for name in ('notices.txt', 'results.txt'):
        with damaged_file(saved / name, b'wrong'):
            assert not accepts(seal()), f'Wrong {name} reference accepted'
    print('PASS rejected conflicting full-build results, receipts, hashes and retained files')
    for name in ('build/paint/willowbrook.pdf', 'build/portrait.pdf', 'build/colour.pdf', 'build/sketchboard'):
        original = record['outputs'].pop(name)
        with damaged_file(builds / name, None):
            assert not accepts(seal()), f'Missing {name} accepted'
        record['outputs'][name] = original
    for name in ('colour.ppm', 'colour-right.ppm', 'colour-bottom.ppm'):
        with damaged_file(saved / name, None):
            assert not accepts(seal()), f'Missing {name} accepted'
        with damaged_file(saved / name, b'P6\n1 1\n255\n\xa0\xc0\xe1'):
            assert not accepts(seal()), f'Wrong paper colour in {name} accepted'
    print('PASS rejected missing binaries, PDFs and paper colour reports')

    for name in ('guidance', 'publication', 'worktree'):
        for invalid in ((saved / name).read_bytes() * 2, (saved / 'editor').read_bytes()):
            with damaged_file(saved / name, invalid):
                assert not accepts(seal()), f'Conflicting {name} accepted'
    print('PASS rejected duplicate and substituted safeguards')

    pin = seal()
    with damaged_file(saved / 'portrait', None):
        result = verify(pin)
        assert result.returncode and source['commit'] in result.stderr, result
        assert 'report inventory mismatch: portrait' in result.stderr, result

    def reject_preserved(name, case, data, diagnostic=None):
        with damaged_file(saved / name, data):
            result = verify(seal())
            assert result.returncode, f'Accepted {case} in preserved reports'
            assert source['commit'] in result.stderr, (case, result.stderr)
            if data is None:
                assert f'missing report {name}' in result.stderr, (case, result.stderr)
            if diagnostic:
                assert diagnostic in result.stderr, (case, result.stderr)

    reject_bad_pdfs(saved, reject_preserved)
    conflict = (saved / 'landscape').read_bytes() + b'Pages: 2\n'
    with damaged_file(saved / 'landscape', conflict), damaged_file(saved / 'portrait', b''):
        result = verify(seal())
        assert result.returncode and 'inconsistent landscape Pages' in result.stderr, result
    listing = (saved / 'images').read_bytes()
    reject_preserved('images', 'mask on page 2', listing + b'2 40 mask 12 12 - 1 1 image no 123 0 1 1 2B 1%\n')
    for kind in (b'image', b'smask'):
        rows = [line for line in listing.splitlines(keepends=True) if line.split()[2:3] == [kind]]
        reject_preserved('images', f'duplicate {kind} number', listing.replace(rows[0], rows[1], 1))
    landscape = (saved / 'landscape').read_bytes()
    padded = re.sub(rb'(?m)^Page size:.*$', rb'\g<0>  ', landscape)
    with damaged_file(saved / 'landscape', padded):
        assert accepts(seal()), 'Valid page size with trailing spaces rejected'
    assert accepts(seal()), 'Restored PDF reports rejected'
    print('PASS rejected contradictory PDF reports after relocation')

    # A matching digest cannot establish that an older capture checked for hidden edits.
    legacy = {**identity, 'version': 1, 'source': dict(source)}
    del legacy['source']['executable_edits']
    with damaged_file(saved / 'identity.json', json.dumps(legacy).encode()):
        record.update(legacy)
        assert not accepts(seal()), 'Pre-check source identity accepted'
        record.update(identity)
    assert accepts(seal()), 'Restored source identity rejected'

    # Replay a failure after the first successful private build. Only that
    # target has a receipt for this run, even if an older binary survives.
    partial = tmp / 'interrupted'
    partial.mkdir()
    identity['run'] = str(partial)
    (partial / 'identity.json').write_text(json.dumps(identity))
    (partial / 'status').write_text('Running applications\n')
    (partial / 'ide').write_text(str(new) + '\n')
    (partial / 'scratch').write_text(str(builds) + '\n')
    shutil.copy2(saved / 'sketchboard.lpi.json', partial)
    subprocess.run(['python3', '-B', tool, 'finish', partial, 'FAIL applications', '1'],
                   env=env, check=True, capture_output=True)
    failed = json.loads((partial / 'record.json').read_text())
    standalone = 'Sketchboard/build/sketchboard'
    assert failed['result'] == 'FAIL applications' and failed['exit'] == 1
    assert failed['applications'] == {standalone: details((new / standalone).read_bytes())}
    print('PASS only completed builds recorded after a later failure')


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--workflow', action='store_true',
                    help='test the public Actions verification step instead (requires PyYAML)')
args = parser.parse_args()

with tempfile.TemporaryDirectory() as tmp:
    repo = Path(tmp) / 'public'
    subprocess.run(['git', 'clone', '-q', '--no-local', '--single-branch', '--no-tags',
                    '--depth=1', source, repo], env=env, check=True)

    if args.workflow:
        test_workflow(repo, tmp)
        raise SystemExit(0)

    def run_check(*command, **options):
        run = subprocess.run(command, cwd=repo, env={**env, **options}, capture_output=True, text=True)
        evidence = Path(run.stdout.splitlines()[0].removeprefix('Evidence: '))
        return run, evidence, (evidence / 'status').read_text().splitlines()

    def reject(case, status, *, log_line=None, **options):
        run, evidence, record = run_check('tools/check', **options)
        if run.returncode == 0 or status not in run.stdout.splitlines():
            raise AssertionError((case, status, run.stdout, run.stderr))
        for expected in (status, 'NOT RUN host archive and patch',
                         'NOT RUN real Templot 5 and interactive IDE checks',
                         'NOT RUN private publication preflight and local application builds'):
            if expected not in record:
                raise AssertionError((case, expected, record))
        if log_line and log_line not in (evidence / 'log').read_text().splitlines():
            raise AssertionError((case, 'missing diagnostic', log_line))
        if case in ('missing Lazarus source', 'failed extraction'):
            test_interrupted(repo, evidence, run.stdout, status, repo / 'tools/evidence.py')
        if status == 'FAIL exports':
            assert f"Revision: {fixture_git('rev-parse', 'HEAD')}" in run.stdout.splitlines(), run.stdout
        print('PASS rejected', case)
        return evidence

    def damage(path, data, status, log_line=None):
        with damaged_file(repo / path, data):
            reject(path, status, log_line=log_line)

    def assert_hidden(name, **options):
        status = subprocess.check_output(['git', 'status', '--porcelain', '--', name],
                                         cwd=repo, env={**env, **options})
        assert not status, status

    hidden = 'tools/test_worktree.py'
    for flag in ('assume-unchanged', 'skip-worktree'):
        with damaged_file(repo / hidden, b"raise SystemExit('hidden check executed')\n"):
            subprocess.run(['git', 'update-index', '--' + flag, hidden], cwd=repo, env=env, check=True)
            assert_hidden(hidden)
            reject(flag + ' edit', 'BLOCKED prerequisites', log_line='Evidence unavailable: hidden index entry')
            subprocess.run(['git', 'update-index', '--no-' + flag, hidden], cwd=repo, env=env, check=True)

    readme = repo / 'README.md'
    with damaged_file(readme, readme.read_bytes().replace(b'\n', b'\r\n')):
        subprocess.run(['git', 'add', 'README.md'], cwd=repo, env=env, check=True, capture_output=True)
        assert_hidden('README.md')
        reject('normalised byte edit', 'BLOCKED prerequisites', L=tmp,
               log_line='Evidence unavailable: hidden worktree edit')
    subprocess.run(['git', 'add', 'README.md'], cwd=repo, env=env, check=True)

    notice = repo / 'COPYING'
    mode = notice.stat().st_mode
    notice.chmod(mode ^ 0o100)
    ignore_mode = dict(GIT_CONFIG_COUNT='1', GIT_CONFIG_KEY_0='core.filemode', GIT_CONFIG_VALUE_0='false')
    assert_hidden('COPYING', **ignore_mode)
    reject('ignored executable bit', 'BLOCKED prerequisites', L=tmp, **ignore_mode,
           log_line='Evidence unavailable: hidden worktree edit')
    with damaged_file(notice, b'visible change'):
        reject('ignored executable bit beside visible edit', 'BLOCKED prerequisites', L=tmp, **ignore_mode,
               log_line='Evidence unavailable: hidden worktree edit')
    notice.chmod(mode)

    with damaged_file(readme, b'visible edit'):
        mode = readme.stat().st_mode
        identities = []
        for permissions in (mode, mode ^ 0o100):
            readme.chmod(permissions)
            blocked, evidence, status = run_check('tools/check', L=tmp)
            assert blocked.returncode and status[-1] == 'BLOCKED prerequisites'
            identities.append(json.loads((evidence / 'record.json').read_text())['source'])
        readme.chmod(mode)
        before, after = identities
        assert before['edits'] == after['edits'] and before['changes'] == after['changes']
        assert before != after, 'Executable change on edited file invisible to capture'
        print('PASS visible edits retain executable state')

    def fixture_git(*args):
        return subprocess.check_output(['git', *args], cwd=repo, env=env, text=True).strip()

    with tempfile.TemporaryDirectory(dir=tmp) as broken:
        git = Path(broken) / 'git'
        git.write_text('''#!/bin/sh
set -eu
case "$*" in
    *"ls-files "*)
        case "$FAULT" in
            truncated) printf '%s' 'H 100644 unfinished'; exit 0 ;;
            empty) exit 0 ;;
            prefix) if [ "$3" = -v ]; then "$REAL_GIT" "$@" | head -z -n 1; exit 0; fi ;;
            both) "$REAL_GIT" "$@" | head -z -n 1; exit 0 ;;
        esac ;;
    *"ls-tree "*) if [ "$FAULT" = tree ]; then "$REAL_GIT" "$@" | head -z -n -1; exit 0; fi ;;
    *"status "*) if [ "$FAULT" = warning ]; then echo "unreadable directory" >&2; fi ;;
esac
exec "$REAL_GIT" "$@"
''')
        git.chmod(0o700)
        for fault in ('truncated', 'empty', 'warning', 'prefix', 'both'):
            reject(fault + ' Git scan', 'BLOCKED prerequisites', L=tmp,
                   log_line='Evidence unavailable: incomplete Git output', FAULT=fault,
                   PATH=broken + os.pathsep + env['PATH'], REAL_GIT=shutil.which('git'))

        last = fixture_git('ls-tree', '-r', '--name-only', 'HEAD').splitlines()[-1]
        fixture_git('rm', '--cached', last)
        reject('truncated tree with staged deletion', 'BLOCKED prerequisites', L=tmp,
               log_line='Evidence unavailable: incomplete Git output', FAULT='tree',
               PATH=broken + os.pathsep + env['PATH'], REAL_GIT=shutil.which('git'))
        fixture_git('restore', '--staged', '--', last)

    link = repo / 'linked-input'
    link.symlink_to(readme)
    reject('untracked symlink', 'BLOCKED prerequisites', L=tmp,
           log_line='Evidence unavailable: unsupported source edit')
    link.unlink()

    added = repo / 'staged-input'
    added.write_text('staged')
    fixture_git('add', added.name)
    fixture_git('rm', '--cached', 'README.md')
    blocked, evidence, status = run_check('tools/check', L=tmp)
    assert blocked.returncode and status[-1] == 'BLOCKED prerequisites'
    edits = json.loads((evidence / 'record.json').read_text())['source']['edits']
    assert {'A  staged-input', 'D  README.md', '?? README.md'} <= set(edits)
    fixture_git('restore', '--staged', '--', added.name, 'README.md')
    added.unlink()
    print('PASS recorded staged addition and deletion')

    original_tree = fixture_git('rev-parse', 'HEAD^{tree}')
    substitute = fixture_git('-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
                             'commit-tree', 'HEAD:tools', '-m', 'Substitute tree')
    fixture_git('replace', 'HEAD', substitute)
    assert fixture_git('rev-parse', 'HEAD^{tree}') != original_tree
    blocked, evidence, status = run_check('tools/check', L=tmp)
    assert blocked.returncode and status[-1] == 'BLOCKED prerequisites'
    assert json.loads((evidence / 'record.json').read_text())['source']['tree'] == original_tree
    fixture_git('replace', '-d', 'HEAD')
    print('PASS recorded original tree despite local replacement')

    guide = repo / '.agents/skills/navvie-worktree/SKILL.md'
    original = guide.read_bytes()
    with damaged_file(guide, original + b'\nSee [build instructions](#build-and-debug-both-targets).\n'):
        output = subprocess.check_output(['python3', '-B', 'tools/test_guidance.py'], cwd=repo, env=env)
        assert output == b'PASS AGENTS.md and five Navvie skills\n'
        print('PASS same-document heading link')
    with damaged_file(guide, original + b'\nSee [build instructions](#absent).\n'):
        reject('missing same-document heading', 'FAIL safeguards',
               log_line='Invalid heading link in .agents/skills/navvie-worktree/SKILL.md')

    reject('missing Lazarus source', 'BLOCKED prerequisites', L=str(repo / 'absent'))

    # No private archive or configuration is present in this clone.
    missing = repo / 'absent.zip'
    for mode in ('host', 'all'):
        run, evidence, status = run_check(f'tools/check-{mode}', missing)
        log = (evidence / 'log').read_text().splitlines()
        if (run.returncode != 2 or status[-1] != 'BLOCKED prerequisites'
                or f'Missing host archive: {missing}' not in log
                or any(line.startswith('PASS ') for line in status + run.stdout.splitlines())):
            raise AssertionError((mode, run.returncode, status, run.stdout))
        print('PASS missing archive blocks', mode)

    # Supply the bootstrap tools and other prerequisites without touching the system PATH.
    without_tar = Path(tmp) / 'without-tar'
    without_tar.mkdir()
    for program in ('bash dirname git realpath mkdir mktemp tee tail date sha256sum python3 '
                    'fpc lazbuild xvfb-run xauth Xvfb pdfinfo pdfimages pdftoppm').split():
        (without_tar / program).symlink_to(shutil.which(program))
    reject('missing tar', 'BLOCKED prerequisites', log_line='Missing prerequisite tar',
           PATH=str(without_tar))

    with tempfile.TemporaryDirectory(dir=tmp) as broken:
        tar = Path(broken) / 'tar'
        tar.write_text('#!/bin/sh\necho "Synthetic tar failure" >&2\nexit 1\n')
        tar.chmod(0o700)
        with damaged_file(repo / 'README.md', b'local edit'):
            run = reject('failed extraction', 'FAIL staging', log_line='Synthetic tar failure',
                         PATH=broken + os.pathsep + env['PATH'])
        # The extraction failed before any editor test could record its paths.
        scratch, = (repo / 'build').glob('verify-*')
        assert (run / 'scratch').read_text() == str(scratch) + '\n'
        print('PASS scratch location survives failed staging')
        record = json.loads((run / 'record.json').read_text())
        assert record['source']['root'] == str(repo)
        assert record['source']['commit'] == subprocess.check_output(
            ['git', 'rev-parse', 'HEAD'], cwd=repo, text=True).strip()
        assert record['source']['tree'] == subprocess.check_output(
            ['git', 'rev-parse', 'HEAD^{tree}'], cwd=repo, text=True).strip()
        assert record['source']['changes']['README.md'] == sha256(b'local edit').hexdigest()
        assert record['result'] == 'FAIL staging' and record['exit'] != 0
        assert record['scratch'] == str(scratch) and 'git version' in record['toolchain']
        assert record['references']['src/review/SHA256SUMS'] == sha256(
            (repo / 'src/review/SHA256SUMS').read_bytes()).hexdigest()
        print('PASS failed run preserves source, references and outcome')

    damage('licensing/AggPas.txt', None, 'FAIL notices')
    damage('licensing/README.md', b'Incomplete notices', 'FAIL notices')
    damage('src/sbmodel.pas', b'changed input', 'FAIL manifest')
    results = (repo / 'tools/results.txt').read_bytes()
    damage('tools/results.txt', results.split(b'\n', 1)[1], 'FAIL manifest')

    def reject_guidance(path, before, after, log_line=None):
        original = (repo / path).read_bytes()
        assert original.count(before) == 1, path
        damage(path, original.replace(before, after), 'FAIL safeguards', log_line)

    # On pinned guides a digest mismatch must never stand in for a specific refusal.
    editor = '.agents/skills/navvie-editor/SKILL.md'
    templot = '.agents/skills/navvie-templot/SKILL.md'
    damage(editor, None, 'FAIL safeguards', 'Expected the five project skills')
    reject_guidance('AGENTS.md', b'$navvie-verify', b'$navvie-other', 'Check root rule for $navvie-verify')
    reject_guidance('AGENTS.md', b'Use linked sections as needed or if a skill is missing.', b'',
                    'Check approved wording in AGENTS.md')
    reject_guidance('AGENTS.md', b'Record exact revision', b'TODO', 'Check root rule for Record exact revision')
    reject_guidance('AGENTS.md', b'Require explicit approval each time and ', b'Require ',
                    'Check root rule for $navvie-publish')
    route = b'[relevant checks](src/VERIFICATION.md)'
    reject_guidance('AGENTS.md', route, b'`' + route + b'`', 'Invalid links in AGENTS.md')
    reject_guidance('AGENTS.md', route, b'!' + route, 'Invalid links in AGENTS.md')
    reject_guidance(templot, b'Never infer a real host pass', b'Infer a pass',
                    'Missing procedure safeguard: navvie-templot')
    reject_guidance(editor, b'description:', b'description', 'Invalid skill metadata or title: navvie-editor')
    reject_guidance(templot, b'name: navvie-templot', b'name: navvie-editor',
                    'Invalid skill metadata or title: navvie-templot')
    reject_guidance(editor, b'Skip Templot setup', b'Require Templot setup', f'Check approved wording in {editor}')
    reject_guidance(templot, b'Refuse requests', b'Accept requests', f'Check approved wording in {templot}')
    reject_guidance('.agents/skills/navvie-verify/SKILL.md', b'choose checks', b'place icons')
    reject_guidance('.agents/skills/navvie-verify/SKILL.md', b'a rotated PDF or other ', b'')
    reject_guidance('.agents/skills/navvie-verify/SKILL.md', b', or resume work from saved evidence', b'')
    reject_guidance('.agents/skills/navvie-verify/SKILL.md', b'#build-and-debug-both-targets', b'#retire-a-task-worktree')
    reject_guidance('.agents/skills/navvie-worktree/SKILL.md', b'or retiring them', b'or listing them')
    reject_guidance('.agents/skills/navvie-worktree/SKILL.md', b'#verify-a-completed-test', b'#choose-a-source-tree')
    reject_guidance('.agents/skills/navvie-publish/SKILL.md', b'#report-each-check', b'#choose-the-checks')
    reject_guidance('.agents/skills/navvie-publish/SKILL.md', b'licensing/README.md', b'licensing/absent.md')
    reject_guidance('.agents/skills/navvie-verify/SKILL.md', b'#match-the-change-to-its-checks', b'#absent')
    reject_guidance('AGENTS.md', b'](README.md)', b'] (missing.md)', 'Invalid links in AGENTS.md')
    reject_guidance('AGENTS.md', b'](README.md)', b'](missing/../README.md)', 'Invalid public target in AGENTS.md')
    reject_guidance('.agents/skills/navvie-worktree/SKILL.md', b'# PyCharm and linked worktrees', b'#  ')
    reject_guidance('src/VERIFICATION.md', b'### GitHub Actions', b'```md\n### GitHub Actions\n```')
    marker = b'/ho' + b'me/example/fictional'
    reject_guidance('AGENTS.md', b'Navvie Draught', marker, 'Private marker in AGENTS.md')
    reject_guidance(editor, b'# Open Sketchboard editor', b'# ' + marker, f'Private marker in {editor}')
    for phrase in ('blocked reviews', 'formal review decision', 'CodeRabbit’s approval notice',
                   'Always recheck formal approval', 'If the head changed, reassess all evidence',
                   'dismiss a review', 'weaken branch protection'):
        reject_guidance('.agents/skills/navvie-publish/SKILL.md', phrase.encode(), b'absent')
    review_pass = b"print('PASS review decisions, blockers, deferrals and head changes')\n"
    for data in (None, b'', review_pass * 2, b"print('PASS unexpected')\n", review_pass + b'raise SystemExit(1)\n'):
        damage('tools/test_review.py', data, 'FAIL safeguards')
    damage('tools/test_guidance.py', b'', 'FAIL safeguards')
    damage('tools/test_worktree.py', b'', 'FAIL safeguards')
    damage('tools/test_publication.py', (repo / 'tools/test_worktree.py').read_bytes(), 'FAIL safeguards')
    reject_guidance('.agents/skills/navvie-publish/SKILL.md', b'explicit authority for that ticket', b'any approval')
    result = b"print('PASS owner merge, delivery evidence, closure readback and remaining prerequisites')\n"
    for report in (None, b'', b"print('PASS')", result * 2, result + b'raise SystemExit(1)'):
        damage('tools/test_delivery.py', report, 'FAIL safeguards')

    # Capture PDF output from the real tool with one extra conflicting field.
    info = Path(tmp) / 'pdfinfo'
    info.write_text('''#!/bin/sh
set -eu
"$REAL_INFO" "$@"
if [ "$1" = paint/willowbrook.pdf ]; then
    echo "Page rot: 90"
fi
''')
    info.chmod(0o700)
    reject('contradictory PDF during capture', 'FAIL exports', REAL_INFO=shutil.which('pdfinfo'),
           log_line='Evidence unavailable: inconsistent landscape Page rot',
           PATH=tmp + os.pathsep + env['PATH'])
    info.write_text('''#!/bin/bash
set -eo pipefail
if [ "$1" = portrait.pdf ]; then
    "$REAL_INFO" "$@" | sed 's/^Pages: .*/Pages: 2/'
else
    exec "$REAL_INFO" "$@"
fi
''')
    # Later paper damage must not hide the earlier page count discrepancy.
    renderer = Path(tmp) / 'pdftoppm'
    renderer.write_text('''#!/bin/sh
if [ "$1" != -v ]; then printf damaged; fi
exec "$REAL_RENDERER" "$@"
''')
    renderer.chmod(0o700)
    reject('incorrect portrait page count during capture', 'FAIL exports', REAL_INFO=shutil.which('pdfinfo'),
           REAL_RENDERER=shutil.which('pdftoppm'),
           log_line='Evidence unavailable: inconsistent portrait Pages',
           PATH=tmp + os.pathsep + env['PATH'])
    info.unlink()

    # Corrupt the real rasteriser output after rendering. Leave the reference untouched.
    renderer.write_text('''#!/bin/sh
set -eu
"$REAL_RENDERER" "$@"
if [ -s paint/plan.png ]; then
    printf damaged > paint/plan.png
fi
''')
    renderer.chmod(0o700)
    evidence = reject('damaged export', 'FAIL exports', REAL_RENDERER=shutil.which('pdftoppm'),
                      PATH=tmp + os.pathsep + env['PATH'])
    damaged = sha256(b'damaged').hexdigest() + '  paint/plan.png'
    if damaged not in (evidence / 'exports').read_text().splitlines():
        raise AssertionError('Expected the hash of the damaged raster in the comparison')
