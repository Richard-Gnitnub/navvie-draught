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
    config = dict(remote=str(server), register=str(register), sha256=digest(register.read_bytes()),
                  files=dict.fromkeys(paths, '100644'))
    policy.write_text(json.dumps(config))

    def commit(name, content):
        path = client / name
        path.parent.mkdir(exist_ok=True)
        if content is None:
            path.symlink_to('good.pas')
        else:
            path.write_bytes(content)
        git('add', '-f', name)
        git('commit', '-m', 'fixture')

    commit('good.pas', b'program sample;')
    commit('src/unit.pas', b'unit sample;')
    git('push', 'origin', 'main')
    git('tag', '-a', 'safe', '-m', 'public')
    git('push', 'origin', 'safe')
    git('push', 'origin', ':refs/tags/safe')

    def receiver():
        return git('-C', server, 'show-ref'), sorted((server / 'objects').rglob('*'))

    before = receiver()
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
