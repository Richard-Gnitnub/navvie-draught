# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify public failure cases against a disposable clone of HEAD."""
from hashlib import sha256
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

source = Path(__file__).resolve().parents[1]
env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
env.update(GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL=os.devnull)

with tempfile.TemporaryDirectory() as tmp:
    repo = Path(tmp) / 'public'
    subprocess.run(['git', 'clone', '-q', '--no-local', '--single-branch', '--no-tags',
                    '--depth=1', source, repo], env=env, check=True)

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
        file = repo / path
        original = file.read_bytes()
        if data is None:
            file.unlink()
        else:
            file.write_bytes(data)
        reject(path, status)
        file.write_bytes(original)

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
