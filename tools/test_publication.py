#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Only synthetic data goes to this disposable local Git receiver."""
from hashlib import sha256
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

if not __debug__:
    raise SystemExit('Publication tests require Python assertions')

# Keep inherited repository overrides out of the disposable repositories.
for key in list(os.environ):
    if key.startswith('GIT_'):
        del os.environ[key]
os.environ.update(GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL=os.devnull)
SOURCE = Path(__file__).resolve().parent


def digest(data):
    return sha256(data).hexdigest()


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    client = root / 'client'
    server = root / 'server'
    client.mkdir()

    def git(*args, reject=False, stdin=None):
        p = subprocess.run(['git', '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
                            '-C', client, *args], input=stdin, capture_output=True, text=True)
        if reject:
            assert p.returncode and 'Publication refused' in p.stderr, (args, p.stderr)
        else:
            assert p.returncode == 0, (args, p.stderr)
        return p.stdout.strip()

    git('init', '-b', 'main')
    git('init', '--bare', server)
    git('remote', 'add', 'origin', server)
    hooks = client / '.git/hooks'
    git('config', 'core.hooksPath', str(hooks))
    hook = hooks / 'pre-push'
    shutil.copy(SOURCE / 'check-publication', hook)
    register = root / 'list.csv'
    rows = [f'item{i}.pas,,,,,,{digest(str(i).encode())}\n' for i in range(247)]
    register.write_text('Path inside RESTRICTED,,,,,,SHA-256\n' + ''.join(rows))
    policy = hooks / 'publication.json'
    paths = ['good.pas', 'src/unit.pas', 'item1.pas', 'Restricted/file.pas', 'asset.zip', 'link', 'source.pas']
    workflow = '.github/workflows/public-checks.yml'
    other_paths = ['.github/workflows/other.yml', '.github/workflows/public-checks.yaml',
                   '.github/workflows/notes.md', 'other/public-checks.yml', '.yaml']
    config = dict(remote=str(server), register=str(register), sha256=digest(register.read_bytes()),
                  guard_sha256=digest(hook.read_bytes()),
                  files=dict.fromkeys(paths + other_paths + [workflow], '100644'))

    def approve_fixture():
        policy.write_text(json.dumps(config))
        git('config', '--local', 'navvie.publicationSHA256', digest(policy.read_bytes()))

    approve_fixture()

    def commit(name, content):
        path = client / name
        path.parent.mkdir(parents=True, exist_ok=True)
        if content is None:
            path.symlink_to('good.pas')
        else:
            path.write_bytes(content)
        git('add', '-f', name)
        git('commit', '-m', 'fixture')

    commit('good.pas', b'program sample;')
    commit('src/unit.pas', b'unit sample;')
    commit(workflow, b'name: synthetic\n')
    git('push', 'origin', 'main')
    assert git('-C', server, 'ls-tree', 'refs/heads/main', workflow).startswith('100644 blob ')
    git('tag', '-a', 'safe', '-m', 'public')
    git('push', 'origin', 'safe')
    git('push', 'origin', ':refs/tags/safe')

    def receiver():
        return git('-C', server, 'show-ref'), sorted((server / 'objects').rglob('*'))

    before = receiver()

    def preflight(reject=False):
        run = subprocess.run([SOURCE / 'check-publication', '--check', 'HEAD'],
                             cwd=client, capture_output=True, text=True)
        if reject:
            assert run.returncode and 'Publication refused' in run.stderr, run
        else:
            assert run.returncode == 0 and 'PASS publication' in run.stdout, run

    preflight()
    hook.write_bytes(hook.read_bytes() + b'\n# local drift\n')
    preflight(reject=True)
    git('push', 'origin', 'main:refs/heads/mismatch', reject=True)
    hook.unlink()
    preflight(reject=True)
    shutil.copy(SOURCE / 'check-publication', hook)
    hook.chmod(0o600)
    preflight(reject=True)
    hook.chmod(0o700)
    git('config', 'core.hooksPath', str(root / 'unused'))
    preflight(reject=True)
    git('config', 'core.hooksPath', str(hooks))
    preflight()

    # Detect a changed but still parseable policy, including a widened inventory.
    policy.write_text(json.dumps({**config, 'files': {**config['files'], 'extra.pas': '100644'}}))
    git('push', 'origin', 'main:refs/heads/drift', reject=True)
    policy.write_text(json.dumps(config))
    git('config', '--local', '--unset', 'navvie.publicationSHA256')
    git('push', 'origin', 'main:refs/heads/unpinned', reject=True)
    approve_fixture()

    del config['files'][workflow]
    approve_fixture()
    git('push', 'origin', 'main:refs/heads/unlisted', reject=True)
    config['files'][workflow] = '100755'
    approve_fixture()
    # Avoid an earlier 100644 workflow failing the inventory check instead.
    git('switch', '-c', 'executable', 'main^')
    git('restore', '--source=main', '--staged', '--worktree', workflow)
    (client / workflow).chmod(0o755)
    git('add', '--chmod=+x', workflow)
    git('commit', '-m', 'mode change')
    assert git('ls-tree', 'HEAD', workflow).startswith('100755 blob ')
    git('push', 'origin', 'HEAD:refs/heads/executable', reject=True)
    config['files'][workflow] = '100644'
    approve_fixture()
    git('switch', 'main')

    # Even an overbroad local inventory cannot permit a second workflow or YAML path.
    for i, name in enumerate(other_paths):
        git('switch', '-c', f'other-{i}', 'main')
        commit(name, b'name: synthetic\n')
        git('push', 'origin', 'HEAD:refs/heads/other', reject=True)
    git('switch', 'main')
    assert receiver() == before

    git('switch', '-c', 'removed', 'main')
    commit('source.pas', b'42')
    git('rm', 'source.pas')
    git('commit', '-m', 'remove synthetic restricted file')
    assert git('rev-parse', 'HEAD^{tree}') == git('rev-parse', 'main^{tree}')
    git('push', 'origin', 'HEAD:refs/heads/removed', reject=True)
    git('switch', 'main')

    # Git's index cannot stage an empty directory, but a tree object can contain one.
    empty = git('mktree', stdin='')
    approved = git('ls-tree', 'HEAD', 'good.pas')
    for directory in ['RESTRICTED', 'src']:
        tree = git('mktree', stdin=f'{approved}\n040000 tree {empty}\t{directory}\n')
        candidate = git('commit-tree', tree, '-p', 'HEAD', '-m', 'fixture')
        git('push', 'origin', f'{candidate}:refs/heads/empty', reject=True)
        assert receiver() == before

    for ref in ['heads/RESTRICTED', 'tags/gh' + 'p_' + 'x' * 36]:
        git('push', 'origin', 'HEAD:refs/' + ref, reject=True)
    for i, (name, data) in enumerate([
        ('unknown.pas', b'unknown'), ('source.pas', b'42'), ('item1.pas', b'rewritten'),
        ('Restricted/file.pas', b'x'), ('asset.zip', b'archive'), ('link', None),
        ('good.pas', b'api_' + b'key=synthetic'), ('good.pas', b'MZdisguised'), ('good.pas', b'PK\x03\x04'), ('good.pas', b'\x00'),
        ('good.pas', b'\xff'), ('good.pas', b'/ho' + b'me/dev/file'),
        ('good.pas', b'gh' + b'p_' + b'x' * 36),
        ('good.pas', b'version https://git-lfs.github.com/spec/v1\n'),
    ]):
        git('switch', '-c', f'rejected-{i}', 'main')
        commit(name, data)
        git('push', 'origin', 'HEAD:refs/heads/test', reject=True)
    git('tag', 'bad')
    git('restore', '--source=main', 'good.pas')
    git('commit', '-am', 'clean tip')
    git('push', 'origin', 'HEAD:refs/heads/test', reject=True)
    git('switch', 'main')
    git('tag', '-a', 'private-note', '-m', '/ho' + 'me/dev/file')
    for tag in ['bad', 'private-note']:
        git('push', 'origin', 'main:refs/heads/new', tag, reject=True)
    git('push', str(server), 'main:refs/heads/new', reject=True)
    register.write_text('incomplete')
    git('push', 'origin', 'main:refs/heads/new', reject=True)
    register.unlink()
    git('push', 'origin', 'main:refs/heads/new', reject=True)
    policy.unlink()
    git('push', 'origin', 'main:refs/heads/new', reject=True)
    assert receiver() == before
    print('PASS local push, tags, deletion, policy, restricted content, history and untouched receiver')
