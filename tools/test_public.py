# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify public failure cases against a disposable clone of HEAD."""
import argparse
from contextlib import contextmanager
from hashlib import sha256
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
    complete_results = hashes + ['PASS public checks including 7 editor suites and 5 simulated callbacks']
    verify('complete public results', True, complete_results)

    # Replay the real receipt with a faulty checker that reports success.
    (repo / 'tools/check').write_text('#!/bin/sh\necho "raw diagnostic"\nexit 0\n')
    receipt, = receipts.glob('public-*')
    verify('intact replay', True, complete_results)

    def reject_evidence(name, case, data):
        with damaged_file(receipt / name, data):
            verify(f'rejected {case}', False, ['FAIL incomplete public evidence'])

    for name in ('landscape', 'portrait', 'images'):
        reject_evidence(name, f'missing {name}', None)
        reject_evidence(name, f'empty {name}', b'')
    for name, other in (('landscape', 'portrait'), ('portrait', 'landscape')):
        reject_evidence(name, f'wrong {name} orientation', (receipt / other).read_bytes())
        pages = (receipt / name).read_bytes()
        reject_evidence(name, f'multiple {name} pages', re.sub(rb'(?m)^Pages: +1$', b'Pages: 2', pages))
        rotated = re.sub(rb'(?m)^Page rot: +0$', b'Page rot: 90', pages)
        reject_evidence(name, f'rotated {name}', rotated)
        reject_evidence(name, f'conflicting {name} rotation', pages + b'\nPage rot: 90\n')

    listing = (receipt / 'images').read_bytes()
    for kind in ('image', 'smask'):
        row = next(line for line in listing.splitlines(keepends=True)
                   if line.split()[2:3] == [kind.encode()])
        reject_evidence('images', f'missing {kind} row', listing.replace(row, b'', 1))
        reject_evidence('images', f'extra {kind} row', listing + row)
        wrong_page = re.sub(rb'^ *1 ', b'2 ', row)
        reject_evidence('images', f'{kind} on page 2', listing.replace(row, wrong_page, 1))

    status = (receipt / 'status').read_bytes()
    reject_evidence('status', 'skipped callbacks', status.replace(b'Running callbacks\n', b''))
    reject_evidence('results', 'empty results', b'')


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

    def reject(case, status, *, log_line=None, **options):
        run = subprocess.run(['tools/check'], cwd=repo, env={**env, **options},
                             capture_output=True, text=True)
        if run.returncode == 0 or status not in run.stdout.splitlines():
            raise AssertionError((case, status, run.stdout, run.stderr))
        evidence = Path(run.stdout.splitlines()[0].removeprefix('Evidence: '))
        record = (evidence / 'status').read_text().splitlines()
        for expected in (status, 'NOT RUN host archive and patch',
                         'NOT RUN real Templot 5 and interactive IDE checks',
                         'NOT RUN private publication preflight and local application builds'):
            if expected not in record:
                raise AssertionError((case, expected, record))
        if log_line and log_line not in (evidence / 'log').read_text().splitlines():
            raise AssertionError((case, 'missing diagnostic', log_line))
        print('PASS rejected', case)
        return evidence

    def damage(path, data, status):
        with damaged_file(repo / path, data):
            reject(path, status)

    reject('missing Lazarus source', 'BLOCKED prerequisites', L=str(repo / 'absent'))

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
        reject('failed extraction', 'FAIL staging', log_line='Synthetic tar failure',
               PATH=broken + os.pathsep + env['PATH'])

    damage('licensing/AggPas.txt', None, 'FAIL notices')
    damage('licensing/README.md', b'Incomplete notices', 'FAIL notices')
    damage('src/sbmodel.pas', b'changed input', 'FAIL manifest')
    results = (repo / 'tools/results.txt').read_bytes()
    damage('tools/results.txt', results.split(b'\n', 1)[1], 'FAIL manifest')
    damage('tools/test_worktree.py', b'', 'FAIL safeguards')
    damage('tools/test_publication.py', (repo / 'tools/test_worktree.py').read_bytes(), 'FAIL safeguards')

    # Corrupt the real rasteriser output after rendering. Leave the reference untouched.
    renderer = Path(tmp) / 'pdftoppm'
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
